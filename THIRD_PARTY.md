# 参考标准与第三方许可边界

`wcx-dev-4837/moon-escpos`（含子包 `wcx-dev-4837/moon-escpos/retail`）是原创 MoonBit 实现，项目代码按 [MIT](LICENSE) 发布，运行期仅依赖 [MoonBit Core](https://github.com/moonbitlang/core)（Apache-2.0）。

## 网页分发

设计器与演示包含编译后的 MoonBit Core 代码。点击小票预览下方的「开源许可」，可分别展开项目 MIT 许可、Core 的 [Apache 2.0 许可](https://www.apache.org/licenses/LICENSE-2.0)与完整 `NOTICE`。离线单文件内嵌相同文本。第三方组件保留各自的许可和署名。

[构建脚本](web/build.mjs)从本次 JS 构建记录定位 Core，读取其 `LICENSE`、`NOTICE` 和项目根目录的 `LICENSE`。缺少文件或内容为空会中止构建。升级工具链时请重新构建，并运行[浏览器测试](web/browser/licenses.test.cjs)核对三个入口。

## 参考资料与开发依赖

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
