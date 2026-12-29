# 协议、命令行与开发参考

[返回首页](../README.md) · [三联票据预览](#三联票据预览) · [指令矩阵](#escpos-指令支持矩阵) · [测试与构建](#ci-checks) · [命令行与代码示例](#usage) · [里程碑](#milestones)

所有命令均从仓库根目录运行。网页操作另见[小票设计器使用手册](USER_GUIDE.md)。

## 1. 项目背景与定位

在服装零售、餐饮和商超等门店，热敏打印机常用 **ESC/POS 二进制控制协议**。开发和测试小票时，通常需要解决三个问题。

1. **底层字节拼接易错**：手工拼接 `0x1B` (`ESC`)、`0x1D` (`GS`) 等十六进制状态机指令可读性差、维护成本高；
2. **中英文混排对齐困难**：零售商品明细（如服装品名、颜色/尺码 SKU、数量、单价）包含大量中文双宽字符与 ASCII 单宽字符，在 58mm（32 列）与 80mm（48 列）热敏纸上极易错位；
3. **无硬件时难以调试与自动化测试**：开发阶段或 CI 环境中往往没有物理热敏打印机，难以直观验证排版效果与指令正确性。

**`moon-escpos`** 是一个 **以 MoonBit 实现协议和门店计算** 的通用开源工具库。它通过统一的小票文档中间表示（Receipt IR），让同一份声明式排版代码能够同时输出：
- **标准 ESC/POS 二进制指令字节流（`Bytes`）** —— 可直接下发至物理热敏打印机；
- **终端字符画虚拟小票（ASCII / Unicode Box Preview）** —— 便于命令行预览与快照测试（Snapshot Test）；
- **高清矢量仿真小票（SVG Preview）** —— 便于 Web / Wasm 收银前端实时展示逼真的纸质小票效果。

---

## 2. 核心功能

- **声明式小票文档模型（Receipt IR）**
  - 支持 58mm（32 字符宽）与 80mm（48 字符宽）标准纸张规格配置；
  - 支持文本对齐（居左 / 居中 / 居右）、加粗、下划线、反白显色、1x–2x 倍宽倍高放大；
  - 支持多列自适应表格与键值行（内置东亚 CJK 字符显示宽度计算，自动折行与列对齐）；
  - 支持分隔线、走纸控制、蜂鸣提示、全切纸 / 半切纸（Partial / Full Cut）、代码页选择（`ESC t`）与汉字模式开关（`FS &` / `FS .`）指令；
  - 支持六种一维商品与物流条形码（EAN-13 / EAN-8 / UPC-A / ITF / CODE39 / CODE128）、二维码、光栅位图（含 Floyd-Steinberg / Atkinson 灰度误差扩散抖动与 PGM `P2` / PBM `P1` 解析）和钱箱脉冲。
- **ESC/POS 二进制编码与指令反解析（Codec & Inspector）**
  - 将 `Receipt` 文档确定性地序列化为符合 ESC/POS 规范的 `Bytes` 字节序列；
  - 内置轻量级指令流反解析器（Command Disassembler），将二进制指令还原为结构化指令事件列表，支持在无物理打印机环境下进行 逐字节验证支持的指令。
- **双模虚拟小票渲染器（Virtual Receipt Renderer）**
  - **终端文本预览器**：在终端输出带边框、切纸线与条码占位符的等宽模拟小票；
  - **SVG 仿真纸质预览器**：生成独立可浏览的 `.svg` 仿真热敏纸小票图像。
- **典型场景开箱示例：服装门店收银出票（Apparel Store POS Demo）**
  - 提供完整的服装零售收银小票构建示例（品牌抬头、收银单号、多尺码/颜色服装 SKU 明细表、会员折扣与满减优惠汇总、实付金额、退换货二维码与条码凭证）。

### 三联票据预览

这三张 58mm 小票由 CLI 直接生成。点击表头可查看输入数据，点击小票可查看原尺寸 SVG。

| [销售小票](../examples/sale.json) | [退换货红字冲销单](../examples/return.json) | [交接班日结单](../examples/zreport.json) |
| :---: | :---: | :---: |
| [![销售小票，实付 208.00 元](previews/sale.svg)](previews/sale.svg) | [![退换货单，原路退回 3.05 元](previews/return.svg)](previews/return.svg) | [![日结单，净实收 1328.85 元](previews/zreport.svg)](previews/zreport.svg) |
| 整单立减 20 元，实付 208.00 元 | 折后 62.95 元换 59.90 元，退 3.05 元 | 四笔销售、一笔退换，净收 1328.85 元 |

网页销售和退换货示例使用同一原销售单号。短袖原价 69 元，分摊优惠 6.05 元后按 62.95 元退回。此处的日结示例使用独立的五笔流水。三分钟演示只计算刚刚生成的销售和退换两笔，净额不同。可在 Bash 中运行以下命令重建预览。

```bash
for template in sale return zreport; do
  moon run cmd/main -- --template "$template" --paper 58mm \
    --order-json "$(cat examples/$template.json)" --format svg > "docs/previews/$template.svg"
done
```

### ESC/POS 指令支持矩阵

下表对应 [编码器](../encoder.mbt) 和 [反解析器](../inspector.mbt)。固定字节以十六进制表示，参数范围用十进制表示。低字节在前。每种操作都可通过小票 JSON 保存和恢复。

| 操作或构建方法 | 指令与字节 | 反解析事件 | 参数及预览行为 |
| --- | --- | --- | --- |
| `Init` / `new` | ESC @ · `1B 40` | `EvInit` | 恢复默认样式和整行宽度 |
| `SetAlign` / `align` | ESC a · `1B 61 n` | `EvAlign` | 0 左、1 中、2 右 |
| `SetBold` / `bold` | ESC E · `1B 45 n` | `EvBold` | 0 关、1 开，SVG 显示粗体 |
| `SetUnderline` / `underline` | ESC - · `1B 2D n` | `EvUnderline` | 0 关、1 单线、2 双线，SVG 统一显示下划线 |
| `SetInvert` / `invert` | GS B · `1D 42 n` | `EvInvert` | 0 关、1 开，SVG 显示反白 |
| `SetScale` / `scale` | GS ! · `1D 21 n` | `EvScale` | 高、低半字节分别为宽、高倍率减一。构建器支持 1–2 倍，直接编码支持 1–8 倍 |
| `ResetStyle` / `reset_style` | ESC a、ESC E、ESC -、GS B、GS ! 各带 `00` | 依次产生上述五个样式事件 | 保留票据内容并恢复左对齐和默认字形 |
| `TextLine` / `text_line` | 每行 UTF-8 + LF · `0A` | `EvTextLine` | 按有效列宽折行，保留空行 |
| `Divider` / `divider` | 重复字符 + LF | `EvTextLine` | 按显示宽度计算重复次数 |
| `KvLine` / `kv_line` | 排版文本 + LF | `EvTextLine` | 左键右值，溢出时分行 |
| `Row3` / `row3` | 排版文本 + LF | `EvTextLine` | 品名、数量、金额三列对齐，窄纸自动换行 |
| `Row4` / `row4` | 排版文本 + LF | `EvTextLine` | 品名、单价、数量、金额四列对齐，窄纸自动分层 |
| `Barcode` 高度 | GS h · `1D 68 h` | `EvBarcodeHeight` | 1–255 点，默认 64 |
| `barcode(UpcA, …)` | GS k · `1D 6B 41 n data` | `EvBarcode` | 11 或 12 位数字，SVG 按 ISO 模块渲染 |
| `barcode(Ean13, …)` | GS k · `1D 6B 43 n data` | `EvBarcode` | 12 或 13 位数字，未校验校验位 |
| `barcode(Ean8, …)` | GS k · `1D 6B 44 n data` | `EvBarcode` | 7 或 8 位数字，7 位时 SVG 自动补算校验位 |
| `barcode(Code39, …)` | GS k · `1D 6B 45 n data` | `EvBarcode` | 1–255 字节，大写字母、数字、空格和 `$%+-./`，`*` 仅允许用作首尾标记 |
| `barcode(Itf, …)` | GS k · `1D 6B 46 n data` | `EvBarcode` | 2–254 位偶数长度纯数字（交叉二五码） |
| `barcode(Code128, …)` | GS k · `1D 6B 49 n data` | `EvBarcode` | 默认使用码集 B。显式 `{A`、`{B`、`{C` 按打印机格式解析，含前缀最多 255 字节 |
| `QrCode` / `qrcode` 选型 | GS ( k · `1D 28 6B 04 00 31 41 32 00` | `EvQrModel` | 编码固定 Model 2 |
| 二维码尺寸 | `1D 28 6B 03 00 31 43 n` | `EvQrSize` | 1–8 点，默认 6 |
| 二维码纠错 | `1D 28 6B 03 00 31 45 n` | `EvQrEc` | L/M/Q/H 对应 `30/31/32/33`，默认 M |
| 二维码存储 | `1D 28 6B pL pH 31 50 30 data` | `EvQrStore` | UTF-8 字节数为 1–7089，长度字段为字节数加 3 |
| 二维码打印 | `1D 28 6B 03 00 31 51 30` | `EvQrPrint` | SVG 生成可扫码的 Model 2 矩阵，终端显示内容 |
| `Feed` / `feed` | ESC d · `1B 64 n` | `EvFeed` | 非正数不输出，单次最多 255 行 |
| `Cut` / `cut` | GS V · `1D 56 m` | `EvCut` | 0 全切、1 半切，终端使用不同切纸线 |
| `PulseDrawer` / `pulse_drawer` | ESC p · `1B 70 m t1 t2` | `EvPulseDrawer` | 0 为引脚 2，1 为引脚 5。通断时间各 2–510 ms，向下取整为 2 ms 单位 |
| `Beep` / `beep` | ESC B · `1B 42 n t` | `EvBeep` | 次数和时长单位各 1–9，依赖机型的蜂鸣扩展 |
| `RasterImage` / `raster_image` | GS v 0 · `1D 76 30 m xL xH yL yH data` | `EvRasterImage` | x 为每行字节数，y 为行数。模式 0–3 对应原尺寸、倍宽、倍高、双倍宽高 |
| `SelectCodePage` / `code_page` | ESC t · `1B 74 n` | `EvCodePage` | 选择单字节字符代码页 `0..=255` |
| `SetChineseMode` / `chinese_mode` | FS & · `1C 26` / FS . · `1C 2E` | `EvChineseMode` | 开启或退出打印机多字节汉字模式 |

反解析只能还原字节流中的事件。例如表格和分隔线已经变成文本行，未知或截断指令会产生 `EvUnknown`。终端预览用等宽文字模拟排版，SVG 呈现更多字形效果，一维条码和二维码均可扫码验证。实机需支持对应指令和 UTF-8 文本。详见 [技术设计](DESIGN.md) 和 [公共接口](../pkg.generated.mbti)。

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
├── barcode_svg.mbt            # ISO 标准一维条码（EAN-13 / EAN-8 / UPC-A / ITF / CODE128 / CODE39）模块编码器
├── raster.mbt                 # 单色点阵位图与灰度抖动引擎（Floyd-Steinberg / Atkinson、PGM P2 / PBM P1 解析与店标）
├── json_codec.mbt             # 小票结构化 JSON 导入与导出编解码器
├── apparel_pos.mbt            # 服装门店收银订单精确计价（分）与票据模板
├── return_exchange.mbt        # 退换货红字冲销、补退差额与签字栏
├── shift_settlement.mbt       # 交接班日结、分渠道净收款与 SKU 排行
├── retail/                    # 商品检索/扫码、优惠精确分摊与部分退货、库存计划、流水核对、销售报表与防注入 CSV 导出
├── retail_templates.mbt       # 模板选择与退换货、日结演示数据
├── examples/                  # 销售/退换/日结订单 JSON 及 checkout、gateway、refund_audit 三个纯公开 API 工作流
├── scripts/                   # 跨语言独立预言机差分测试 (differential.py)、CLI 契约测试与仓库自审脚本 (audit.py)
├── cli_order.mbt              # 命令行商品明细/JSON 解析与多格式输出管线
├── *_wbtest.mbt / *_test.mbt  # 单元、协议闭环、全前缀截断对抗 (hostile_wbtest.mbt)、JSON 往返与快照测试
├── cmd/main/                  # 可运行 CLI 入口：支持动态商品明细生成可打印字节流与虚拟预览
└── web/                       # 在线小票设计器（MoonBit JS 桥接、商品库选品、历史订单与 WebUSB/串口直打）
```

---

## 4. 快速上手与运行验证

<a id="ci-checks"></a>

### CI 与发布前检查

[CI 工作流](https://github.com/wcx-dev-4837/moon-escpos/blob/main/.github/workflows/ci.yml) 在分支推送、标签推送和 PR 时自动验证 Linux、Windows。各平台核验固定工具链，在四个后端执行检查、构建、普通测试、Release 测试和三组示例。Linux 另行执行独立差分、验包和网页测试。

需要验证 Apple Silicon 时，打开 [Actions → CI](https://github.com/wcx-dev-4837/moon-escpos/actions/workflows/ci.yml)，点击 **Run workflow**，选择包含此变更的分支，勾选「同时运行 macOS 检查（Apple Silicon）」后运行。也可以在仓库根目录执行

```sh
gh workflow run ci.yml --ref main -f include_macos=true
```

不勾选或省略 `include_macos` 时，只运行 Linux 和 Windows。勾选后，作业列表应多出 `MoonBit (macos-latest)`。主线手动运行也会在所选平台全部通过后部署 Pages。若只想验证代码，请选非主线分支。重新运行旧任务会使用原提交的工作流。

从完整的 Git 克隆根目录执行以下 Bash 命令。准备 Node.js 24、npm、Google Chrome、PowerShell 7.3 或更新版本、原生编译工具链和 Python 3.11 或更新版本（自审使用 `tomllib`）。在 Linux 或 macOS 上用 `python3 -m venv .venv && source .venv/bin/activate` 创建并激活隔离环境。Windows Git Bash 用户可用 `py -3 -m venv .venv && source .venv/Scripts/activate`。

```bash
moon fmt --check
moon info --target all
git diff --exit-code HEAD -- '*.mbti'
test -z "$(git ls-files --others --exclude-standard -- '*.mbti')"
moon check --deny-warn --target all
moon build --deny-warn --target all
moon test --deny-warn --target all
moon test --release --deny-warn --target all
for target in wasm-gc wasm js native; do
  moon run examples/checkout --deny-warn --target "$target"
  moon run examples/gateway --deny-warn --target "$target"
  moon run examples/refund_audit --deny-warn --target "$target"
done
python -m pip install python-escpos==3.1 qrcode==8.2 python-barcode==0.15.1
python scripts/differential.py
python scripts/cli_smoke.py
python scripts/test_audit.py
python scripts/audit.py
moon clean
moon package
pwsh -File .github/scripts/check-package.ps1 -Scratch "$(mktemp -d)"
node web/build.mjs
node --test web/*.test.mjs
npm ci --prefix web/browser --ignore-scripts --no-audit --no-fund
node --test web/browser/*.test.cjs
```

若主动调整公共 API，请审阅并一并提交生成的签名。CI 还会解压发布包、比对三张预览并在独立模块中验证三个纯公开接口下游工作流（`examples/checkout`、`examples/gateway`、`examples/refund_audit`）。[发布检查](DESIGN.md#release)说明如何核对注册表版本与独立安装结果。

<a id="usage"></a>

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

### 销售、退换货与交接班日结

省略 `--template` 时沿用销售小票。三个模板都支持 `--paper`、`--format`、`--logo`、`--beep` 和 `--open-drawer`。省略 `--order-json` 可直接试用内置示例。

```bash
moon run cmd/main -- --template sale --format text
moon run cmd/main -- --template return --paper 58mm --format text
moon run cmd/main -- --template zreport --paper 80mm --format text
```

在 PowerShell 7.3 及以上版本中，可从项目根目录读取 [退换货示例](../examples/return.json) 和 [日结示例](../examples/zreport.json)。

```powershell
$refund = Get-Content -Raw -Encoding utf8 examples/return.json
moon run cmd/main -- --template return --order-json $refund --format text
$shift = Get-Content -Raw -Encoding utf8 examples/zreport.json
moon run cmd/main -- --template zreport --order-json $shift --format text
```

在 Bash 中可用 `moon run cmd/main -- --template zreport --order-json "$(cat examples/zreport.json)" --format text`。输入为业务 JSON，`--format json` 输出为可交给 `receipt_from_json_string` 的小票排版指令。

**退换货单**通过 `original_order_no` 关联原销售单。商品数量填正整数，单价填非负整数分。退回商品使用已分摊原单折扣的实际可退单价，换新品使用本次成交单价。纯退货时传入 `"exchange_items": []`。

- 导入 `examples/return.json` 时退回 62.95 元、换新 59.90 元，原路退回微信支付 3.05 元。CLI 不指定订单时使用另一组销售和退换数据，短袖折后 63.05 元，换新后应退 3.15 元。换新金额较高时打印需补差价。等额换货无需收退款。
- `payment_method` 指本次差额走的渠道。现金有差额时自动开钱箱，等额换货与日结单只在显式指定 `--open-drawer` 时开钱箱。库只生成票据和打印指令，不执行资金划转。

**交接班日结单**接收同一门店和班次的 `sales`、`returns` 流水。每笔交易填写门店本地时间 `YYYY-MM-DD HH:MM` 或 `YYYY-MM-DD HH:MM:SS`。如果 JSON 中的 `shift_start` 或 `shift_end` 缺省、为 `null` 或为空字符串，系统会用首笔交易时间补全开始时间，用末笔交易时间补全结束时间。空班次须提供两个边界。流水超出班次时会报错。

- 净实收 = 销售毛额 − 销售折扣 − 退回金额 + 换新金额。示例四笔销售和一笔退换合计 1328.85 元，微信支付 632.85 元、支付宝 259.00 元、现金 138.00 元、银行卡 299.00 元。其他渠道按原名称单列。
- 热销榜按 SKU 合并销售件数和换新件数，扣除退回件数。合并时去掉编号首尾空白，忽略英文字母大小写。网页从历史订单生成日结时还会按销售报表的规则处理其他 Unicode 字母的大小写。只列净销量为正的 SKU，销量相同按 SKU 字典序排列。

MoonBit 调用方可用 `ReturnExchangeOrder::totals()` 和 `ShiftSettlementReport::totals()` 获取精确合计，或用 `build_return_exchange_receipt` 和 `build_shift_settlement_receipt` 创建小票。无效业务数据会抛出 `RetailError`。已有代码若手动构造 `CliConfig`，请补充 `template: Sale`。使用 `parse_cli_args` 的调用方可直接调用 `cfg.build_receipt()` 生成选中的票据。

### 自定义销售订单与错误处理

- 只调整纸宽、输出格式或打印设置时，演示单保留示例条码和退换二维码。未使用 `--order-json` 时，一旦自定义单号、商品、门店等订单信息，只有显式提供的 `--barcode` 和 `--qr` 才会打印。
- 不传商品时保留演示商品。用 `--item` 替换演示商品后，折扣默认为零。例如 `--item "T恤,白色/M,1,9.99"` 的实付金额为 9.99 元。需要折扣时传入 `--discount`。
- 订单和票据 JSON 字符串中的同一对象不能包含重复字段。普通文本可以换行，编码时会拒绝 DLE、ESC、FS、GS 这四种打印机指令前缀。切纸、开钱箱等操作请通过构建器添加。
- `--order-json` 提供基础订单，其商品明细优先于 `--item`。显式传入的门店、单号、收银员、折扣、支付方式、条码和二维码参数可以放在 JSON 前后，都会覆盖对应字段。将 `--barcode` 或 `--qr` 设为空字符串可省略对应内容。
- 数量必须为正整数。商品单价和整单优惠按分存储，输入范围为 0 至 21474836.47 元，优惠不能超过商品小计。使用小数点时请填写一至两位小数，例如 10.5 或 10.50。行金额和订单合计使用任意精度整数计算。
- 参数解析或编码失败时，CLI 以状态码 `2` 退出。脚本应检查退出码再使用输出。当前 MoonBit 的 Wasm GC 运行时会把 `eprintln` 写到标准输出，重定向文件时建议使用 `--target wasm`、`--target js` 或 `--target native`。
- 库调用可用 `run_cli_args_result(args)` 区分成功输出与错误消息，也可用 `receipt.encode_escpos_checked()` 捕获 `EscposEncodeError`。兼容接口 `encode_escpos()` 遇到无法编码的内容时返回空字节串，避免打印残缺小票。
- CODE128 传入普通文本时自动选择码集 B 并转义左花括号。显式指定码集时请传入 [Epson GS k](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lk.html) 格式的数据。码集 C 的每个字节表示 00 至 99 的一对数字，例如 `"{C\u000C\u0022\u0038"` 表示 123456。无效码集或中间含星号的 CODE39 会被编码器拒绝，SVG 预览会标出错误。
- EAN-13 接受 12 或 13 位数字。条码数据最多 255 字节，包含 CODE128 的码集前缀。二维码存储指令接受 1 至 7089 个 UTF-8 字节，实际可打印容量还取决于数据、纠错等级和设备。详见 Epson 的 [GS k](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lk.html) 和 [GS ( k Function 180](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/gs_lparen_lk_fn180.html)。SVG 预览中的一维条码（EAN-13 / CODE128 / CODE39）按标准模块编码可直接扫码，二维码使用 Model 2 字节模式，支持版本 1–40 和 L/M/Q/H 纠错。默认 M 级可容纳最多 2331 个 ASCII 字节，非 ASCII 内容会额外写入 UTF-8 ECI 标识。超过预览容量时显示 `[QR TOO LONG]`。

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

开发协作请从 [协作约定](../AGENTS.md) 和 [当前交接](HANDOFF.md) 开始。历史问题、验收证据与独立审查意见见 [复核记录](REVIEW.md)。

<a id="milestones"></a>

## 5. 开发路线图（2026 十二月赛里程碑）

### Phase 1：初审核心 MVP（已完成）
- [x] **M1：项目立项与工程骨架初始化**（模块定义、架构设计、基础类型骨架）
- [x] **M2：小票文档 AST 与链式 Builder API**（样式状态、58mm/80mm 规格、中英文双宽对齐排版）
- [x] **M3：ESC/POS 核心指令二进制编码器**（`ESC @` 初始化、对齐、倍宽倍高、加粗、走纸、切纸、条码与 QRCode 指令）
- [x] **M4：指令流反解析器与协议单元测试集**（验证每条生成指令的字节序列精确符合 ESC/POS 规范）
- [x] **M5：双模虚拟小票渲染器**（终端字符仿真预览 + SVG 纸质仿真小票输出）
- [x] **M6–M7：JSON 票据模板互转、命令行动态商品明细出票管线与回归测试（162 项测试通过）**

### Phase 2：集中开发与发布准备（已完成）
- [x] **M8：商用外设指令与光栅单色位图打印**（收银钱箱弹开脉冲 `ESC p`、蜂鸣提示 `ESC B` 与 `GS v 0` 像素品牌 Logo 位图编解码及预览 —— [Issue #12](https://github.com/wcx-dev-4837/moon-escpos/issues/12)）
- [x] **M9：服装门店全场景三联票据套件**（退换货红字冲销单 + 收银员交接班日结 Z-Report 对账单与 CLI 模板支持 —— [Issue #13](https://github.com/wcx-dev-4837/moon-escpos/issues/13)）
- [x] **M10：GitHub Actions 自动化 CI 与发布准备**（格式、公共接口、零警告和全量测试检查，指令矩阵与发布包验证 —— [Issue #14](https://github.com/wcx-dev-4837/moon-escpos/issues/14)）
- [x] **M11：在线交互式热敏小票设计器（Web Playground）**（基于 MoonBit JS 后端的纯静态浏览器实时排版、SVG 仿真小票与 `.bin`/`.svg` 下载页 —— [Issue #15](https://github.com/wcx-dev-4837/moon-escpos/issues/15)）

### Phase 3：门店打印与订单管理（已完成）
- [x] **M12 浏览器直连热敏打印机与订单历史**（WebUSB、Web Serial、一键打印、订单保存与补打）
- [x] **M13 商品库与选品开单**（商品增删改查、一键载入示例商品、规格与条码管理、手动登记库存、三种票据选品）
- [x] **M14 本地数据备份与恢复**（商品库与历史订单批量导出、恢复预览、合并去重、按备份范围替换）

### Phase 4：扫码开单与门店对账（已完成）
- [x] **M15 可扫码的 SVG 二维码**（纯 MoonBit Model 2 编码、UTF-8、四级纠错、容量提示）
- [x] **M16 扫码快速加购**（键盘式扫码枪、条码和编号精确查找、连续录入、冲突提示）
- [x] **M17 历史订单生成日结单**（按保存日期、门店与收银员分组，勾选交易、拦截重复单号、生成草稿）
- [x] **M18 日结对账与 CSV 导出**（分支付方式汇总、退换差额、逐笔明细、整数分计算）

### Phase 5：库存、会员与销售统计（已完成）
- [x] **M19 成交自动更新库存**（销售扣减、退换货回补与扣减、库存预览、重复单号与超量退货检查）
- [x] **M20 会员管理**（建档、查询、编辑、删除、关联成交和消费明细）
- [x] **M21 销售统计报表**（日期与门店筛选、支付汇总、商品排行、成交流水与 CSV 导出）

---

### Phase 6　可复用门店计算与验收

- [x] **M22 商品与库存**　按 SKU 合并销售、退货、换入的数量，生成可核对的库存变化。
- [x] **M23 会员与报表**　校验会员资料，按营业日、付款方式和商品汇总精确金额。
- [x] **M24 流水恢复**　导入和入账共用同店退货、会员归属及库存变化校验。
- [x] **M25 独立引用**　[公开接口](../retail/pkg.generated.mbti)、[可运行示例](../examples/checkout/)与消费模块测试。
- [x] **M26 注册表发布**　[0.3.1](https://mooncakes.io/docs/wcx-dev-4837/moon-escpos) 已发布，在独立项目中安装并通过四个后端的[小票测试与结账示例](../README.md#install)。
- [x] **M27 复现与验收**　[八个场景和验证步骤](VERIFICATION.md)。
- [x] **M28–M31 纯 MoonBit 核心深度扩展**　灰度图像 Floyd-Steinberg / Atkinson 抖动与 PGM 解析、整单优惠最大余数法精确分摊与防套利部分退货核算、EAN-8 / UPC-A / ITF 条码与 `ESC t` / `FS &` 指令闭环、多关键词商品检索/扫码与防公式注入 CSV 导出下沉至 `retail` 包。

## 6. 开源合规与参考标准

- **开源协议**：本项目基于 [MIT License](../LICENSE) 开源发布，版本变更见 [CHANGELOG.md](../CHANGELOG.md)。
- **参考规范与许可隔离**：指令编码参考 [Epson ESC/POS Command Reference](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/)，接口设计参考 Rust 库 [escpos-rs](https://github.com/fabienbellanger/escpos-rs)（MIT）。`python-escpos`、`python-qrcode` 与 `python-barcode` 仅用于外部开发期差分验证，未移植或复制第三方代码与 fixture，详见 [THIRD_PARTY.md](../THIRD_PARTY.md) 与 [参考字节对照](VERIFICATION.md#参考与差异)。
- **协议覆盖、查重与 AI 披露**：完整标准终点、当前已验证子集与资源预算上限见 [docs/protocol-coverage.md](protocol-coverage.md)；公开检索与邻近项目语义边界见 [docs/competition/duplicate-check.md](competition/duplicate-check.md)；AI 辅助开发与验证披露见 [AI_USE.md](../AI_USE.md)。
