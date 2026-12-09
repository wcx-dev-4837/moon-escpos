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
├── LICENSE                    # MIT 开源许可证
├── README.md                  # 项目说明文档
├── types.mbt                  # 纸张规格、对齐方式、字体样式与小票节点 AST (Receipt IR)
├── width.mbt                  # 中英文混排显示宽度计算与智能列排版辅助函数（规划）
├── builder.mbt                # 链式声明式小票构建器 API (ReceiptBuilder)（规划）
├── encoder.mbt                # ESC/POS 标准二进制字节流编码器与指令反解析校验（规划）
├── preview_text.mbt           # 终端 ASCII/Unicode 虚拟小票预览渲染器（规划）
├── preview_svg.mbt            # 矢量 SVG 仿真纸质小票渲染器（规划）
├── escpos_test.mbt            # 核心协议与排版快照测试集
└── cmd/main/                  # 可运行示例：服装店铺收银结账小票生成与预览 Demo
```

---

## 4. 快速体验示例（设计预览）

```moonbit
// 构建一张 80mm 服装门店收银小票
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

// 1. 导出物理热敏打印机 ESC/POS 二进制字节流
let raw_bytes : Bytes = receipt.encode_escpos()

// 2. 在无打印机环境下直接生成终端虚拟小票或 SVG 预览
let ascii_preview : String = receipt.render_text()
let svg_preview : String = receipt.render_svg()
```

---

## 5. 开发路线图（2026 十二月赛里程碑）

- [x] **M1：项目立项与工程骨架初始化**（模块定义、架构设计、基础类型骨架）
- [ ] **M2：小票文档 AST 与链式 Builder API**（样式状态、58mm/80mm 规格、中英文双宽对齐排版）
- [ ] **M3：ESC/POS 核心指令二进制编码器**（`ESC @` 初始化、对齐、倍宽倍高、加粗、走纸、切纸、条码与 QRCode 指令）
- [ ] **M4：指令流反解析器与协议单元测试集**（验证每条生成指令的字节序列精确符合 ESC/POS 规范）
- [ ] **M5：双模虚拟小票渲染器**（终端字符仿真预览 + SVG 纸质仿真小票输出）
- [ ] **M6：服装门店收银小票完整示例、文档完善与验收交付**

---

## 6. 开源合规与参考标准

- **开源协议**：本项目基于 [MIT License](./LICENSE) 开源发布。
- **实现说明**：本项目为纯 MoonBit 原创编写的协议与排版工具库，指令编码参考公开的 **Epson ESC/POS Command Reference** 行业通用打印控制规范。
