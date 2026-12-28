# moon-escpos

**纯 MoonBit 实现的热敏小票打印机（ESC/POS 协议）声明式排版、二进制指令编码与虚拟小票预览库**  
*Declarative ESC/POS Thermal Receipt Layout, Bytecode Encoder & Virtual Preview Renderer in Pure MoonBit*

[![CI](https://github.com/wcx-dev-4837/moon-escpos/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/wcx-dev-4837/moon-escpos/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)
[![Language: MoonBit](https://img.shields.io/badge/Language-MoonBit-ff69b4.svg)](https://www.moonbitlang.com/)

---

[安装与最小示例](#install) · [九项验收对照](docs/VERIFICATION.md#checklist) · [八个场景与验收步骤](docs/VERIFICATION.md) · [协议覆盖矩阵](docs/protocol-coverage.md) · [协议库接口](pkg.generated.mbti) · [门店计算接口](retail/pkg.generated.mbti)

核心库和 `retail` 包用 MoonBit 实现，支持 Native、Wasm、Wasm GC 和 JavaScript。网页复用这两个包，用 JavaScript 处理界面、浏览器存储和设备连接。可在没有打印机的环境中生成字节流并检查预览。

**版本说明**　[0.4.2](https://github.com/wcx-dev-4837/moon-escpos/releases/tag/v0.4.2) 新增中断现场核对与备份差异对照，修复过期下载和跨标签页误删，完善退款错误提示，详见[变更记录](CHANGELOG.md)。在本地检出目录执行 `node web/build.mjs`，通过静态服务器打开 `_build/site` 即可验证网页改动。

**当前源码（未发布）**　可从原销售单选择退回商品，取消排队的商品或会员保存后旧草稿不会写入。入账前会核对已有流水。下文标注「当前源码」的步骤需从包含这些改动的检出目录构建网页。

<a id="install"></a>

## 安装与最小示例

安装 Git 和 [MoonBit 工具链](https://www.moonbitlang.com/download/)。十二月验收要求 `moonc` 至少为 `1.0.0-rc3`，本仓库 CI 固定为 `1.0.0-rc3+59b6157b9`。以下演示不需要注册表账号或打印机。

```sh
moonc -v
git clone https://github.com/wcx-dev-4837/moon-escpos.git
cd moon-escpos
moon run cmd/main -- --paper 80mm --format text
moon run examples/checkout
moon test
```

结账示例无需外部设备或 Node.js，示例门店以每件 12 元销售两件短袖、优惠 2 元，输出为 `TS-M 5 -> 3 | net 2200 cents | 2 units`。若本机已安装 Node.js 与原生编译工具链，可执行 `moon test --target all` 一次覆盖四个后端。

### 在其他 MoonBit 项目中引用

在使用方模块根目录执行以下命令，从 [Mooncakes](https://mooncakes.io/docs/wcx-dev-4837/moon-escpos) 安装 0.4.2 版。

```sh
moon update
moon add wcx-dev-4837/moon-escpos@0.4.2
```

以下示例只在测试文件中调用库。在测试所在包的 `moon.pkg` 中加入以下导入。若在应用代码中使用这两个包，去掉末尾的 `for "test"`，可参照 [checkout 的配置](examples/checkout/moon.pkg)。

```moonbit
import {
  "wcx-dev-4837/moon-escpos" @escpos,
  "wcx-dev-4837/moon-escpos/retail",
} for "test"
```

在同一个包中保存以下文件为 `receipt_test.mbt`，运行 `moon test`。调用方可以分别使用排版库和门店计算包。完整库存示例见 [examples/checkout](examples/checkout/main.mbt)。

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

## [在线小票设计器 ↗](https://wcx-dev-4837.github.io/moon-escpos/)

选择销售单、退换货单或日结单，修改门店、商品与交易记录，切换 58 mm / 80 mm 纸宽以及门店店标（`GS v 0`）、出单蜂鸣（`ESC B`）外设指令，支持业务订单 JSON 一键导入与导出。实时查看 SVG、终端文本、Hex 和反汇编日志，下载 `.svg` 预览图或 `.bin` ESC/POS 原始字节。订单在浏览器内处理，各模板独立保留当前草稿。刷新页面会恢复示例，已保存的订单可从历史记录中打开。

### 商品库与开单

1. 点击 **商品库 → 新增商品**，填写商品编号（SKU）、品名、颜色、尺码和售价（空库时也可点击 **载入示例商品** 一键导入演示服装目录）。每种规格使用独立编号。库存和商品条码可留空。商品编号不区分大小写，已填写的条码不能重复，开头的零会保留。
2. 在销售单中点击 **新建销售单**，保留门店、收银员和支付方式，生成新单号，并清空示例商品、优惠、票尾条码和二维码链接。
3. 点击 **从库选品**，可按名称、编号、条码、颜色或尺码搜索。多个关键词用空格分隔，例如 `牛仔 深蓝 XL`。点击 **加入** 后，商品会出现在所选明细中。重复选择编号、品名、规格和单价都相同的商品会增加数量，单价不同则分行显示。
4. 退换货单可分别向 **退回商品** 和 **换入商品** 添加商品。日结单需先展开相应交易。退货时填好原订单编号、退回商品和数量，点击 **按原单实付计算**。系统会按原单商品编号重填退回明细，换入商品保持不变。核对后再确认成交。

通过 **添加商品** 手工录入的每一行都有独立编号，保存和恢复后沿用该编号。手工商品不扣库，要跟踪库存请用 **从库选品** 或扫码加入。以 `~manual-` 加 16 位英文字母或数字组成的编号已预留给手工商品。旧版手工商品可能与库内的 `ITEM-1` 等编号重名，升级后请核对受影响的库存，历史流水不会自动改写。

商品库只存放在当前浏览器。库存可在商品库登记或调整，确认成交后自动更新。保存、打印和补打订单不改变库存。修改或删除商品不会影响已加入的明细或历史订单。商品条码用于查找商品，与小票底部的 EAN-13 条码相互独立。订单 JSON 只包含当前订单，清除站点数据会删除本地商品库。

### 退换货二维码与扫码加购

- 在销售单的 **结算与条码 → 退换货二维码链接** 中填写实际的退换货网址。可用手机扫右侧预览或下载的 SVG，核对是否回到该订单。页面只生成二维码，不会托管退换货服务。链接太长时请放大预览或使用短链接。
- 将支持键盘输入的扫码枪设置为扫码后发送回车，点击商品明细上方的扫码输入框，再扫描商品条码。也可手动输入完整条码或商品编号，点击 **加入**。成功后输入框会清空并保留焦点，便于连续扫码。
- 条码精确匹配，商品编号忽略大小写。若条码和编号指向不同商品，请改用 **从库选品**。退换货单和日结明细各有独立扫码框，先核对加入位置。

### 确认成交与库存

1. 在商品库登记每种规格的 SKU 和库存，开单时用 **从库选品** 或扫码加入。请用 **新建销售单** 开始实际销售，避免把示例数据记入流水。
2. 核实实际收付款后，在 **票据设置 → 确认成交** 中核对门店、单号、金额、会员和各 SKU 的预计库存。点击 **确认入账** 后，系统更新库存、记录成交流水并保存一份可补打的历史订单。此操作不会收款、开钱箱或打印。
3. 同一门店、同一票据类型的单号只能入账一次。销售时扣减，退回时加回，换入时扣减。相同 SKU 忽略大小写并合计变化，库存不足会阻止整单入账。未建档或未登记库存的商品会列入提示，金额仍计入报表。
4. 退换货时填写新的退换单号和原销售单号。找到本机同店原单时，系统沿用原会员并按 SKU 检查累计退回数量和金额。换入商品不抵消超额退款。没有原单时，须人工核实数量和金额。

**从原单选品（当前源码）**　在「退回商品」中点击 **从原单选品**，按行号、品名、规格、原单价和编号辨认商品，查看原售、已退和可退数量。填写本次退回件数，核对折后退回金额，再点 **替换退回商品**。这一步只修改退回草稿，保留换入商品。只办退货时请删除示例换入行。确认成交时再核对最终差额。若其他页面已更新流水，请关闭窗口后重新选品。

每次手工添加商品都会生成独立编号。退回手工商品时请从原单选择，重新输入同名商品无法关联原行。相同编号合并计数，分批计算时先退折后单价较低的件数。对已保留原编号的退回行，仍可直接点击 **按原单实付计算**。

**折扣与分批退款**　优惠金额按整单分摊，优惠名称只作展示。相同 SKU 按折后单价从低到高依次退回。有分币尾差时会自动拆行。例如 3 件单价 10 元的商品共优惠 1 元，分三次各退一件时依次退 9.66、9.67、9.67 元。手动调低退款金额后，下一次计算仍按已退数量分配剩余件，未退差额不会自动补发。

**粘贴单号与对账**　匹配门店名、单号和商品编号时忽略首尾空白，包括全角空格。单号和门店名仍区分大小写，编号中间的空格保留。销售报表与日结也会把仅首尾空白不同的支付方式合并统计。原始流水保留输入写法。旧数据若因此重新关联，系统会检查退货数量、会员和折后上限，请先保留原备份。

所有门店名称共用此浏览器的商品库与库存。保存、补打、修改或删除历史订单都不会冲销成交。需要退货时请单独开退换货单。多标签页操作时，如果预览后数据已变化，请重新核对。库存变动和流水写入失败时会尝试回滚，操作过程中请勿清理站点数据。

**异常流水（当前源码）**　既有单据无法生成小票或已记录的库存变化与明细矛盾时，系统会阻止新单入账。请按提示核对流水序号和单号，保留原始记录。确认有可信的完整备份后，再按下方恢复说明操作。旧版超额退款可继续只读核对，不会阻止无关销售。

### 会员管理

在 **会员管理 → 新增会员** 中填写会员号、姓名和可选手机号。会员号不区分大小写，保留前导零，已登记的手机号不能重复。支持按会员号、姓名或手机号搜索，点击 **编辑会员** 可修改资料。

成交时默认选择散客，也可关联会员。**消费明细** 显示该会员的已成交记录和扣除退款后的净额。删除会员会移除资料，历史成交仍计入门店报表，之后用同一会员号新建会员不会继承旧消费。会员姓名和手机号不会写入小票或销售明细 CSV。

### 销售报表

打开 **销售报表**，按本机成交日期（含起止日）、门店、收银员筛选，查看销售笔数、退换笔数、销售原价、优惠、退回、换入和销售净额。

- **每日趋势** 和 **支付方式** 显示各组净额。**商品排行** 按净件数排序，商品金额按单价计算，未分摊整单优惠。
- **成交流水** 可展开查看交易时间、单号、支付方式和库存变化。**导出明细 CSV** 下载当前筛选结果，金额以元为单位。
- 报表只统计确认入账的交易。成交流水独立于最近 100 份历史订单，受浏览器存储空间限制。旧版历史记录不会自动转为成交。若需按历史订单手动对账，请用下方日结功能。

### 历史订单日结与 CSV 对账

1. 打开 **历史订单 → 日结对账**，选择保存日期和门店、收银员组合。列表只包含该组的销售单和退换货单，已保存的日结单不会重复计入。
2. 核对勾选记录、各支付方式金额和所选净额。净额等于销售额减优惠、减退回金额、再加换入金额。同类型单号重复时，每个单号只勾选一个版本。
3. **生成日结单** 会将所选明细填入可编辑的日结草稿，按首末交易时间推算班次起止。已有修改时会询问是否覆盖。核对后再保存或打印。
4. **导出 CSV** 可直接下载所选明细，每笔一行，含单号、原单号、支付方式和各项金额。文件使用 UTF-8 BOM 和两位小数的元金额。使用表格软件导入时，建议把单号和原单号列设为文本以保留前导零。请妥善保管文件。

**统计范围**　历史记录仅保留最近 100 份，按当前设备时区换算保存时间。保存草稿、补打和重新保存都可能影响统计，跨日期或收银员的记录需要另行核对。请与实际收款和退款流水核实，尤其要剔除示例、未成交和重复的记录。

### 备份与恢复

换电脑、换浏览器或清理站点数据前，先保存正在编辑的订单，再打开 **票据设置 → 本地数据 → 备份与恢复**。

1. 选择 **全部本地数据**、**仅商品库** 或 **仅历史订单**，点击 **下载备份**。完整备份含商品、历史订单、会员资料与成交流水。备份是明文 JSON 文件，请妥善保管。数据只在浏览器内处理，不会自动上传或同步。
2. 在目标浏览器里打开同一入口，点击 **选择备份文件**。核对备份时间、各项本机数量、备份数量和恢复后的数量。单张订单文件请使用 **订单数据 → 导入 JSON**。
3. 默认 **合并** 会保留本机记录。商品编号（忽略大小写）或非空条码冲突时跳过。历史订单按记录 ID 或相同的票据内容与打印设置去重。达到 100 条时跳过多余记录，保留本机旧订单。
4. 如果要还原成备份时的状态，先下载本机备份，再选择 **替换**。点击 **确认恢复** 后还需再次确认。替换只覆盖文件包含的项目，空列表会清空对应项目。若本机数据损坏，仍可单独备份其他正常项目，再用有效备份替换损坏的项目。

完整备份使用版本 2，仍可导入旧版商品库和历史订单文件。成交流水与库存应一起迁移，恢复时不会再次扣库存。目标浏览器已有不同流水，或初次导入成交流水时已有会员或商品，请先备份本机数据，再核对后选择 **替换**。只替换商品库会覆盖库存，保留原有成交流水。

在支持 Web Locks 的浏览器中，下载备份会等其他标签页完成入账或恢复。完整备份会等库存、历史订单和流水全部写入，再复核读取前后的数据。如果写入中断或数据持续变化，系统会停止下载，请先核对本次入账情况。浏览器不支持 Web Locks 时，请先暂停其他标签页的入账和恢复操作。

**写入中断后的处理**　如果持续提示写入未完成，请暂停所有标签页的操作，先核对实际收付款、库存和流水。此时可查阅记录，入账、编辑商品和会员、保存或删除历史订单都会暂停。合并或局部恢复无法解除限制。有可信的完整备份时，选择「替换」，核对四类数据及备份时间后再确认。替换会覆盖本机数据，包括备份之后的新交易。取消或写入失败会保留警告。没有可靠备份时请保留现场，不要清空浏览器数据。

#### 留存中断现场（0.4.2）

1. 如果提示数据已写入但标记未清除，先核实本次交易，避免重复操作。在 **备份与恢复** 中点 **核对中断现场**。只有检测到未完成写入时才显示此入口。
2. 查看商品、历史、会员和流水。**本机未保存** 表示没有找到这类记录的存储项。**未通过校验** 表示保留了原文但无法可靠统计。只有已保存且通过校验的空列表才显示 0 条。
3. 有可信的完整 v2 备份时，点 **选择备份文件**，再点 **对照所选备份**。按商品编号或记录 ID 比较，每类最多展示前 10 条差异。库存会分别标出备份值和本机值。差异可能来自备份后正常发生的交易，仍需人工核对。
4. **下载现场副本** 会保存未完成标记、四类本机记录的原始文本和本次对照结果。副本包含明文会员资料及交易数据，请限制访问。它不能用来恢复，也不会解锁入账。若决定恢复，须重新选择 **替换** 并确认。

导出或恢复完整备份时，系统按门店和原单号核对累计退货数量、折后可退金额和会员编号。旧流水若已有超额退款，完整备份校验会失败。请保留原始数据，使用下方退款核对功能。系统不会自动改写历史流水。没有本地原单的退货仍可导入，已删除会员的历史流水保留原会员编号。

恢复不会修改当前草稿或自动打印。若预览后其他标签页修改了相关数据，请重新选择文件并核对预览。

#### 核对旧版退款（0.4.0 新增）

1. 打开 **备份与恢复**，选择 **核对本机流水**。若手上只有旧版完整备份，请先 **选择备份文件**，再点 **核对所选文件**。即使超额退款阻止恢复，仍能单独核对交易。核对不触发恢复。
2. 按门店、原单号和 SKU 查看所有相关退货单、已退、可退和超额金额。例如实付 8 元、已退 10 元时，超额为 2 元。查不到同店原单的退货会单列，请人工核实。商品、会员和历史订单不在核对范围内。
3. 选择 **下载核对副本** 保存当次核对的明文 JSON。副本只包含流水、核对结果和来源信息，含会员编号等交易信息，请妥善保管。本机流水保留原始字符串，从文件核对时只重新序列化交易数组，请另外保存原文件。核对副本不能直接恢复。若在其他标签页完成了新交易，请重新核对再下载。

若有重复单号、退货数量超限、会员关联错误或损坏的字段，核对会报错。0.4.2 会给出冲突的流水位置，或标出相应的原单、商品及累计退货件数。请保留原始数据，不要清空浏览器。

### 连接打印机与补打

1. 用桌面版 Chrome 或 Edge 打开上方 HTTPS 页面，点击 **连接打印机**。选择支持 ESC/POS 的设备并在浏览器中授权。连接本身不会打印。
2. USB 方式使用 [WebUSB](https://developer.chrome.com/docs/capabilities/usb)，需要打印机类接口和可用的批量输出端点。串口或 USB 转串口方式使用 [Web Serial](https://developer.chrome.com/docs/capabilities/serial)，请按设备说明设置波特率，默认 9600，8 位数据位、无校验、1 位停止位。
3. 核对纸宽和订单，点击 **打印小票**。中文使用 UTF-8，请先确认机型和打印机当前字符集。若浏览器不支持直连或系统驱动已占用接口，可下载 BIN，交给支持原始字节的打印工具发送。
4. 发送完成后自动保存订单，也可随时点击 **保存订单**。打开 **历史订单**，按门店、单号、收银员或票据类型搜索，点击 **打开** 恢复模板、纸宽和订单。核对后可再次打印，点击绿色打印机图标可断开连接。

**打印与钱箱**　直打使用 `printHex`，保留切纸指令并排除开钱箱指令。下载的 BIN、Hex 和反汇编仍与命令行一致，现金销售单和有差额的现金退换货单中含有开钱箱指令。发送成功仅表示数据写入完成。若连接中断或超时，页面不会自动重试，请先检查实际出纸。

**本地记录**　浏览器在本站的 localStorage 中保留最近 100 份订单。内容、模板、纸宽完全相同的记录再次保存时会移到最前。记录不跨设备同步，清除站点数据会丢失记录。共用电脑上请留意订单隐私，重要订单请另行备份。

<details>
<summary>本地构建、浏览器接口与 Pages 部署</summary>

在仓库根目录使用稳定版 MoonBit 和 Node.js 24 运行以下命令。构建不需要安装 npm 依赖，最后一行用 Python 启动本地静态服务器，也可以使用其他静态服务器。

```sh
node web/build.mjs
node --test web/*.test.mjs
python -m http.server 8000 --bind 127.0.0.1 --directory _build/site
```

CI 还会用独立的 Chrome 会话验证手工开单和跨标签页备份。若本机已安装 Google Chrome，可在网页构建完成后运行以下命令。Playwright 只用于测试，无需启动本地服务器。

```sh
npm ci --prefix web/browser --ignore-scripts --no-audit --no-fund
node --test web/browser/*.test.cjs
```

打开 [本地设计器](http://127.0.0.1:8000/)。浏览器入口与命令行共用订单解析、模板排版和编码，示例取自 `examples/`。在构建目录的 ES 模块中可直接调用以下接口。

```js
import { render } from './bridge.mjs'
import examples from './examples.mjs'

const result = JSON.parse(render('sale', '58mm', JSON.stringify(examples.sale)))
if (result.error) throw new Error(result.error)
console.log(result.svg, result.text, result.hex, result.disasm)
```

模板参数支持 `sale`、`return`、`zreport`，纸宽支持 `58mm`、`80mm`。JSON 中的金额单位为分。

[CI 工作流](https://github.com/wcx-dev-4837/moon-escpos/actions/workflows/ci.yml) 在推送及 PR 时比对三种模板、两种纸宽、四种输出。只有 `main` 通过检查后才会部署 `_build/site`。手动部署可在 Actions → CI → Run workflow 选择 `main`。派生仓库需先将 Settings → Pages → Source 设为 GitHub Actions。

</details>

---

## 1. 项目背景与定位

在服装零售、餐饮和商超等门店，热敏打印机常用 **ESC/POS 二进制控制协议**。开发和测试小票时，通常需要解决三个问题。

1. **底层字节拼接易错**：手工拼接 `0x1B` (`ESC`)、`0x1D` (`GS`) 等十六进制状态机指令可读性差、维护成本高；
2. **中英文混排对齐困难**：零售商品明细（如服装品名、颜色/尺码 SKU、数量、单价）包含大量中文双宽字符与 ASCII 单宽字符，在 58mm（32 列）与 80mm（48 列）热敏纸上极易错位；
3. **无硬件时难以调试与自动化测试**：开发阶段或 CI 环境中往往没有物理热敏打印机，难以直观验证排版效果与指令正确性。

**`moon-escpos`** 是一个 **100% 纯 MoonBit 实现、零外部硬件依赖** 的通用开源工具库。它通过统一的小票文档中间表示（Receipt IR），让同一份声明式排版代码能够同时输出：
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
  - 内置轻量级指令流反解析器（Command Disassembler），将二进制指令还原为结构化指令事件列表，支持在无物理打印机环境下进行 100% 确定性的协议合规单元测试。
- **双模虚拟小票渲染器（Virtual Receipt Renderer）**
  - **终端文本预览器**：在终端输出带边框、切纸线与条码占位符的等宽模拟小票；
  - **SVG 仿真纸质预览器**：生成独立可浏览的 `.svg` 仿真热敏纸小票图像。
- **典型场景开箱示例：服装门店收银出票（Apparel Store POS Demo）**
  - 提供完整的服装零售收银小票构建示例（品牌抬头、收银单号、多尺码/颜色服装 SKU 明细表、会员折扣与满减优惠汇总、实付金额、退换货二维码与条码凭证）。

### 三联票据预览

这三张 58mm 小票由 CLI 直接生成。点击表头可查看输入数据，点击小票可查看原尺寸 SVG。

| [销售小票](examples/sale.json) | [退换货红字冲销单](examples/return.json) | [交接班日结单](examples/zreport.json) |
| :---: | :---: | :---: |
| [![销售小票，实付 208.00 元](docs/previews/sale.svg)](docs/previews/sale.svg) | [![退换货单，原路退回 3.05 元](docs/previews/return.svg)](docs/previews/return.svg) | [![日结单，净实收 1328.85 元](docs/previews/zreport.svg)](docs/previews/zreport.svg) |
| 整单立减 20 元，实付 208.00 元 | 折后 62.95 元换 59.90 元，退 3.05 元 | 四笔销售、一笔退换，净收 1328.85 元 |

网页销售和退换货示例使用同一原销售单号。短袖原价 69 元，分摊优惠 6.05 元后按 62.95 元退回。日结示例使用另一组完整班次流水。可在 Bash 中运行以下命令重建预览。

```bash
for template in sale return zreport; do
  moon run cmd/main -- --template "$template" --paper 58mm \
    --order-json "$(cat examples/$template.json)" --format svg > "docs/previews/$template.svg"
done
```

### ESC/POS 指令支持矩阵

下表对应 [编码器](encoder.mbt) 和 [反解析器](inspector.mbt)。固定字节以十六进制表示，参数范围用十进制表示。低字节在前。每种操作都可通过小票 JSON 保存和恢复。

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

反解析只能还原字节流中的事件。例如表格和分隔线已经变成文本行，未知或截断指令会产生 `EvUnknown`。终端预览用等宽文字模拟排版，SVG 呈现更多字形效果，一维条码和二维码均可扫码验证。实机需支持对应指令和 UTF-8 文本。详见 [技术设计](docs/DESIGN.md) 和 [公共接口](pkg.generated.mbti)。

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

[CI 工作流](https://github.com/wcx-dev-4837/moon-escpos/blob/main/.github/workflows/ci.yml) 在 Linux、macOS 和 Windows 上核验固定的工具链，检查和构建四个后端，分别运行普通与 Release 测试。三组示例也在各后端运行。独立差分、验包和网页测试在 Linux 上执行。

从完整的 Git 克隆根目录执行以下 Bash 命令。准备 Node.js 24、原生编译工具链和 Python 3.11 或更新版本（自审使用 `tomllib`）。在 Linux 或 macOS 上用 `python3 -m venv .venv && source .venv/bin/activate` 创建并激活隔离环境。Windows Git Bash 用户可用 `py -3 -m venv .venv && source .venv/Scripts/activate`。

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
```

若主动调整公共 API，请审阅并一并提交生成的签名。CI 还会解压发布包、比对三张预览并在独立模块中验证三个纯公开接口下游工作流（`examples/checkout`、`examples/gateway`、`examples/refund_audit`）。[发布检查](docs/DESIGN.md#release)说明如何核对注册表版本与独立安装结果。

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

在 PowerShell 7.3 及以上版本中，可从项目根目录读取 [退换货示例](examples/return.json) 和 [日结示例](examples/zreport.json)。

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

开发协作请从 [协作约定](AGENTS.md) 和 [当前交接](docs/HANDOFF.md) 开始。历史问题、验收证据与独立审查意见见 [复核记录](docs/REVIEW.md)。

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
- [x] **M25 独立引用**　[公开接口](retail/pkg.generated.mbti)、[可运行示例](examples/checkout/)与消费模块测试。
- [x] **M26 注册表发布**　[0.3.1](https://mooncakes.io/docs/wcx-dev-4837/moon-escpos) 已发布，在独立项目中安装并通过四个后端的[小票测试与结账示例](#install)。
- [x] **M27 复现与验收**　[八个场景和验证步骤](docs/VERIFICATION.md)。
- [x] **M28–M31 纯 MoonBit 核心深度扩展**　灰度图像 Floyd-Steinberg / Atkinson 抖动与 PGM 解析、整单优惠最大余数法精确分摊与防套利部分退货核算、EAN-8 / UPC-A / ITF 条码与 `ESC t` / `FS &` 指令闭环、多关键词商品检索/扫码与防公式注入 CSV 导出下沉至 `retail` 包。

## 6. 开源合规与参考标准

- **开源协议**：本项目基于 [MIT License](./LICENSE) 开源发布，版本变更见 [CHANGELOG.md](./CHANGELOG.md)。
- **参考规范与许可隔离**：指令编码参考 [Epson ESC/POS Command Reference](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/)，接口设计参考 Rust 库 [escpos-rs](https://github.com/fabienbellanger/escpos-rs)（MIT）。`python-escpos`、`python-qrcode` 与 `python-barcode` 仅用于外部开发期差分验证，未移植或复制第三方代码与 fixture，详见 [THIRD_PARTY.md](./THIRD_PARTY.md) 与 [参考字节对照](docs/VERIFICATION.md#参考与差异)。
- **协议覆盖、查重与 AI 披露**：完整标准终点、当前已验证子集与资源预算上限见 [docs/protocol-coverage.md](docs/protocol-coverage.md)；公开检索与邻近项目语义边界见 [docs/competition/duplicate-check.md](docs/competition/duplicate-check.md)；AI 辅助开发与验证披露见 [AI_USE.md](./AI_USE.md)。
