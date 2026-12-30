# moon-escpos 复现与验收指南

本指南面向需要验证库行为与评审交付范围的开发者。项目交付物包括 ESC/POS 协议库、门店计算包、CLI 和[浏览器演示](https://wcx-dev-4837.github.io/moon-escpos/)。可以先验证字节流和业务计算，再连接实体设备。

<a id="demo"></a>

## 三分钟走完一班

从含 [演示页](../web/demo.html) 的源码根目录执行 `node web/build.mjs`，在 Chrome 打开 `_build/demo.html`。也可以从本地设计器顶栏点「三分钟演示」，小屏上显示「演示」。打开单文件无需联网。演示只用合成数据，所有操作都在内存中进行。

1. **销售开单**　从[销售样例](../examples/sale.json)读入白色 T 恤与蓝色卫衣。保留「立减 20 元」，核对 69.00 + 159.00 − 20.00 = **208.00 元**。点小票放大查看明细，按 Esc 或点「关闭大图」返回。切换 58 mm 和 80 mm，查看同一笔销售的小票、指令与字节。初始化字节为 `1B 40`，实收金额不随纸宽改变。
2. **查看退换**　白色 T 恤按[原单分摊](../retail/allocation.mbt)承担 6.05 元优惠，可退 62.95 元。换入黑色 T 恤 59.90 元，退给顾客 **3.05 元**。白色库存恢复为 8 件，卫衣剩 3 件，黑色剩 5 件。
3. **核对日结**　检查当日 10 时的销售与 14 时的退换。微信净收为 208.00 − 3.05 = **204.95 元**。点「验证备份恢复」，程序将商品、历史订单、会员与流水导出到空白店铺，恢复后逐项对照并重新算净额。应显示「恢复成功」和两笔流水。
4. **改变输入**　点「重新开始」，选「整单九折」，实收 205.20 元。换货时应退 2.20 元，改成「只退不换」则退 62.10 元，净收 **143.10 元**。重新开始或刷新都会恢复默认示例。

以上日结由这两笔交易即时生成。[静态日结预览](previews/zreport.svg)使用[另一班的五笔交易](../examples/zreport.json)，合计 1328.85 元。四种优惠与退换组合见[演示测试](../web/demo.test.mjs)，离线与门店隔离检查见[浏览器测试](../web/browser/demo.test.cjs)。

<a id="checklist"></a>

## 十二月验收对照

复验时先执行 `git rev-parse HEAD`，在 [Actions](https://github.com/wcx-dev-4837/moon-escpos/actions/workflows/ci.yml) 选择同一提交的运行记录。仓库快照和已发布模块可分别验证。

| 要求 | 核对方式 |
|---|---|
| 1. MoonBit 与编译器 | [协议库](../pkg.generated.mbti)与 [retail](../retail/pkg.generated.mbti) 均用 MoonBit 实现。`moonc -v` 至少为 `1.0.0-rc3`，CI 在每个运行平台核对工具链并记录实际版本。 |
| 2. 公开仓库和历史 | 无需登录即可访问[源码](https://github.com/wcx-dev-4837/moon-escpos)和[主线提交](https://github.com/wcx-dev-4837/moon-escpos/commits/main/)。 |
| 3. 结构与核心功能 | 对照[设计说明](DESIGN.md)运行下方场景，核对票据字节、预览、库存、退换与交班结果。 |
| 4. 可复现 README | [安装与最小示例](../README.md#install)提供源码运行和外部模块引用两条路径，含预期输出。 |
| 5. 持续集成 | [工作流](https://github.com/wcx-dev-4837/moon-escpos/blob/main/.github/workflows/ci.yml)自动验证 Linux 和 Windows，可[手动加跑 macOS](REFERENCE.md#ci-checks)。每个平台执行 `moon check`、`moon build`、`moon test` 和 `moon test --release`，均覆盖四后端。 |
| 6. 可运行示例 | `moon run examples/checkout` 应输出 `TS-M 5 -> 3 \| net 2200 cents \| 2 units`。另有[补打](../examples/gateway/main.mbt)与[退款](../examples/refund_audit/main.mbt)示例。 |
| 7. 核心测试 | [交付物与检查入口](#evidence)列出协议、异常输入、金额、差分和浏览器并发测试。 |
| 8. Mooncakes | 在仓库之外按 README 安装 [0.4.6](https://mooncakes.io/docs/wcx-dev-4837/moon-escpos)，用 `moon tree` 确认解析版本，再运行 `moon test`。 |
| 9. 开源许可 | 对照仓库 [MIT 许可证](../LICENSE)、[OSI 条目](https://opensource.org/license/mit)与[第三方使用说明](../THIRD_PARTY.md)。按下方步骤核对网页随附文本。 |

在 GitHub 和 Mooncakes 分别打开本版 README。每次返回顶部后，用鼠标左键单击一个目录项。核对地址末尾的片段，并确认相应标题已滚动到可见区域上方。

| 中文目录 | 地址片段 | 到达的标题 |
|---|---|---|
| 三分钟演示 | `#demo` | Demo |
| 安装与最小示例 | `#install` | Install |
| 测试与协议范围 | `#ci-checks` | CI checks |

再从 [GitHub](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/README.md) 和 [Mooncakes](https://mooncakes.io/docs/wcx-dev-4837/moon-escpos@0.4.6) 的 README 分别打开「九项验收对照」和「从原单选品」。确认进入 GitHub 的 `v0.4.6` 文件页，中文可读，分别定位到「十二月验收对照」和「场景四 · 按原单退款」。其余跨文件链接也应指向同一标签。发布前运行 `node --test web/readme.test.mjs`，发布后核对两站的实际显示和跳转。

分别在设计器、在线演示和断网打开的单文件中点击小票下方的「开源许可」。展开三段文字，核对项目 MIT、MoonBit Core 的 Apache 2.0 许可与 `NOTICE`。关闭弹窗后继续原来的操作。构建后运行 `node --test web/browser/licenses.test.cjs` 可在 Chrome 中逐一比对原文。

## 初审申报与终审交付对照

对照[项目申报书](PROJECT_PROPOSAL.md)声明的功能范围与初审通过后（2026-12-11 起）的集中开发记录，交付完成度如下：

| 阶段 | 范围与里程碑 | 终审交付状态 |
| --- | --- | --- |
| 初审申报承诺 | M1–M7：`Receipt` / `ReceiptOp` IR、58mm/80mm/自定义纸宽 `ReceiptBuilder`、CJK 双宽折行与三/四列对齐、ESC/POS 核心指令编码与字节反解析器、终端字符画与 SVG 双模预览、JSON 票据编解码、服装销售单 CLI 及 ≥80 项测试 | 已完成，测试数量以对应提交的 CI 为准 |
| 初审后新增 · 协议与图形算法 | M8–M9、M15、M28、M30：`ESC p` 钱箱脉冲、`ESC B` 蜂鸣、`ESC t` 代码页与 `FS &` / `FS .` 汉字模式；`GS v 0` 光栅单色位图、Floyd-Steinberg / Atkinson 灰度误差扩散抖动与 PGM `P2` / PBM `P1` 解析；退换货红字冲销单与交接班 Z-Report；六种 ISO 一维条码（`EAN-13` / `EAN-8` / `UPC-A` / `ITF` / `CODE128` / `CODE39`）与纯 MoonBit QR Model 2 可扫码 SVG 渲染 | **已完成** |
| 初审后新增 · 可复用核算包 | M22–M25、M29、M31：独立子包 `wcx-dev-4837/moon-escpos/retail`，提供商品/会员校验、多关键词检索与扫码精确匹配、最大余数法整单优惠分摊与部分退货核算、`BigInt` 防溢出库存计划、跨单退货账本校验、营业日/渠道销售报表及防公式注入 CSV 导出，附独立示例 [examples/checkout](../examples/checkout/main.mbt) | **已完成** |
| 初审后新增 · 在线工作台与直打 | M11–M14、M16–M21（PR [#18](https://github.com/wcx-dev-4837/moon-escpos/pull/18)–[#26](https://github.com/wcx-dev-4837/moon-escpos/pull/26)）：GitHub Pages 在线设计器、WebUSB / Web Serial 热敏机直打（直打自动剥离钱箱脉冲）、本地商品库与扫码枪加购、会员与成交扣库、日结 CSV 对账及 Web Locks 多标签页一致性备份恢复 | **已完成** |
| 初审后新增 · 发布与 CI 验包 | M10、M26–M27：四后端零警告检查、`.mbti` 公共接口门禁、发布包解压与外部消费模块回归测试、历史发布时 Mooncakes 注册表 `0.3.1` 与 GitHub Release 同步对齐 | **已完成** |

## 从源码运行

安装 Git 和 [MoonBit 工具链](https://www.moonbitlang.com/download/)。要复现 CI 的版本，在运行官方安装脚本前设置环境变量 `MOONBIT_INSTALL_VERSION=1.0.0-rc3+59b6157b9`。用 `moon version --all` 核对 `moonc` 版本和 `moon`、`moonrun` 的构建号 `0.1.20261218 (6ec65ea 2026-12-18)`。请从仓库根目录执行以下命令。

```sh
moon check --deny-warn
moon test
moon run examples/checkout
moon run cmd/main -- --template sale --paper 80mm --format text
moon run cmd/main -- --template return --paper 80mm --format text
moon run cmd/main -- --template zreport --paper 80mm --format text
```

可打开[在线设计器](https://wcx-dev-4837.github.io/moon-escpos/)验证主线。要复现本版场景，请使用 [v0.4.6 源码](https://github.com/wcx-dev-4837/moon-escpos/tree/v0.4.6)。本地构建需要 Node.js 24，执行 `node web/build.mjs` 后用静态服务器打开 `_build/site`。自动化浏览器用例另需 Google Chrome 和 npm，首次运行前先准备本地页面和锁定的测试依赖。

```sh
node web/build.mjs
npm ci --prefix web/browser --ignore-scripts --no-audit --no-fund
```

### 场景一 · 无打印机调试

将[销售单](../examples/sale.json)导入设计器，选择 58 mm。两件商品合计 228 元，扣减 20 元后应为 208 元。切换 SVG、文本、十六进制和反汇编视图，检查中文对齐与切纸事件。切换至 80 mm 后金额保持不变。CLI 可用 `--format disasm` 检查同一组打印命令。

### 场景二 · 换货与交班

在空白浏览器环境中确认成交场景一的销售单，再导入[退换单](../examples/return.json)。短袖原价 69 元，分摊优惠 6.05 元，按实付 62.95 元退回，换入 59.90 元商品，应退 3.05 元。确认成交后两笔净收 204.95 元。再导入[独立的日结样例](../examples/zreport.json)，四笔销售和一笔退换合计净收 1328.85 元。日结按换入、退回数量调整热销榜。同一 SKU 的英文大小写变体按一个商品处理。

### 场景三 · 带库存的销售与恢复

运行 `moon run examples/checkout`，输出应为 `TS-M 5 -> 3 | net 2200 cents | 2 units`。[示例代码](../examples/checkout/main.mbt)用 1200 分的单价销售两件，优惠 200 分。它只计算变更计划，调用方负责持久化。

网页验证请用独立浏览器配置文件。在商品库添加编号 TS-M、单价 12 元、库存 5 件的商品，选品两次，在销售单填写 2 元优惠。先保存，确认库存仍为 5。选择会员并确认成交后库存为 3，销售报表净收 22 元。重复入账会被阻止。下载完整备份，在另一个空白浏览器配置文件恢复，核对原会员、库存 3 件和一笔流水。恢复时不会重放扣库。

### 场景四 · 按原单退款

在空白浏览器环境中，将示例销售单优惠改为 22.80 元并确认入账。切到示例退换单，原价 69 元的短袖按整单九折应退 62.10 元。按示例预填的 62.95 元入账应被拒绝。点击「按原单实付计算」，核对退回单价 62.10 元、换入单价 59.90 元、应退差额 2.20 元。入账后导出完整备份，恢复到空白环境，核对净收 203 元。更改原单金额后，应重新按实付计算。

**手工商品分批退回（0.4.3 起）**　在另一个空白环境中按以下步骤验证。

1. 新建销售单，手工添加两行同名短袖。第一行 1 件，每件 5 元。第二行 2 件，每件 12 元。无优惠，确认入账并记下单号。
2. 切到退换货，填写同店原订单编号和新的退换单号。点「从原单选品」，第二行填 3 应提示超量。改填 1，金额应为 12 元。取消后原草稿不变。
3. 重新选择第二行 1 件，点击「替换退回商品」。核对换入行未变，再删除示例换入行并完成入账。手工商品不改变库存。
4. 换一个新的退换单号，再次选品。第二行应显示原售 2、已退 1、可退 1。退完最后一件后，这行不能再选。第一行仍可退 1 件。

### 场景五 · 旧版超额退款

使用 [v0.3.1 合成样例](../web/fixtures/v031-overrefund.json)，只在空白浏览器配置中验证。选择备份文件后，正常恢复应被阻止。点击「核对所选文件」，可看到月光服饰的原单 POS-20261209-018 和退货单 RT-20261210-003，超额 2.00 元。下载副本，再尝试恢复该副本，应显示不可恢复。核对前后本机商品、会员和流水不变。

运行 `node web/build.mjs` 后，执行 `node --test web/refund-audit.test.mjs`，另用 `node --test web/browser/checkout.test.cjs` 验证真实页面。样例由 v0.3.1 的内存门店下单、退款和完整导出生成，使用演示商品，原价 1000 分、优惠 200 分、按原价退 1000 分。

### 场景六 · 复制单号后核对退款

使用 0.4.6 构建的页面和空白浏览器配置。按场景一入账，在退换单的原单号前加一个全角空格，在门店名末尾加一个不换行空格，退回单价填 69 元。确认成交时应提示金额超限，不能入账。按原单实付计算后才可入账。打开销售报表，应只显示一个实际门店，选中它仍应看到净收 204.95 元。

运行 `node --test web/store.test.mjs web/reconcile.test.mjs` 验证库存、第二次退款、备份恢复和报表。手工核对时还可在退换单支付方式末尾加空格，销售报表和日结的同名渠道应合并，导出的 CSV 应保留每笔原始文字。

### 场景七 · 中断写入与完整替换

在仓库根目录执行 `node --test web/backup.test.mjs web/store.test.mjs`。测试在内存里模拟写入失败、回滚失败、提交前出现异常标记、恢复失败和正常重试。请勿在实际门店的浏览器里模拟故障。

执行 `node --test web/browser/checkout.test.cjs`。Chrome 测试在独立环境中确认入账与单独编辑受阻，取消替换仍保留标记。即便四个集合与备份相同，明确确认完整替换后也应恢复入账能力。正常入账时，另一标签页下载的备份必须包含同一次库存变动与交易。

### 场景八 · 留存中断现场与保护旧页面（0.4.2 起）

构建页面后运行以下用例。Chrome 使用独立配置，页面和测试数据均来自本地。

```sh
node web/build.mjs
node --test web/backup.test.mjs web/refund-audit.test.mjs web/store.test.mjs
node --test web/browser/checkout.test.cjs
moon test retail/retail_wbtest.mbt --target all
```

| 操作 | 核对结果 |
|---|---|
| 在测试环境中保存库存为 8 件的备份，再模拟本机库存为 7 件、流水损坏、会员未保存和写入中断 | 点击「核对中断现场」仍能下载四类记录原文。损坏流水和未保存会员分别标明，原始存储不变 |
| 选择完整备份，预览替换后点「对照所选备份」 | 显示 ITEM-1 备份 8、本机 7，先前的确认恢复按钮失效。现场副本不能恢复或用于退款核对 |
| 另一标签页更改现场，或在等待下载时关闭并重新打开备份窗口 | 过期副本不再可下载，旧请求不会在新窗口下载。重新发起的正常下载可完成 |
| 另一标签页恢复同一记录编号、不同单号的历史订单，再从旧页面删除 | 提示记录已变化，保留新订单并刷新列表 |
| 以旧版样例生成同店重复单号、原售 1 件累计退 2 件或会员不一致的流水 | 提示冲突位置、原单与商品数量或关联单号。核对和恢复均拒绝异常记录，本机原文不变 |
| 另一页持有写锁，双击保存商品或会员，取消或关闭后重新编辑，再释放锁 | 只有一次排队请求，原记录与新草稿不变。再次保存可生效 |
| 在隔离测试中将旧单数量设为 0、清空支付方式或改动库存变化，再尝试入账 | 指出异常流水位置。库存、历史、流水、会员和写入标记均未改动。有效完整备份替换后可入账 |

实现细节和恢复边界见 [R03 现场核对决策](../specs/decisions/R03-interruption.md)。

<a id="evidence"></a>

## 交付物与检查入口

| 能力 | 代码与验证 |
| --- | --- |
| 票据排版、编码、反解析 | [公开接口](../pkg.generated.mbti)、[协议测试](../encoder_wbtest.mbt)、[反解析测试](../inspector_wbtest.mbt) |
| 退换、日结、条码与二维码 | [零售测试](../retail_wbtest.mbt)、[二维码测试](../qr_wbtest.mbt)、[预览图](previews/) |
| 可移植的库存计划、会员及流水校验、销售汇总 | [retail 接口](../retail/pkg.generated.mbti)、[跨后端测试](../retail/retail_wbtest.mbt)、[三个下游示例](../examples/) |
| 恶意字节对抗与跨语言独立预言机差分 | [全前缀截断与预算测试](../hostile_wbtest.mbt)、[104 场景双向差分](../scripts/differential.py)、[CLI 契约测试](../scripts/cli_smoke.py)、[仓库自审](../scripts/audit.py) |
| 浏览器与 MoonBit 互操作 | [桥接层](../web/bridge/retail.mbt)、[金额与 Unicode 测试](../web/retail.test.mjs)、[多标签页回归](../web/browser/checkout.test.cjs) |
| 协议覆盖、查重与合规边界 | [协议覆盖矩阵](protocol-coverage.md)、[选题与语义查重](competition/duplicate-check.md)、[第三方许可](../THIRD_PARTY.md)、[AI 披露](../AI_USE.md) |
| 开发过程 | [提交](https://github.com/wcx-dev-4837/moon-escpos/commits/main/)、[议题](https://github.com/wcx-dev-4837/moon-escpos/issues?q=is%3Aissue)、[合并请求](https://github.com/wcx-dev-4837/moon-escpos/pulls?q=is%3Apr)、[自动检查](https://github.com/wcx-dev-4837/moon-escpos/actions/workflows/ci.yml) |

### 构建与独立引用

四后端检查需要 Node.js 24 和原生编译工具链。独立差分与自审的 Python 环境见 [完整检查命令](REFERENCE.md#ci-checks)。

```sh
moon fmt --check
moon info --target all
git diff --exit-code HEAD -- '*.mbti'
moon check --deny-warn --target all
moon build --deny-warn --target all
moon test --deny-warn --target all
moon test --release --deny-warn --target all
moon clean
moon package
node web/build.mjs
node --test web/*.test.mjs
npm ci --prefix web/browser --ignore-scripts --no-audit --no-fund
node --test web/browser/*.test.cjs
```

Chrome 测试需要本机有 Google Chrome。网页构建和 Node 测试不依赖 Playwright。在 PowerShell 7.3 或更新版本里执行以下命令验证打包结果。

```powershell
./.github/scripts/check-package.ps1 -Scratch ([IO.Path]::GetTempPath())
```

脚本只从归档中取文件，逐张比对三类票据的 SVG，然后新建独立消费模块。在四个后端各执行 4 项外部测试和 3 个示例，核对库存和实收金额、补打去除钱箱指令以及分次退款金额。此步骤使用本地归档依赖。要确认注册表交付，请在项目外新建模块，执行 [README 的安装步骤](../README.md#install)，检查 `moon view wcx-dev-4837/moon-escpos@0.4.6` 与 `moon test` 的输出。使用 `moon tree` 确认消费项目解析到 0.4.6，且未使用本地路径覆盖。

<a id="device-check"></a>

## 实机验证记录表

目前的自动化结果覆盖指令、预览和模拟传输。下表用于补充目标设备的实测证据，初始状态均为待验证。若有设备，在[设计器](USER_GUIDE.md#连接打印机与补打)中使用合成订单，关闭钱箱和蜂鸣，先核实机型支持的编码与指令，再打印一张。离线演示不发送数据。

记录测试日期、Git 提交、打印机型号与固件、纸宽、编码、连接方式、浏览器和操作系统。每台设备单独记录，仅留存脱敏结果。

| 项目 | 可复查的证据 | 结果 |
|---|---|---|
| 中文与金额 | 留存纸样，核对「月光服饰」、商品列、折扣及实收 208.00 元 | 待验证 |
| 条码 | 扫描销售小票，核对 EAN-13 为 `6901234567892` | 待验证 |
| 走纸与切刀 | 核对票尾完整，记录切刀模式及是否只出一张。不支持时注明型号限制 | 待验证 |
| 执行与故障 | 分开记录浏览器发送状态和设备实际出纸。遇到中断先查看纸样与历史，确认后再决定是否补打 | 待验证 |

## 实现边界与排错

- 根包与 `retail` 仅使用 MoonBit 核心库及本模块内的包。前者负责票据，后者使用整数分和任意精度整数计算。浏览器负责表单、时区、本地数据写入、打印设备连接。Web 适配层调用宿主的 Unicode 小写转换，原始 SKU 保留用于显示。
- [PR #26](https://github.com/wcx-dev-4837/moon-escpos/pull/26) 记录了库存与备份修复。跨标签页加锁后，另一标签页仍有可能先观察到部分写入。多项写入使用进行中标记，导出会等待写入结束并复核读取结果。相关测试在写库存和写流水之间暂停，验证下载的数据来自同一次入账。
- 入账和备份导入复用同一套退货校验。先索引同店原单，再累计每个 SKU 的退货件数和金额，避免记录顺序影响结果。外部原单的剩余可退量仍需人工核实。会员删除后保留原流水的 ID，不会把旧消费转给新会员。
- CLI 和网页不代收款。浏览器记录保存在当前站点的本地存储中，没有云端同步。打印机需支持相应指令及字符编码。自动化检查覆盖字节和模拟传输，具体机型需另行实测。
- 开发过程中使用了 AI 辅助代码实现、测试设计、排错和文档整理，完整披露见 [AI_USE.md](../AI_USE.md)。复核时可对照[技术设计](DESIGN.md)、[协议覆盖矩阵](protocol-coverage.md)、公开接口与上述可运行样例，检查取舍和异常处理。

## 参考与差异

项目按 [Epson ESC/POS 公开命令规范](https://download4.epson.biz/sec_pubs/pos/reference_en/escpos/) 实现编码，API 设计也参考了 Rust 项目 [escpos-rs](https://github.com/fabienbellanger/escpos-rs)（[MIT](https://github.com/fabienbellanger/escpos-rs/blob/46a82c3d54c9852b5717d3a2662096f69667391a/Cargo.toml#L6)）。对照该项目的[命令常量](https://github.com/fabienbellanger/escpos-rs/blob/46a82c3d54c9852b5717d3a2662096f69667391a/src/domain/constants.rs)和[协议方法](https://github.com/fabienbellanger/escpos-rs/blob/46a82c3d54c9852b5717d3a2662096f69667391a/src/domain/protocol.rs)，以下是[编码测试](../encoder_wbtest.mbt)覆盖的共同取值。

| 操作 | 十六进制字节 |
| --- | --- |
| 初始化 | `1B 40` |
| 居中 | `1B 61 01` |
| 启用加粗 | `1B 45 01` |
| 双下划线 | `1B 2D 02` |
| 走纸三行 | `1B 64 03` |

切纸命令使用不同形式。本项目生成 `1D 56 00` 或 `1D 56 01`。以上对照只涉及列出的命令，不表示两库的所有输出完全一致。参考实现无需在运行时安装。
