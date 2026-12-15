# moon-escpos

**纯 MoonBit 实现的热敏小票打印机（ESC/POS 协议）声明式排版、二进制指令编码与虚拟小票预览库**  
*Declarative ESC/POS Thermal Receipt Layout, Bytecode Encoder & Virtual Preview Renderer in Pure MoonBit*

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)
[![Language: MoonBit](https://img.shields.io/badge/Language-MoonBit-ff69b4.svg)](https://www.moonbitlang.com/)

---

## 1. 项目背景与定位

在服装零售、餐饮、商超等线下门店收银（POS）场景中，超过 90% 的热敏票据打印机使用行业通用的 **ESC/POS 二进制控制协议**。在实际开发与测试中，开发者常面临三大痛点：

1. **底层字节拼接易错**：手工拼接 `0x1B` (`ESC`)、`0x1D` (`GS`) 等十六进制状态机指令可读性差、维护成本高；
2. **中英文混排对齐困难**：零售商品明细（如服装品名、颜色/尺码 SKU、数量、单价）包含大量中文双宽字符与 ASCII 单宽字符，在 58mm（32 列）与 80mm（48 列）热敏纸上极易错位；
3. **无硬件时难以调试与自动化测试**：开发阶段或 CI 环境中往往没有物理热敏打印机，难以直观验证排版效果与指令正确性。

**`moon-escpos`** 是一个 **100% 纯 MoonBit 实现、零外部硬件依赖** 的通用开源工具库。它通过统一的小票文档中间表示（Receipt IR），让同一份声明式排版代码能够同时输出：
- **标准 ESC/POS 二进制指令字节流（`Bytes`）** —— 可直接下发至物理热敏打印机；
- **终端字符画虚拟小票（ASCII / Unicode Box Preview）** —— 便于命令行预览与快照测试（Snapshot Test）；
- **高清矢量仿真小票（SVG Preview）** —— 便于 Web / Wasm 收银前端实时展示逼真的纸质小票效果。

---

## 2. 核心功能规划

- **声明式小票文档模型（Receipt IR）**
  - 支持 58mm（32 字符宽）与 80mm（48 字符宽）标准纸张规格配置；
  - 支持文本对齐（居左 / 居中 / 居右）、加粗、下划线、反白显色、1x–2x 倍宽倍高放大；
  - 支持多列自适应表格与键值行（内置东亚 CJK 字符显示宽度计算，自动折行与列对齐）；
  - 支持分隔线、走纸控制、蜂鸣提示、全切纸 / 半切纸（Partial / Full Cut）指令；
  - 支持一维商品条形码（EAN-13 / CODE128）与二维码（QR Code `GS ( k` 指令）节点建模。
- **ESC/POS 二进制编码与指令反解析（Codec & Inspector）**
  - 将 `Receipt` 文档确定性地序列化为符合 ESC/POS 规范的 `Bytes` 字节序列；
  - 内置轻量级指令流反解析器（Command Disassembler），将二进制指令还原为结构化指令事件列表，支持在无物理打印机环境下进行 100% 确定性的协议合规单元测试。
- **双模虚拟小票渲染器（Virtual Receipt Renderer）**
  - **终端文本预览器**：在终端输出带边框、切纸线与条码占位符的等宽模拟小票；
  - **SVG 仿真纸质预览器**：生成独立可浏览的 `.svg` 仿真热敏纸小票图像。
- **典型场景开箱示例：服装门店收银出票（Apparel Store POS Demo）**
  - 提供完整的服装零售收银小票构建示例（品牌抬头、收银单号、多尺码/颜色服装 SKU 明细表、会员折扣与满减优惠汇总、实付金额、退换货二维码与条码凭证）。

---

## 3. 架构与目录结构

```text
moon-escpos/
├── moon.mod                   # MoonBit 模块元数据定义
├── moon.pkg                   # 核心库包配置
├── pkg.generated.mbti         # 自动生成的模块公共接口签名文件
├── LICENSE                    # MIT 开源许可证
├── README.md                  # 项目说明文档
├── types.mbt                  # 纸张规格、对齐方式、字体样式与小票节点 AST (Receipt IR)
├── width.mbt                  # 中英文 CJK/ASCII 混排显示宽度计算与多列自动折行引擎
├── builder.mbt                # 链式声明式小票构建器 API (ReceiptBuilder)
├── encoder.mbt                # ESC/POS 标准二进制字节流编码器与十六进制工具
├── inspector.mbt              # ESC/POS 字节流反解析校验器 (Disassembler)
├── preview_text.mbt           # 终端 ASCII/Unicode 虚拟小票预览渲染器
├── preview_svg.mbt            # 矢量 SVG 仿真纸质热敏小票渲染器
├── raster.mbt                 # 单色点阵位图模型（ASCII 字符画缩放、PBM P1 解析、MSB 行字节打包与品牌店标）
├── json_codec.mbt             # 小票结构化 JSON 导入与导出编解码器
├── apparel_pos.mbt            # 服装门店收银订单精确计价（分）与票据模板
├── cli_order.mbt              # 命令行商品明细/JSON 解析与多格式输出管线
├── *_wbtest.mbt / *_test.mbt  # 单元、协议闭环、位图光栅、JSON 往返、CLI 参数与快照测试
└── cmd/main/                  # 可运行 CLI 入口：支持动态商品明细生成可打印字节流与虚拟预览
```

---

## 4. 快速上手与运行验证

### 运行全量测试与 CLI 出票工具

```bash
# 1. 运行单元与协议闭环测试
moon test

# 2. 默认演示模式：一键将内置商品明细编译为终端虚拟小票 + 可打印 ESC/POS 十六进制字节流 + 指令反解析清单
moon run cmd/main

# 3. 启用门店像素品牌 Logo (--logo)、现金支付自动弹开钱箱 (--payment 现金 / --open-drawer) 与出单蜂鸣 (--beep)
moon run cmd/main -- --logo --payment 现金 --beep --format all

# 4. 命令行自定义商品明细出票（支持 58mm/80mm 切换，以及 all/text/hex/disasm/svg/json 输出格式）
moon run cmd/main -- --paper 58mm --store "星辰女装店" --item "羊毛大衣,驼色/M,1,899.00" --item "真丝丝巾,香槟金,2,129.50" --discount 100.00 --format all

# 5. 仅导出可下发打印机的纯 ESC/POS 十六进制字节流或独立矢量 SVG 虚拟小票文件
moon run cmd/main -- --logo --item "加绒卫衣,黑色/XL,1,299.00" --format hex
moon run cmd/main --target wasm -- --logo --item "加绒卫衣,黑色/XL,1,299.00" --format svg > receipt.svg
```

### 自定义订单与错误处理

- 不传商品时保留演示订单。用 `--item` 替换演示商品后，折扣默认为零。例如 `--item "T恤,白色/M,1,9.99"` 的实付金额为 9.99 元。需要折扣时传入 `--discount`。
- `--order-json` 提供基础订单，其商品明细优先于 `--item`。显式传入的门店、单号、收银员、折扣、支付方式、条码和二维码参数可以放在 JSON 前后，都会覆盖对应字段。将 `--barcode` 或 `--qr` 设为空字符串可省略对应内容。
- 数量必须为正整数。单价和折扣按分存储，输入范围为 −21474836.48 至 21474836.47 元。行金额和订单合计使用任意精度整数计算。
- 参数解析或编码失败时，CLI 以状态码 `2` 退出。脚本应检查退出码再使用输出。当前 MoonBit 的 Wasm GC 运行时会把 `eprintln` 写到标准输出，重定向文件时建议使用 `--target wasm`、`--target js` 或 `--target native`。
- 库调用可用 `run_cli_args_result(args)` 区分成功输出与错误消息，也可用 `receipt.encode_escpos_checked()` 捕获 `EscposEncodeError`。兼容接口 `encode_escpos()` 遇到无法编码的内容时返回空字节串，避免打印残缺小票。
- EAN-13 接受 12 或 13 位数字。条码数据最多 255 字节，包含 CODE128 的码集前缀。二维码存储指令接受 1 至 7089 个 UTF-8 字节，实际可打印容量还取决于数据、纠错等级和设备。详见 Epson 的 [GS k](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lk.html) 和 [GS ( k Function 180](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_lk_fn180.html)。预览中的条码和二维码用于展示排版，无法用于验证扫码结果。

### 核心代码示例

```moonbit
// 方式 1：使用链式 ReceiptBuilder 自定义排版
let receipt = @escpos.ReceiptBuilder::new(@escpos.PaperWidth::Mm80)
  .center()
  .bold(true)
  .scale(2, 2)
  .text_line("MOON APPAREL 旗舰店")
  .reset_style()
  .center()
  .text_line("门店收银凭据 / SALES RECEIPT")
  .left()
  .divider('-')
  .kv_line("单号: POS-20261209-018", "收银员: 01")
  .divider('-')
  .row3("商品/规格", "数量", "金额")
  .row3("重磅加绒连帽卫衣 (黑色/XL)", "x1", "299.00")
  .row3("直筒牛仔长裤 (复古蓝/L)", "x1", "259.00")
  .divider('-')
  .kv_line("商品合计", "558.00")
  .kv_line("冬季满 500 减 60", "-60.00")
  .bold(true)
  .kv_line("实付金额 (微信支付)", "RMB 498.00")
  .reset_style()
  .divider('=')
  .center()
  .barcode(@escpos.BarcodeSystem::Ean13, "6901234567892", height=64)
  .qrcode("https://example.com/order/POS-20261209-018")
  .text_line("凭小票 7 天内吊牌完好可退换")
  .feed(3)
  .cut(@escpos.CutMode::Partial)
  .build()

// 1. 导出物理热敏打印机标准 ESC/POS 二进制字节流，并支持反解析调试
let raw_bytes : Bytes = receipt.encode_escpos()
let disasm_log : String = @escpos.disassemble_escpos(raw_bytes)

// 2. 在无打印机环境下直接生成终端虚拟小票或矢量 SVG 仿真小票
let ascii_preview : String = receipt.render_text()
let svg_preview : String = receipt.render_svg()

// 3. 结构化 JSON 模板无损导入导出
let json_str : String = receipt.to_json_string()
```

### `moon run cmd/main` 终端虚拟小票实测输出

```text
+--------------------------------------------------+
|               MOON APPAREL 旗舰店                |
|              销售小票 SALES RECEIPT              |
| ------------------------------------------------ |
| 单号                            POS-20261209-018 |
| 收银员                           小月 (工号 007) |
| ------------------------------------------------ |
| 重磅加绒连帽卫衣 (黑色/XL)                       |
|   HD-XL-BLK @299.00                x1     299.00 |
| 直筒牛仔长裤 (复古蓝/L)                          |
|   JN-L-BLU @259.00                 x1     259.00 |
| 纯棉基础短袖T恤 (白色/M)                         |
|   TS-M-WHT @69.00                  x2     138.00 |
| ------------------------------------------------ |
| 小计                                      696.00 |
| 会员立减                                  -60.00 |
| 实付金额 (微信支付)                   RMB 636.00 |
| ================================================ |
|              || ||| | |||| | || |||              |
|          [BARCODE Ean13: 6901234567892]          |
|                  6901234567892                   |
|                扫码查看退换货政策                |
| [QR (M): https://example.com/order/POS-20261209- |
|                       018]                       |
|             谢谢惠顾，欢迎再次光临！             |
|                                                  |
|                                                  |
|                                                  |
+- - - - - - - - - - - - - - - - - - - - - - - - - +
```

---

## 5. 开发路线图（2026 十二月赛里程碑）

### Phase 1：初审核心 MVP（已完成）
- [x] **M1：项目立项与工程骨架初始化**（模块定义、架构设计、基础类型骨架）
- [x] **M2：小票文档 AST 与链式 Builder API**（样式状态、58mm/80mm 规格、中英文双宽对齐排版）
- [x] **M3：ESC/POS 核心指令二进制编码器**（`ESC @` 初始化、对齐、倍宽倍高、加粗、走纸、切纸、条码与 QRCode 指令）
- [x] **M4：指令流反解析器与协议单元测试集**（验证每条生成指令的字节序列精确符合 ESC/POS 规范）
- [x] **M5：双模虚拟小票渲染器**（终端字符仿真预览 + SVG 纸质仿真小票输出）
- [x] **M6–M7：JSON 票据模板互转、命令行动态商品明细出票管线与回归测试（162 项测试通过）**

### Phase 2：集中开发期功能深化与生态发布（进行中）
- [x] **M8：商用外设指令与光栅单色位图打印**（收银钱箱弹开脉冲 `ESC p`、蜂鸣提示 `ESC B` 与 `GS v 0` 像素品牌 Logo 位图编解码及预览 —— [Issue #12](https://github.com/wcx-dev-4837/moon-escpos/issues/12)）
- [ ] **M9：服装门店全场景三联票据套件**（退换货红字冲销单 + 收银员交接班日结 Z-Report 对账单与 CLI 模板支持 —— [Issue #13](https://github.com/wcx-dev-4837/moon-escpos/issues/13)）
- [ ] **M10：GitHub Actions 自动化 CI 与官方包仓库发布**（零警告编译/全量测试门禁、完整指令对照矩阵文档与 `mooncakes.io` 发布 —— [Issue #14](https://github.com/wcx-dev-4837/moon-escpos/issues/14)）
- [ ] **M11：在线交互式热敏小票设计器（Web Playground）**（基于 MoonBit JS 后端的纯静态浏览器实时排版、SVG 仿真小票与 `.bin`/`.svg` 下载页 —— [Issue #15](https://github.com/wcx-dev-4837/moon-escpos/issues/15)）

---

## 6. 开源合规与参考标准

- **开源协议**：本项目基于 [MIT License](./LICENSE) 开源发布。
- **实现说明**：本项目为纯 MoonBit 原创编写的协议与排版工具库，指令编码参考公开的 **Epson ESC/POS Command Reference** 行业通用打印控制规范。
