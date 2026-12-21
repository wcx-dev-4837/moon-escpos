# `moon-escpos` 选题检索与语义查重记录

初始检索日期：2026-12-09；终审范围复核日期：2026-12-21。以下结论仅覆盖公开检索与实际阅读的仓库范围，不声称穷尽私有、未索引、改名或此后新建的项目。

## 检索矩阵与公开结果

检索同时覆盖 Mooncakes 包注册表、GitHub 仓库搜索与邻近光学符号/条码仓库源码核查，不把单一关键词无结果当作唯一性证明：

- **Mooncakes 注册表**：检索 `escpos`、`esc-pos`、`thermal`、`receipt`、`pos`；立项创建前均无 ESC/POS 票据协议或热敏排版模块。发布 `0.2.0`–`0.3.1` 后，`escpos` 精确命中本模块 `wcx-dev-4837/moon-escpos`。
- **GitHub 仓库检索（2026-12-21 复核）**：
  - `escpos language:MoonBit`：返回 1 项（本项目 `wcx-dev-4837/moon-escpos`）。
  - `esc-pos language:MoonBit`：返回 1 项（本项目 `wcx-dev-4837/moon-escpos`）。
  - `thermal printer language:MoonBit`：返回 0 项。
  - `receipt moonbit`：返回 1 项（本项目 `wcx-dev-4837/moon-escpos`）。

## 邻近 MoonBit 项目能力边界核对

针对项目内部用于虚拟小票 SVG 渲染的一维条码与二维码子模块，额外检索并核对了 MoonBit 生态中的邻近条码/二维码仓库，确认核心问题域与交付边界不构成重复造轮：

| 邻近仓库 | 核对提交与许可证 | 该项目定位与边界 | 与 `moon-escpos` 的实质差异 |
| --- | --- | --- | --- |
| `Qlcdsba/moonbit-barcoder` | `9cf91b03816773ddc4abba38c3b4935100e4bfef`（Apache-2.0，2026-08 维护） | 物流场景 GS1-128 / Code 128 应用标识符（AI）字符串解析工具 | 属于条码文本语义解析，不含任何 ESC/POS 二进制打印协议、小票排版、条空图形渲染或零售对账逻辑 |
| `caozhanhao/qrcode.mbt` | `a5d58badaf9e41431b259522dd67cc28766c28ff`（Apache-2.0，2025-06 维护） | 独立二维码矩阵生成库 | 仅处理独立 QR 编码；不涉及热敏打印机 `GS ( k` 指令帧编解码、CJK 票据多列排版、一维条码、光栅抖动或 POS 核算 |
| `allenli178/moon-qrcode` | `eb2d3a563ef93a583cfe8612829de716e76b35b6`（Apache-2.0，2026-10 维护） | 独立二维码编码仓库 | 同上；`moon-escpos` 保持 `moonbitlang/core` 零外部依赖，`qr.mbt`（含 UTF-8 ECI 26）专门服务于热敏小票 `QrCode` 节点的无硬件 SVG 仿真闭环 |
| `elchika-inc/moonqr` | `af78a7aaaa60dd61c4247d691cc68d985c7bf1c5`（Apache-2.0，2026-12-12 维护） | 浏览器侧二维码编解码库（晚于本项目 2026-12-09 立项） | 专注于通用二维码图像识别与生成，无 ESC/POS 打印机控制协议、小票虚拟预览或门店进销存对账能力 |

## 用户任务与独立下游闭环

项目需求来源于线下零售门店收银、打印网关服务与无打印机 CI 调试三类可验证任务，而非主观估算的用户规模：

1. **打印网关与收银客户端开发者（[examples/gateway](../../examples/gateway/main.mbt)）**：将 PGM 灰度店标半色调抖动、CJK 商品明细、条码与二维码编译为受检的 ESC/POS `Bytes`，并在客户补打时从 IR 层安全剥离钱箱脉冲指令。
2. **门店进销存与收银系统集成方（[examples/checkout](../../examples/checkout/main.mbt)）**：使用 `wcx-dev-4837/moon-escpos/retail` 计算带 `BigInt` 溢出保护的库存扣减计划、核对流水账本并汇总营业日报。
3. **财务对账与退换货核算流程（[examples/refund_audit](../../examples/refund_audit/main.mbt)）**：用 Hamilton 最大余数法按行分摊整单优惠，执行无舍入套利的分批退货分值计算，生成红字冲销小票指令并导出防公式注入的对账 CSV。
