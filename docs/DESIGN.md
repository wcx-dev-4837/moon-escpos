# moon-escpos 初步技术设计方案（Architecture & Detailed Design）

## 1. 设计目标与核心原则

1. **100% 纯内存与跨后端可移植**：核心包仅依赖 `moonbitlang/core`，不耦合任何操作系统专有 USB/串口/蓝牙驱动，确保同一套代码在 `wasm-gc`、`js`、`native` 后端均可编译运行。
2. **单一事实来源（Single Source of Truth — Receipt IR）**：通过声明式中间表示 `Receipt` 解耦“小票内容意图”与“输出目标”，一份小票定义可同时编译为 **ESC/POS 打印机字节流（`Bytes`）**、**终端字符画小票（`String`）**、**矢量仿真热敏纸小票（`SVG`）** 以及 **JSON 模板数据**。
3. **无硬件可验证性（Hardware-Free Verification）**：通过内置 `Disassembler`（字节流反解析器）与文本快照测试（`inspect`），在不连接物理热敏打印机的开发机与 CI 环境下实现 100% 确定性的协议合规回归测试。

---

## 2. 四层模块架构

```text
┌───────────────────────────────────────────────────────────────────┐
│  Layer 4: 应用与序列化接口层                                       │
│  - JSON 导入导出 (json_codec.mbt)                                 │
│  - 服装门店收银出票完整示例 CLI (cmd/main/main.mbt)               │
├───────────────────────────────────────────────────────────────────┤
│  Layer 3: 多目标后端输出层                                         │
│  - ESC/POS 二进制编码器 (encoder.mbt) + 反解析器 (inspector.mbt)  │
│  - 终端字符画预览器 (preview_text.mbt)                            │
│  - SVG 仿真热敏纸渲染器 (preview_svg.mbt)                         │
├───────────────────────────────────────────────────────────────────┤
│  Layer 2: CJK 混排布局引擎与链式构建器 (M2 核心)                  │
│  - 东亚字符显示宽度、安全折行、多列对齐 (width.mbt)               │
│  - 链式流式构建 API ReceiptBuilder (builder.mbt)                  │
├───────────────────────────────────────────────────────────────────┤
│  Layer 1: 核心类型系统与文档中间表示 (IR)                         │
│  - 纸宽规格、样式枚举、条码/二维码参数、ReceiptOp AST (types.mbt) │
└───────────────────────────────────────────────────────────────────┘
```

---

## 3. 核心数据结构设计（`types.mbt`）

### 3.1 纸张与样式枚举
- **`PaperWidth`**：
  - `Mm58`：标准 58mm 热敏纸，单宽 ASCII 容量 **32 列**（16 个中文字符）；
  - `Mm80`：标准 80mm 热敏纸，单宽 ASCII 容量 **48 列**（24 个中文字符）；
  - `Custom(Int)`：自定义列宽（最小保护值 16 列）。
- **`Align`**：`Left`（`0`）、`Center`（`1`）、`Right`（`2`）。
- **`UnderlineMode`**：`NoUnderline`（`0`）、`Single`（`1`）、`Double`（`2`）。
- **`CutMode`**：`Full`（全切）、`Partial`（半切，留一点连接防止小票散落，零售门店最常用）。
- **`BarcodeSystem`**：`Ean13`、`Code128`、`Code39`。
- **`QrEcLevel`**：二维码纠错等级 `L`（7%）、`M`（15%）、`Q`（25%）、`H`（30%）。

### 3.2 小票操作节点 AST（`ReceiptOp`）
```moonbit
pub(all) enum ReceiptOp {
  Init
  SetAlign(Align)
  SetBold(Bool)
  SetUnderline(UnderlineMode)
  SetInvert(Bool)
  SetScale(Int, Int) // width_mul (1..=2), height_mul (1..=2)
  ResetStyle
  TextLine(String)
  Divider(Char)
  KvLine(String, String)
  Row3(String, String, String) // (商品/规格, 数量, 金额)
  Barcode(BarcodeSystem, String, Int) // (码制, 内容, 条码高度 dots)
  QrCode(String, Int, QrEcLevel) // (内容, 模块大小 1..=8, 纠错等级)
  Feed(Int)
  Cut(CutMode)
} derive(Show, Eq)
```

---

## 4. CJK 中英文混排布局算法（`width.mbt`）

### 4.1 字符显示列宽判定 `char_display_width(c : Char) -> Int`
热敏打印机内置字库（GB18030 / UTF-8 模式）与终端等宽字体均遵循东亚宽度规则：
- 控制字符（码点 `< 0x20` 或 `0x7F`）：宽度为 `0`；
- 标准可打印 ASCII（`0x20..=0x7E`）：宽度为 `1`；
- 东亚宽字符与全角符号：宽度为 `2`，覆盖区间：
  - CJK 标点与全角符号（`0x3000..=0x303F`、`0xFF01..=0xFF60`、`0xFFE0..=0xFFE6`）
  - 平假名 / 片假名 / 注音（`0x3040..=0x312F`）
  - CJK 统一表意文字扩展 A 与主区（`0x3400..=0x4DBF`、`0x4E00..=0x9FFF`）
  - 韩文音节（`0xAC00..=0xD7AF`）
  - CJK 兼容表意文字及常见 Emoji（`0xF900..=0xFAFF`、`0x1F300..=0x1FAFF`）
- 其余拉丁扩展/普通符号默认按宽度 `1` 处理。

