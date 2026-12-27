# 参考标准与第三方许可边界

`wcx-dev-4837/moon-escpos`（含子包 `wcx-dev-4837/moon-escpos/retail`）是原创 MoonBit 实现，运行期仅依赖 `moonbitlang/core`（Apache-2.0）。仓库整体采用 MIT 许可证发布，未复制、派生或重新授权任何第三方实现源码与测试样本。

| 参考规范或软件 | 版本 / 固定提交 | 许可证 | 用途与洁净室边界 |
| --- | --- | --- | --- |
| [Epson ESC/POS Command Reference](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/) | 2026-12 查阅 | 公开行业指令文档 | 核对 `ESC @`、样式、`GS k`、`GS ( k`、`GS v 0`、`GS V`、`ESC p`、`ESC B`、`ESC t`、`FS &` 字节帧格式与参数范围；不复制原文段落、图表或商业字体 |
| ISO/IEC 18004、15420、15417、16388、16390 | 公开条码与二维码编码规则 | 标准算法规范 | 独立实现 SVG 预览用 QR Model 2（版本 1–40 及 UTF-8 ECI 26）与 EAN-13 / EAN-8 / UPC-A / CODE128 / CODE39 / ITF 条空模块计算 |
| [escpos-rs](https://github.com/fabienbellanger/escpos-rs) | `46a82c3d54c9852b5717d3a2662096f69667391a` | MIT | 仅参考链式构建命名与基础控制码常量的语义取舍；本项目采用不可变 `Receipt` IR、CJK 双宽折行、反解析器、双模预览与 `retail` 核算包，无代码移植 |
| [python-escpos](https://github.com/python-escpos/python-escpos) | `3.1` | MIT | 仅作 `scripts/differential.py` 外部开发测试依赖（通过 `Dummy` 打印机生成对照字节流），不随 Mooncakes 包分发，未复制源码或 fixture |
| [python-qrcode](https://github.com/lincolnloop/python-qrcode) | `8.2` / `8.3.1` | BSD-3-Clause | `scripts/differential.py` 使用 8.2 生成二维码矩阵进行差分。`web/qr.test.mjs` 使用 8.3.1 生成的离线像素摘要，无需在浏览器中安装 Python。 |
| [python-barcode](https://github.com/WhyNotHugo/python-barcode) | `0.15.1` | MIT | 仅作 `scripts/differential.py` 的一维条码模块序列独立对照预言机，非运行依赖 |
| [Playwright](https://github.com/microsoft/playwright) | `web/browser/package-lock.json` 固定版本 | Apache-2.0 | 仅在 CI 与本地 `web/browser` 目录执行 Chrome 多标签页并发备份回归测试，核心包与静态站点构建均不依赖 |

本仓库中的示例订单（`examples/*.json`）、预期预览图（`docs/previews/*.svg`）及位图样本均由本项目自行构造，不含真实门店顾客隐私或上游项目测试文件。项目不宣称获得 Epson 官方认证或商标授权，也不宣称覆盖全部 ESC/POS 厂商私有扩展指令；完整标准终点与当前实现差距见 [docs/protocol-coverage.md](docs/protocol-coverage.md)。
