# moon-escpos

**用 MoonBit 生成热敏小票，核对打印指令和门店账目。** 同一份订单可以输出 ESC/POS 字节、终端文本和 SVG 预览。没有打印机也能检验 58 mm / 80 mm 排版、原单退款与交班净额。

[![CI](https://github.com/wcx-dev-4837/moon-escpos/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/wcx-dev-4837/moon-escpos/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/LICENSE)
[![Language: MoonBit](https://img.shields.io/badge/Language-MoonBit-ff69b4.svg)](https://www.moonbitlang.com/)

[在线小票设计器](https://wcx-dev-4837.github.io/moon-escpos/) · [三分钟演示](#demo) · [从原单选品](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/docs/VERIFICATION.md#场景四--按原单退款) · [安装与最小示例](#install) · [九项验收对照](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/docs/VERIFICATION.md#checklist) · [测试与协议范围](#ci-checks)

**从源码试用**　安装 [MoonBit](https://www.moonbitlang.com/download/) 和 Git。验收要求 `moonc` 至少为 `1.0.0-rc3`，本仓库 CI 固定为 `1.0.0-rc3+59b6157b9`。已有源码时，直接在项目根目录从 `moonc -v` 开始。

```sh
git clone https://github.com/wcx-dev-4837/moon-escpos.git
cd moon-escpos
moonc -v
moon run examples/checkout
```

预期输出为 `TS-M 5 -> 3 | net 2200 cents | 2 units`。两件短袖各 12 元，整单减 2 元，库存从 5 件变为 3 件，净收 2200 分。这个[独立示例](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/examples/checkout/main.mbt)只用公开 API，无需 Node.js。

<a id="三分钟演示"></a>

## Demo

**三分钟演示**　想看一笔优惠如何影响换货和日结？在含 `web/demo.html` 的源码根目录用 Node.js 24 构建，无需安装 npm 依赖。

```sh
node web/build.mjs
```

双击生成的 **`_build/demo.html`**，选择 Chrome 打开。可以把这一个文件复制到离线电脑。演示使用内存中的虚拟门店，不读写已有订单，不收款，也不连接打印机。

| 按默认顺序操作 | 核对结果 |
|---|---|
| ① 销售开单，保留「立减 20 元」 | T 恤 69.00 元，卫衣 159.00 元，实收 **208.00 元**。白色 T 恤库存从 8 件减到 7 件。 |
| ② 点「查看退换」 | 白色 T 恤按原单折后价退回 62.95 元，换入 59.90 元的黑色 T 恤，顾客应收回 **3.05 元**。 |
| ③ 点「核对日结」再点「验证备份恢复」 | 本班净收 **204.95 元**。备份恢复到空店后，两笔流水、库存和净额与原记录一致。 |

点小票可放大。切换「字节」检查初始化指令 `1B 40`，再改为 80 mm，对比小票换行。点「重新开始」，选「整单九折」和「只退不换」，净收应为 **143.10 元**。[查看复现过程与计算依据](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/docs/VERIFICATION.md#demo)。

**0.4.6 版本**　可直接打开[在线演示](https://wcx-dev-4837.github.io/moon-escpos/demo.html)，或从 [GitHub Release](https://github.com/wcx-dev-4837/moon-escpos/releases/tag/v0.4.6) 下载离线 HTML 和独立安装示例。在设计器或演示的小票下方点「开源许可」，可查看项目和 MoonBit Core 的许可及署名。离线文件也可查阅。详见[变更记录](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/CHANGELOG.md)。

<a id="安装与最小示例"></a>

## Install

**安装与最小示例**　在仓库根目录运行 `moon run cmd/main -- --paper 80mm --format text` 可打印终端预览。CLI 内置订单实付 **636.00 元**。运行 `moon test` 可验证默认后端，运行 `moon test --target all` 还需 Node.js 和原生编译工具链。

### 在其他 MoonBit 项目中引用

在使用方模块根目录执行以下命令，从 [Mooncakes](https://mooncakes.io/docs/wcx-dev-4837/moon-escpos) 安装 0.4.6 版。

```sh
moon update
moon add wcx-dev-4837/moon-escpos@0.4.6
```

以下示例只在测试文件中调用库。在测试所在包的 `moon.pkg` 中加入以下导入。若在应用代码中使用这两个包，去掉末尾的 `for "test"`，可参照 [checkout 的配置](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/examples/checkout/moon.pkg)。

```moonbit
import {
  "wcx-dev-4837/moon-escpos" @escpos,
  "wcx-dev-4837/moon-escpos/retail",
} for "test"
```

在同一个包中保存以下文件为 `receipt_test.mbt`，运行 `moon test`。调用方可以分别使用排版库和门店计算包。完整库存示例见 [examples/checkout](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/examples/checkout/main.mbt)。

```moonbit
///|
test "receipt bytes and sale" {
  let receipt = @escpos.ReceiptBuilder::new(Mm58).text_line("OK").build()
  assert_eq(@escpos.bytes_to_hex(receipt.encode_escpos_checked()), "1B 40 4F 4B 0A")
  let trade : @retail.Trade = Sale(@escpos.default_demo_order())
  let report = @retail.sales_report([("2026-12-01", trade)])
  assert_eq(report.sales, 1)
  assert_eq(report.net, trade.amounts().net)
}
```

<a id="验证与深入使用"></a>

## CI checks

**验证与深入使用**　[协议库](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/pkg.generated.mbti)与[门店计算包](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/retail/pkg.generated.mbti)用 MoonBit 实现，支持 Wasm、Wasm GC、JavaScript 和 Native。网页用 JavaScript 处理交互、本地存储和设备连接。金额以整数分计算。

| 你想做什么 | 从这里开始 |
|---|---|
| 用门店数据开单、备份、补打 | [设计器使用手册](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/docs/USER_GUIDE.md) · [销售小票](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/docs/previews/sale.svg) · [退换货单](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/docs/previews/return.svg) |
| 将协议库接入其他程序 | [公开接口与示例](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/docs/REFERENCE.md#usage) · [打印网关](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/examples/gateway/main.mbt) · [退款核对](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/examples/refund_audit/main.mbt) |
| 核对编码和预览 | [指令矩阵](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/docs/REFERENCE.md#escpos-指令支持矩阵) · [协议覆盖与限制](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/docs/protocol-coverage.md) · [技术设计](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/docs/DESIGN.md) |
| 复现验收与测试 | [八个业务场景](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/docs/VERIFICATION.md) · [完整检查命令](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/docs/REFERENCE.md#ci-checks) · [CI 记录](https://github.com/wcx-dev-4837/moon-escpos/actions/workflows/ci.yml) |
| 了解项目历史与许可 | [开发里程碑](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/docs/REFERENCE.md#milestones) · [协作约定](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/AGENTS.md) · [第三方许可](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/THIRD_PARTY.md) · [选题查重](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/docs/competition/duplicate-check.md) · [AI 使用说明](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/AI_USE.md) |

**使用边界**　这里的小票用于零售交易记录，不提供税务发票开具或支付清算。设计器将数据保存在当前浏览器，请定期备份。实机中文字符、切刀和钱箱需在[目标机型上验证](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/docs/VERIFICATION.md#device-check)。本项目采用 [MIT 许可证](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/LICENSE)。