### 4.2 安全折行算法 `wrap_by_width(text : String, max_cols : Int) -> Array[String]`
- 逐字符累加显示宽度 `cur_w + w`；
- 若 `cur_w + w > max_cols`：立即将当前行推入结果数组并开启新行（**绝不将宽度为 2 的汉字挤入仅剩 1 列的行尾**，避免热敏纸硬件强行断行错位）；
- 空字符串输入返回 `[""]`，保证空行语义不丢失。

### 4.3 零售多列对齐算法
1. **键值行 `format_kv_line(left : String, right : String, total_cols : Int) -> Array[String]`**
   - 若 `width(left) + 1 + width(right) <= total_cols`：单行输出 `left + spaces + right`；
   - 超出单行容量或任一字段包含换行时，先将 `left` 按 `total_cols` 折行输出，再逐行右对齐输出 `right`。
2. **服装零售三列明细表 `format_row3(name : String, qty : String, price : String, total_cols : Int) -> Array[String]`**
   - 列宽分配（以 80mm / 48 列为例）：
     - `price` 列默认右对齐宽度 `price_cols = 10`（容纳 `"12,999.00"`）；
     - `qty` 列默认右对齐宽度 `qty_cols = 6`（容纳 `"x10"`）；
     - 列间固定留 `1` 空格分隔，左侧商品名可用宽度 `name_cols = total_cols - qty_cols - price_cols - 2`（48 列下为 30 列，58mm/32 列下自适应收缩为 `qty_cols = 5, price_cols = 8, name_cols = 17`）；
   - 当服装商品名+尺码较长（如 `"重磅加绒连帽卫衣 (曜石黑/XL)"`）超过 `name_cols` 时：
     - 自动将品名拆分为多行 `lines`；
     - 第 1 行右侧拼接对齐后的 `qty` 和 `price`；
     - 第 `2..N` 行仅输出缩进/居左的剩余品名（符合真实商场收银小票阅读习惯）。
   - 超长数量和金额按实际显示宽度扩列。品名剩余空间不足两列，或数量、金额包含换行时，先输出完整品名，再按键值行规则排列数量和金额。

编码器、终端预览和 SVG 预览共用 `ReceiptOp::layout_lines`。有效列数按纸宽列数除以字符宽度倍率向下取整。`Init` 和 `ResetStyle` 都会恢复默认样式和完整纸宽。

---

## 5. ESC/POS 核心二进制指令映射表（`encoder.mbt`）

| 抽象指令 (`ReceiptOp`) | ESC/POS 标准字节序列 (Hex) | 说明 |
| :--- | :--- | :--- |
| `Init` | `1B 40` | `ESC @` 复位打印机状态与缓冲区 |
| `SetAlign(Left/Center/Right)` | `1B 61 00` / `01` / `02` | `ESC a n` 设置水平对齐 |
| `SetBold(false/true)` | `1B 45 00` / `01` | `ESC E n` 开关加粗模式 |
| `SetUnderline(No/Single/Double)` | `1B 2D 00` / `01` / `02` | `ESC - n` 下划线模式 |
| `SetInvert(false/true)` | `1D 42 00` / `01` | `GS B n` 黑底白字反显模式 |
| `SetScale(w, h)` | `1D 21 ((w-1)<<4 \| (h-1))` | `GS ! n` 字符宽高放大倍数 (1x..8x) |
| `Feed(n)` | `1B 64 n` | `ESC d n` 打印并走纸 `n` 行 |
| `Cut(Full / Partial)` | `1D 56 00` / `1D 56 01` | `GS V m` 全切纸 / 半切纸 |
| `Barcode(sys, data, h)` | `1D 68 h` + `1D 6B m len data` | 设置条码高度并输出 EAN13 / CODE128 |
| `QrCode(data, size, ec)` | `1D 28 6B ...` (Fn 165/167/169/180/181) | 设置型号、大小和纠错等级，存储并打印二维码 |

反解析器根据参数最低位判断[加粗](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_ce.html)和[反白](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_cb.html)状态。它兼容[对齐](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_la.html)、[下划线](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_minus.html)、[钱箱](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_lp.html)和[光栅位图](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lv_0.html)的数字与 ASCII 模式值。带走纸距离的[切纸指令](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_cv.html)会读取完整的四个字节，`EvCut` 只记录切纸方式。无法识别的指令返回 `EvUnknown`，能确定长度时从下一条指令继续解析。

## 6. 协同分工计划（Antigravity × Qoder CN）

- **第一棒（当前由 Qoder CN 执行 —— 对应里程碑 M2 / Issue #1）**：
  - 完善 `types.mbt` 完整 IR 定义；
  - 实现 `width.mbt`（东亚 CJK 字符宽度计算、安全折行、对齐填充、`format_kv_line`、`format_row3`）；
  - 实现 `builder.mbt`（链式声明式 `ReceiptBuilder` API）；
  - 编写 `layout_wbtest.mbt` 排版与构建器全面单元测试（≥ 20 个测试用例）。
- **第二棒（后续推进 —— 对应里程碑 M3 & M4 / Issue #2, #3）**：
  - 实现 `encoder.mbt`（ESC/POS 二进制字节流编码器）与 `inspector.mbt`（字节流反解析校验器）及协议闭环测试。
- **第三棒（后续推进 —— 对应里程碑 M5 & M6 / Issue #4, #5）**：
  - 实现 `preview_text.mbt`、`preview_svg.mbt`、`json_codec.mbt` 与 `cmd/main` 服装店铺收银完整出票示例。
