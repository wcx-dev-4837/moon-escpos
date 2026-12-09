# 2026 MoonBit 黑客松（十二月赛）项目申报书

## 一、 项目基本信息

| 申报项 | 内容 |
| :--- | :--- |
| **项目名称** | `moon-escpos` —— 纯 MoonBit 热敏小票（ESC/POS 协议）声明式排版、二进制编码与虚拟预览库 |
| **申报赛季** | 2026 MoonBit 黑客松 · 十二月赛（第二赛季度） |
| **项目类别** | 月度新项目 |
| **参赛方向** | `01 工具库（Libraries）`（兼具 `04 开发者工具` 无硬件虚拟预览与协议反解析调试能力） |
| **申报人 GitHub ID** | `wcx-dev-4837` |
| **公开代码仓库** | [https://github.com/wcx-dev-4837/moon-escpos](https://github.com/wcx-dev-4837/moon-escpos) |
| **主要实现语言** | MoonBit（100% 纯 MoonBit 实现，零外部硬件驱动依赖） |
| **开源许可证** | MIT License |

---

## 二、 立项背景与生态价值

### 1. 解决的真实业务与工程痛点

在服装零售门店、餐饮茶饮、商超便利店及物流仓储等线下收银（POS）场景中，超过 90% 的热敏票据打印机遵循行业通用的 **ESC/POS 二进制控制指令协议**。在实际业务系统与开源软件开发中，票据打印模块长期存在三大工程痛点：

1. **底层控制字节手工拼接易错**：开发者往往需要直接拼接 `0x1B`（`ESC`）、`0x1D`（`GS`）等十六进制状态机指令序列，代码可读性差、状态复位遗漏频发；
2. **中英文混排多列对齐繁琐**：国内零售小票（例如服装门店的商品品名、颜色/尺码 SKU、数量、单价列）包含大量中文（CJK 双宽字符）与英文数字（ASCII 单宽字符）混排，在 58mm（32 列）与 80mm（48 列）热敏纸规格下极易出现错行与金额列不对齐；
3. **无物理硬件环境下难以预览与自动化测试**：在常规开发机或 CI 持续集成环境中没有连接真实热敏打印机时，既无法直观预览排版视觉效果，也难以对生成的二进制字节流做结构化断言测试。

### 2. MoonBit 生态查重与互补价值

经检索 MoonBit 官方包管理平台 `mooncakes.io` 与 GitHub 开源社区，当前 MoonBit 生态尚无面向 **ESC/POS 热敏打印协议** 或 **零售票据排版与仿真预览** 的开源工具库。

`moon-escpos` 旨在填补这一基础工具库空白，并充分发挥 MoonBit 的语言优势：

- 利用 **代数数据类型（ADT）与模式匹配** 构建类型安全的小票中间表示（Receipt IR）与二进制指令编解码器；
- 利用 MoonBit **多后端编译能力（Native / Wasm / JS）**，实现“同一套纯 MoonBit 排版逻辑，既可在后端直接生成下发给打印机的 ESC/POS 字节流，又可在终端或浏览器前端实时渲染高清仿真小票预览”。

---

## 三、 功能规划与项目边界

遵循赛事“边界清晰、能够在一个月内高质量交付并验证”的原则，本项目明确界定核心交付范围如下：

### 1. 核心交付功能（In-Scope）

1. **声明式小票文档模型（Receipt IR）与链式 Builder API**
   - 内置 `58mm`（32 ASCII 列 / 16 中文字符宽）、`80mm`（48 ASCII 列 / 24 中文字符宽）及自定义列宽规格；
   - 支持文本对齐（居左 / 居中 / 居右）、加粗、下划线、反白打印、1x–2x 倍宽倍高放大及样式一键复位；
   - 支持分隔线、走纸行数控制、全切纸与半切纸（`Full` / `Partial Cut`）指令建模；
   - 支持一维商品条形码（`EAN-13` / `CODE128`）与二维码（`QR Code`）票据元素。
2. **CJK 中英文混排宽度计算与智能表格排版**
   - 内置 Unicode 东亚字符显示宽度计算模块，精确处理中英文混排宽度；
   - 提供左右键值对齐行（`kv_line`）与多列零售明细行（超长商品名自动折行、数量与金额列严格右对齐）。
3. **ESC/POS 标准二进制编码器与指令流反解析校验器**
   - 将 `Receipt` 文档确定性地序列化为符合 Epson ESC/POS 规范的 `Bytes` 字节序列；
   - 内置轻量级 **指令流反解析器（Disassembler / Inspector）**，可将生成的 `Bytes` 还原为结构化指令事件序列，支持在无物理打印机环境下进行 100% 确定性的协议合规单元测试。
4. **双模虚拟小票渲染器（无硬件可视化验证）**
   - **终端字符画预览器（Text Preview）**：输出带纸张边框、切纸虚线与条码示意框的等宽文本小票，支持 MoonBit 快照测试（`inspect`）；
   - **高清仿真纸质小票渲染器（SVG Preview）**：输出独立可浏览的 `.svg` 矢量仿真热敏纸小票图像。
5. **典型实战可运行示例：服装门店收银出票（Apparel Store POS Demo）**
   - 提供开箱即用的服装零售门店收银结账出票示例程序，完整覆盖：品牌门店抬头、收银流水单号、多颜色/尺码服装 SKU 明细表格、会员折扣与满减促销汇总、实付及支付方式明细、7 天无理由退换货二维码与条码凭证。

### 2. 非目标边界（Out-of-Scope）

- 本项目专注于**跨平台纯协议指令编解码、排版引擎与虚拟小票渲染**，不绑定特定操作系统的私有 USB / 串口 / 蓝牙底层硬件驱动（业务调用方可将本库生成的 `Bytes` 通过任意网络 Socket、串口或系统打印队列直接发送至物理打印机）。

---

## 四、 技术架构与接口设计

### 1. 数据流架构

```text
链式排版 API (ReceiptBuilder)
        │
        ▼
统一小票文档中间表示 (Receipt IR / AST)
        ├──► [ESC/POS Encoder] ──► 标准打印机二进制字节流 (Bytes) ──► [Disassembler 协议校验]
        ├──► [Text Previewer]  ──► 终端等宽字符画仿真小票 (String / Snapshot Test)
        └──► [SVG Previewer]   ──► 矢量仿真纸质热敏小票图像 (.svg)
```

### 2. 模块划分

| 文件 / 模块 | 职责说明 |
| :--- | :--- |
| `moon.mod` / `moon.pkg` | MoonBit 模块元数据与包依赖配置（仅依赖官方 `moonbitlang/core`） |
| `types.mbt` | 纸宽规格（`PaperWidth`）、对齐模式、切纸模式与小票指令节点 AST（`ReceiptOp`、`Receipt`） |
| `width.mbt` | 中英文（CJK / ASCII）显示列宽计算、文本填充截断与多列自适应折行算法 |
| `builder.mbt` | 面向开发者的链式声明式小票构建器 `ReceiptBuilder` API |
| `encoder.mbt` | 标准 ESC/POS 十六进制控制指令编码器（输出 `Bytes`） |
| `inspector.mbt` | ESC/POS 二进制字节流反解析校验器（用于无硬件协议合规测试） |
| `preview_text.mbt` | 终端 ASCII/Unicode 仿真小票文本渲染器 |
| `preview_svg.mbt` | 矢量 SVG 仿真纸质热敏小票图像渲染器 |
| `escpos_test.mbt` | 覆盖排版对齐、二进制指令编码、反解析闭环与快照比对的完整单元测试集 |
| `cmd/main/main.mbt` | 服装店铺收银出票完整可运行 CLI 演示程序（同时导出 `.bin` 指令流与 `.svg` 小票预览） |

### 3. 核心 API 设计示例（服装门店收银出票）

```moonbit
let receipt = @escpos.ReceiptBuilder::new(PaperWidth::Mm80)
  .align(Align::Center)
  .bold(true)
  .scale(2, 2)
  .text_line("MOON APPAREL 旗舰店")
  .reset_style()
  .align(Align::Center)
  .text_line("门店收银凭据 / SALES RECEIPT")
  .divider('-')
  .kv_line("单号: POS-20261209-018", "收银员: 01")
  .divider('-')
  .row3("商品/规格", "数量", "金额")
  .row3("重磅连帽卫衣 (黑色/XL)", "x1", "299.00")
  .row3("直筒牛仔长裤 (复古蓝/L)", "x1", "259.00")
  .divider('-')
  .kv_line("商品合计", "558.00")
  .kv_line("冬季满 500 减 60", "-60.00")
  .bold(true)
  .kv_line("实付金额 (微信支付)", "RMB 498.00")
  .bold(false)
  .divider('=')
  .align(Align::Center)
  .qrcode("https://example.com/order/POS-20261209-018")
  .text_line("凭小票 7 天内吊牌完好可退换")
  .feed(3)
  .cut(CutMode::Partial)
  .build()

// 一套排版定义，三种输出形态：
let raw_bytes : Bytes = receipt.encode_escpos()
let ascii_preview : String = receipt.render_text()
let svg_preview : String = receipt.render_svg()
```

---

## 五、 十二月赛开发计划与里程碑

项目采用 **Build in Public** 模式推进，已在 GitHub 公开仓库建立对应阶段 Issues（`#1`～`#5`），按功能模块分批提交 PR 与测试记录：

| 阶段 | 时间规划 | 核心交付物与验证指标 | 对应仓库进度 |
| :--- | :--- | :--- | :--- |
| **M1** | 12 月 09 日 | 完成仓库立项、MIT 许可证、模块架构设计与核心 IR 基础类型骨架 | **已完成** |
| **M2** | 12 月 10 日 – 12 月 13 日 | 实现 CJK 中英文字符宽度计算、多列折行对齐排版与 `ReceiptBuilder` 链式 API，完成排版单元测试 | [Issue #1](https://github.com/wcx-dev-4837/moon-escpos/issues/1) |
| **M3** | 12 月 14 日 – 12 月 18 日 | 实现 ESC/POS 核心二进制编码器（初始化、样式、表格、EAN-13/CODE128 条码、QRCode、走纸切纸） | [Issue #2](https://github.com/wcx-dev-4837/moon-escpos/issues/2) |
| **M4** | 12 月 19 日 – 12 月 21 日 | 实现 ESC/POS 字节流反解析校验器与协议字节级回归测试集，确保编码闭环零误差 | [Issue #3](https://github.com/wcx-dev-4837/moon-escpos/issues/3) |
| **M5** | 12 月 22 日 – 12 月 25 日 | 实现终端字符画与 SVG 仿真纸质小票双模预览渲染器，补充快照测试 | [Issue #4](https://github.com/wcx-dev-4837/moon-escpos/issues/4) |
| **M6** | 12 月 26 日 – 验收截止前 | 完成服装门店收银小票完整示例程序、完善中英文 README 与 API 文档，执行全量测试并提交验收 | [Issue #5](https://github.com/wcx-dev-4837/moon-escpos/issues/5) |

---

## 六、 赛事验收标准合规对照

1. **01 MoonBit 为主**：核心排版引擎、协议编解码器、虚拟渲染器及可运行示例 100% 采用纯 MoonBit 编写。
2. **02 仓库公开**：托管于 GitHub 公开仓库（`wcx-dev-4837/moon-escpos`），通过清晰的 Milestone Issues、分支 PR 与渐进式 Commit 记录完整开发过程。
3. **03 能够运行**：提供完备的 `moon test` 单元测试与快照测试，以及一键运行的 `moon run cmd/main` 服装门店收银出票演示程序。
4. **04 工作有效**：本项目为十二月赛期间全新立项并完整实现的独立开源基础库，具备饱满的代码规模与自动化测试覆盖。
5. **05 开源合规**：采用标准 `MIT License` 开源协议，协议编码实现基于公开的 Epson ESC/POS 行业通用控制指令规范原创编写，并在文档中明确披露参考标准。
6. **06 AI 可解释**：所有模块职责单一、接口类型签名清晰，二进制协议编码均配有反解析断言测试与设计文档说明，申报人对全部技术选型、协议字节布局及代码质量负最终责任。
