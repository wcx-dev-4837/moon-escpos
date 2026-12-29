# moon-escpos 技术设计与发布验证

## 1. 设计目标与核心原则

1. **100% 纯内存与跨后端可移植**：核心包仅依赖 `moonbitlang/core`，不耦合任何操作系统专有 USB/串口/蓝牙驱动，确保同一套代码在 `wasm`、`wasm-gc`、`js`、`native` 后端均可编译运行。
2. **单一事实来源（Single Source of Truth — Receipt IR）**：通过声明式中间表示 `Receipt` 解耦“小票内容意图”与“输出目标”，一份小票定义可同时编译为 **ESC/POS 打印机字节流（`Bytes`）**、**终端字符画小票（`String`）**、**矢量仿真热敏纸小票（`SVG`）** 以及 **JSON 模板数据**。
3. **无硬件回归验证**。固定字节断言、指令反解析和排版快照分别检查数据、指令顺序和版面。实机字库、切刀及外设仍需配合目标设备验收。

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
- **`BarcodeSystem`**：`Ean13`、`Ean8`、`UpcA`、`Itf`、`Code128`、`Code39`。
- **`QrEcLevel`**：二维码纠错等级 `L`（7%）、`M`（15%）、`Q`（25%）、`H`（30%）。

### 3.2 小票操作节点 AST（`ReceiptOp`）
完整节点与参数类型由 [公共接口](../pkg.generated.mbti) 定义。字形、排版、条码、二维码、光栅位图、切纸和外设节点的逐项对照见 [指令矩阵](REFERENCE.md#escpos-指令支持矩阵)。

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
3. **服装零售四列明细表 `format_row4(name : String, unit_price : String, qty : String, price : String, total_cols : Int) -> Array[String]`**
   - 在 80mm（48 列）与 58mm（32 列）下分别预留 `(8, 5, 9)` 与 `(6, 4, 7)` 最小数值列宽并自动按实际内容扩列，品名超长时在左侧列内自动折行；若纸宽过窄导致品名可用宽度不足 4 列或数值含换行，则先输出完整品名，再按三列规则分层输出单价、数量和金额。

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
| `Barcode(sys, data, h)` | `1D 68 h` + `1D 6B m len data` | 设置条码高度并输出 EAN-13 / EAN-8 / UPC-A / ITF / CODE39 / CODE128 |
| `QrCode(data, size, ec)` | `1D 28 6B ...` (Fn 165/167/169/180/181) | 设置型号、大小和纠错等级，存储并打印二维码 |
| `PulseDrawer(pin, on_ms, off_ms)` | `1B 70 m t1 t2` | 毫秒数转成 2 ms 单位 |
| `Beep(count, duration)` | `1B 42 n t` | 依赖机型的蜂鸣扩展 |
| `RasterImage(bitmap, mode)` | `1D 76 30 m xL xH yL yH data` | 每行的字节数与行数用小端序编码 |
| `SelectCodePage(page)` | `1B 74 n` | 选择单字节代码页 `0..=255` |
| `SetChineseMode(true / false)` | `1C 26` / `1C 2E` | 开启或取消打印机汉字模式 |

反解析器根据参数最低位判断[加粗](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_ce.html)和[反白](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_cb.html)状态。它兼容[对齐](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_la.html)、[下划线](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_minus.html)、[钱箱](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/esc_lp.html)和[光栅位图](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lv_0.html)的数字与 ASCII 模式值。带走纸距离的[切纸指令](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_cv.html)会读取完整的四个字节，`EvCut` 只记录切纸方式。无法识别的指令返回 `EvUnknown`，能确定长度时从下一条指令继续解析。

## 6. 技术决策

### 单据与打印指令分层

`ApparelOrder`、`ReturnExchangeOrder`、`ShiftSettlementReport` 描述业务事实。CLI 先收集参数，再按模板解码 `--order-json`，因此模板标志放在 JSON 前后都能识别。三个构建函数共享抬头、走纸、切纸与外设处理。`CliConfig::build_receipt`、`build_return_exchange_receipt`、`build_shift_settlement_receipt` 校验单据字段与金额边界，失败时抛出 `RetailError`。`@retail.Trade::amounts` 检查计价所需的商品和金额，失败时抛出 `StoreError`。收银员和支付方式等票据字段仍须通过完整出票校验。`build_apparel_receipt` 保留 `0.1.0` 的无异常直接排版签名，供已完成业务校验的调用方复用。`build()` 复制操作数组，继续追加构建器操作不会改写已有票据。

业务 JSON 保留交易明细。输出的票据 JSON 保存纸宽和操作序列，可重复渲染。不同布局可能生成相同文本行，反解析器无法从打印字节恢复原始业务单据。归档或复算需要保留业务数据。

### 金额、退款和班次

单价、数量和折扣使用有范围检查的 `Int32`。相乘前先扩展成 `BigInt`，避免先溢出再转换。所有计算以分为单位，只在展示时插入小数点。`retail` 包提供 `allocate_sale_discount`（最大余数法按行精确分摊整单优惠）与 `plan_refundable_cents`（按低单价桶优先出队计算部分退货可退分值，消除舍入套利并保证全退累计严格等于实付净额）；退回明细填写实际可退单价，避免重复扣除折扣。

差额等于换新金额减去退回金额。负值退回原渠道，正值收取补款。日结把该差额和折后销售额计入各渠道，渠道合计应等于净实收。净销量相同的 SKU 按字典序排列。流水时间统一到秒，按门店本地时间比较。空班次须显式提供起止时刻。

### 字节边界和设备兼容性

所有文本按 UTF-8 编码。核心包不内置 GB18030 等传统代码页转码表，以保持零外部依赖与紧凑的 Wasm 体积；仅支持传统代码页的物理机型可在宿主发送层转码或切换固件至 UTF-8 模式。条码添加码集前缀、处理转义后再计算长度。二维码存储长度还包含三个控制参数。光栅位图按行从高位到低位打包，编码时清除每行末字节未使用的低位，源数据与 JSON 保留原值。蜂鸣参数在预览和编码时均限制到 1 至 9。反汇编对文本、条码和二维码载荷使用 JSON 字符串转义，每个事件独占一行。读取位图前先把声明行数与剩余字节数除以行宽的结果比较，避免乘法溢出。

打印程序应使用 `encode_escpos_checked()`，捕获 `EscposEncodeError` 后停止发送。兼容方法 `encode_escpos()` 失败时返回空字节串。SVG 预览对一维条码（EAN-13、EAN-8、UPC-A、ITF、CODE128、CODE39）按 ISO 标准条空模块编码渲染，二维码由 [qr.mbt](../qr.mbt) 生成 Model 2 矩阵。编码器按字节数和纠错级别选择版本，非 ASCII 内容加 UTF-8 ECI，分块计算 Reed-Solomon 纠错码，交织后按[二维码模块排列规则](https://www.thonky.com/qr-code-tutorial/module-placement-matrix)放置并比较八种掩码。SVG 保留四个模块的白边，数据超出容量时显示提示。实机仍使用打印机自己的二维码编码器。协议字段、参数范围和预览差异详见 [指令矩阵](REFERENCE.md#escpos-指令支持矩阵)。

### 门店计算与浏览器边界

`retail` 复用根包的销售单和退换货单类型。库存计划将同一 SKU 的正负数量合并为任意精度整数，核对范围后再转成 32 位库存。计算不修改商品表。网页展示预览，确认时复核原始记录并一起写入库存、历史和流水。预览入账时先对既有流水快照逐笔构建票据并编码，再由 `audit_refunds` 检查关联关系及已记录的库存差额。确认时复核快照原文，流水变化则阻止写入。新单关联的流水和完整备份使用 `validate_ledger` 严查退款金额。旧版超额退款可只读核对，不阻止无关新单，外部退货仍需人工核实。

原单选品只读同店成交流水。网页以原商品编号分组，按原行号展示名称、规格、单价和件数。选定数量后由 `plan_refund_items` 返回定价后的原商品行，复用 `Trade::amounts` 展示退回金额。点击替换时复核门店、原单号及流水快照。替换只更新退回草稿，入账时再统一计算库存和换货差额。

`sales_report` 接收调用方确定的本地营业日，按交易顺序返回分项金额。价款以分计算，跨 JSON 边界时用十进制字符串，网页按 `BigInt` 接收。金额超过 JavaScript 安全整数范围时仍可精确对账。商品排行只计算行金额，整单优惠在净收入里扣减一次。

`web/bridge` 处理 v1 库存空值、Unicode 大小写转换和错误信息。浏览器侧负责筛选、表单、扫码、存储权限、跨标签页锁和失败回滚。根包和 `retail` 都不依赖浏览器环境，也不会主动收款、发起网络请求或写入用户数据。

## 7. 持续集成与公共接口

[CI](https://github.com/wcx-dev-4837/moon-escpos/actions/workflows/ci.yml) 自动验证 Linux 和 Windows。手动运行时可[勾选 macOS](REFERENCE.md#ci-checks)。各平台共用验证步骤，固定 `moonc 1.0.0-rc3+59b6157b9`、`moon` 和 `moonrun 0.1.20261218`（`6ec65ea`），使用 Node.js 24。每个任务在检查前核对实际版本并写入日志。验证任务只读仓库，Linux 另负责差分、验包和网页测试。本次选中的平台全部通过后，只有主线的非 PR 运行可部署 Pages。

1. `moon fmt --check` 检查源文件与包配置。
2. `moon info --target all` 检查各后端的公开接口。将生成的 `.mbti` 与 HEAD 比较，并检查未纳入 Git 的新签名文件。接口变化时一起审阅 [核心库签名](../pkg.generated.mbti) 、[零售计算签名](../retail/pkg.generated.mbti) 和 [CLI 签名](../cmd/main/pkg.generated.mbti)。不要手工改写生成文件。
3. `moon check` 和 `moon build` 均带 `--deny-warn --target all`。四个后端分别运行 `moon test` 和 `moon test --release`，再运行三组下游示例。任何编译警告都会导致相应步骤失败。
4. `moon package` 生成归档。[验包脚本](https://github.com/wcx-dev-4837/moon-escpos/blob/main/.github/scripts/check-package.ps1) 从解压目录运行 CLI，用归档内三个 JSON 示例生成 SVG，和文档中的图逐行比对。脚本再用临时 `moon.work` 连接解压后的模块和独立消费者，验证外部导入、固定字节与 JSON 往返，并通过公开 API 运行库存与报表示例。

<a id="release"></a>

## 8. mooncakes.io 发布前检查

模块名为 `wcx-dev-4837/moon-escpos`。模块版本为 `0.4.4`，采用 MIT 许可证。支持的四个后端写入 [moon.mod](../moon.mod)。依赖仅来自 MoonBit 核心库。参见 [MoonBit 模块配置](https://docs.moonbitlang.com/en/latest/toolchain/moon/module.html) 和 [命令参考](https://docs.moonbitlang.com/en/latest/toolchain/moon/commands.html)。

1. 在干净检出目录运行[完整检查命令](REFERENCE.md#ci-checks)。用 `moon package --list` 核实源码、公共签名、许可证、文档、示例和三张预览完整。默认打包规则会排除隐藏目录与根目录的 `_build`。本地验包可在仓库根目录用 PowerShell 7.3 及以上版本运行 `./.github/scripts/check-package.ps1 -Scratch ([IO.Path]::GetTempPath())`。
2. 维护者运行 `moon whoami` 确认注册表身份。若尚未登录，运行 `moon login`。确认账号有权发布该命名空间，目标版本未占用，且发布内容与已通过 CI 的提交一致。
3. 运行 `moon publish --dry-run` 做注册表预检。预检要求登录，不会创建版本。仅在预检通过并决定正式发布后，由维护者手动执行 `moon publish`。CI 不会上传模块。
4. 发布后在未配置本地工作区依赖的独立项目中，按 [README 安装说明](../README.md#安装与最小示例) 指定发布版本并导入两个包。运行 `moon check --deny-warn --target all` 和 `moon test --target all`，确认注册表下载的版本能通过示例测试。
