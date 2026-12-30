# 开发交接 · 0.4.6

## 安装和复验

[GitHub Release v0.4.6](https://github.com/wcx-dev-4837/moon-escpos/releases/tag/v0.4.6) 对应本版独立安装示例和离线演示。使用 [Mooncakes 0.4.6](https://mooncakes.io/docs/wcx-dev-4837/moon-escpos@0.4.6) 时，在仓库以外的项目按 [README](../README.md#install) 执行安装和测试。用 `moon tree` 确认解析到 `wcx-dev-4837/moon-escpos@0.4.6`，用 `moon view wcx-dev-4837/moon-escpos@0.4.6` 核对注册表。详见[任务卡](../specs/completed/R09.md)和[变更记录](../CHANGELOG.md)。

打开[三分钟演示](https://wcx-dev-4837.github.io/moon-escpos/demo.html)，或用 Chrome 离线打开单文件。默认销售 208.00 元，退差额 3.05 元，日结净收 204.95 元。恢复后应有两笔流水。演示只使用内存数据。从源码构建请执行 `node web/build.mjs`，离线版位于 `_build/demo.html`，完整站点位于 `_build/site`。

## R09 · 跨文件链接与版本同步

0.4.5 的相对路径在 Mooncakes 上指向原始文件。部分浏览器会误判中文编码，章节链接也无法定位。详见 [Mooncakes #210](https://github.com/moonbitlang/mooncakes.io/issues/210)。0.4.6 将 README 的 28 处跨文件链接固定到 GitHub 同版标签，覆盖 19 个文件。中文目录与正文保留，三个页内片段沿用 R08。

1. 升版时同步更新 `moon.mod`、README 的安装命令、Release 地址和所有 `/blob/v版本号/` 路径。运行 `node --test web/readme.test.mjs` 核对本地文件、章节与标签。新标签推送前请用本地文件核对目标。
2. 发布后从 [GitHub](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.6/README.md)、[Mooncakes 默认页](https://mooncakes.io/docs/wcx-dev-4837/moon-escpos)和固定版本页进入。核对文件、章节、页内目录、徽章和外部链接，检查最终地址、中文和目标内容。按[验收指南](VERIFICATION.md#checklist)复测「九项验收对照」与「从原单选品」。
3. 分别查看[本地复核](REVIEW.md)、[修复分支的 PR](https://github.com/wcx-dev-4837/moon-escpos/pulls?q=is%3Apr+head%3Afix%2Fr09-readme-links)、[主线 CI 与 Pages](https://github.com/wcx-dev-4837/moon-escpos/actions/workflows/ci.yml?query=branch%3Amain)、[标签 CI](https://github.com/wcx-dev-4837/moon-escpos/actions/workflows/ci.yml?query=branch%3Av0.4.6)和上方两个发布入口。[上版附件](https://github.com/wcx-dev-4837/moon-escpos/releases/tag/v0.4.5)保留供对照。

## R08 · 中文目录跳转

在 [GitHub](https://github.com/wcx-dev-4837/moon-escpos/blob/v0.4.5/README.md) 和 [Mooncakes 0.4.5](https://mooncakes.io/docs/wcx-dev-4837/moon-escpos@0.4.5) 逐项单击「三分钟演示」「安装与最小示例」「测试与协议范围」。[验收指南](VERIFICATION.md#checklist)列出了三个目标标题。核对标题是否滚动到可见区域，不能只看网址变化。

[0.4.4 复现页](https://mooncakes.io/docs/wcx-dev-4837/moon-escpos@0.4.4)的中文标题链接触发了 [Mooncakes #216](https://github.com/moonbitlang/mooncakes.io/issues/216)。本版通过英文标题自动生成链接目标。手写中文锚点只用于兼容旧 GitHub 链接。平台修复后，仍需在两个站点实测再决定是否更换标题。

交付记录见[本地复核](REVIEW.md)、[修复分支的 PR](https://github.com/wcx-dev-4837/moon-escpos/pulls?q=is%3Apr+head%3Afix%2Fr08-readme-navigation)、[主线 CI 与 Pages](https://github.com/wcx-dev-4837/moon-escpos/actions/workflows/ci.yml?query=branch%3Amain)和[标签 CI](https://github.com/wcx-dev-4837/moon-escpos/actions/workflows/ci.yml?query=branch%3Av0.4.5)。[上版附件](https://github.com/wcx-dev-4837/moon-escpos/releases/tag/v0.4.4)可用于对照。

## R07 · 按需验证 macOS

分支和标签推送、PR 自动运行 Linux 与 Windows。需要 macOS 时，在 [Actions → CI](https://github.com/wcx-dev-4837/moon-escpos/actions/workflows/ci.yml) 手动勾选「同时运行 macOS 检查（Apple Silicon）」。操作和部署条件见[参考文档](REFERENCE.md#ci-checks)，复核范围见[任务卡](../specs/completed/R07.md)。已发布的 v0.4.4 保留发布时的三系统工作流。

## R06 · 网页许可与 README 导航

设计器和演示都可从小票下方打开「开源许可」。换用其他工具链后，请重新执行构建及[验收步骤](VERIFICATION.md#checklist)，确认离线版和站点使用本次构建的许可文本。0.4.4 使用中文标题链接，0.4.5 的目录调整见 R08。

本地复核见[记录](REVIEW.md)。通过[修复分支的合并请求](https://github.com/wcx-dev-4837/moon-escpos/pulls?q=is%3Apr+head%3Afix%2Fr06-distribution)、[主线与 Pages](https://github.com/wcx-dev-4837/moon-escpos/actions/workflows/ci.yml?query=branch%3Amain)、[版本检查](https://github.com/wcx-dev-4837/moon-escpos/actions/workflows/ci.yml?query=branch%3Av0.4.4)和上方发布入口分别核对交付状态。保留 [v0.4.3](https://github.com/wcx-dev-4837/moon-escpos/releases/tag/v0.4.3) 供版本对照。

## R05 · 商品编号、备份日期与验收演示

[PR #39](https://github.com/wcx-dev-4837/moon-escpos/pull/39) 从 `fix/r05-acceptance` 合入 `main`，合并提交为 [`c8831ad`](https://github.com/wcx-dev-4837/moon-escpos/commit/c8831ad439e7ba76e15a46cfbbc388521f5b45b3)。[PR 检查](https://github.com/wcx-dev-4837/moon-escpos/actions/runs/52433029971)与[分支检查](https://github.com/wcx-dev-4837/moon-escpos/actions/runs/52433024649)均通过。合并后的[主线 CI 与 Pages](https://github.com/wcx-dev-4837/moon-escpos/actions/runs/52434607924)、[在线设计器](https://wcx-dev-4837.github.io/moon-escpos/)和上面的版本发布记录可分别核对。

- 商品编号按浏览器小写规则匹配保留编号，旧商品可以读取和改名。恢复预览拒绝本地年份超过 9999 的时间戳。请保留原备份，按提示核对记录。见[使用手册](USER_GUIDE.md)和[任务卡](../specs/completed/R05.md)。
- macOS 托管任务曾因未分到运行器而取消。固定版工具链在 macOS 上需要 Apple Silicon。保留三系统与四后端检查，把 macOS 任务时限从 15 分钟延至 60 分钟。见[复核记录](REVIEW.md)。
- 实机字符集、切刀、蜂鸣和钱箱仍待按[设备记录表](VERIFICATION.md#device-check)验证。

## R04 · 已合并并部署

[PR #38](https://github.com/wcx-dev-4837/moon-escpos/pull/38) 合入 `main`，提交 `e81b046`。[主线 CI](https://github.com/wcx-dev-4837/moon-escpos/actions/runs/52291559133) 三系统通过，[Pages](https://github.com/wcx-dev-4837/moon-escpos/actions/runs/52291559133/job/161728116846) 部署成功。六项修复见[任务卡](../specs/completed/R04.md)与[复核记录](REVIEW.md)。原单选品见[场景四](VERIFICATION.md#场景四--按原单退款)。

## 十二月验收准备

从 v0.4.2（`9e9fe9c`）升级仓库 CI 至 `moonc 1.0.0-rc3+59b6157b9`。复验时先检查 `moonc -v`，再按[九项对照](VERIFICATION.md#checklist)运行。旧工具链会将八份接口文件的生成注释改回旧格式。详见[任务卡](../specs/completed/RC3.md)和[本地复核](REVIEW.md)。

[PR #37](https://github.com/wcx-dev-4837/moon-escpos/pull/37) 只升级工具链和验收说明。0.4.3 沿用 rc3。

## 0.4.2 发布记录

本次将 R03 纳入 0.4.2。见[发版验收卡](../specs/completed/V042.md)和[发布与安装记录](https://github.com/wcx-dev-4837/moon-escpos/releases/tag/v0.4.2)。在项目外安装后用 `moon tree` 核对实际依赖，注册表记录可用 `moon view wcx-dev-4837/moon-escpos@0.4.2` 查询。

## R03 · 发布前复查

分支 `fix/v041-review` 基于 `7f88410`，功能提交截至 `6c9e525`。本轮新增写入中断现场副本与备份差异核对，修复本机 JSON 校验、标记清理、旧账定位、过期下载和历史误删。见[任务卡](../specs/completed/R03.md)、[复查结果](REVIEW.md)和[八个验收场景](VERIFICATION.md)。

发布前的本地检查覆盖四后端各 390 项、Node 117 项、Chrome 12 项、独立对照 104 项、CLI 56 项、自审 7 项及独立验包。复验网页请在仓库运行 `node web/build.mjs`，使用静态服务器打开 `_build/site`。

**后续**　人工解锁和修账需要先约定授权人及核实凭据。门店试用前，按实际机型验证中文、条码、切纸、蜂鸣器及钱箱行为。不要用真实账本模拟故障。

## 0.4.1 发布记录

[PR #35](https://github.com/wcx-dev-4837/moon-escpos/pull/35) 合入主线 `7f88410`，[主线 CI 和 Pages](https://github.com/wcx-dev-4837/moon-escpos/actions/runs/51919872466)、[标签 CI](https://github.com/wcx-dev-4837/moon-escpos/actions/runs/51920262490) 通过。GitHub 和 Mooncakes 已发布 0.4.1。见[发版验收卡](../specs/completed/V041.md)与[发布及独立安装记录](https://github.com/wcx-dev-4837/moon-escpos/releases/tag/v0.4.1)。注册表可用 `moon view wcx-dev-4837/moon-escpos@0.4.1` 核实。

## R02 发布前记录

**本地已完成**　分支 `fix/v040-review` 从 v0.4.0（`93451a3`）开始，代码与测试截至 `46d8a93`。本轮处理退款关联、库存中断保护、示例金额、报表汇总、钱箱预览和发布验包。见[任务卡](../specs/completed/R02.md)、[复核记录](REVIEW.md)和[恢复决策](../specs/decisions/R02-recovery.md)。

**验收**　四后端各 389 项，差分 104 项，CLI 56 项，自审 7 项，Node 110 项，Chrome 8 项。独立归档测试在四个后端分别运行 4 项外部测试和 3 个示例。复验时使用[场景一至七](VERIFICATION.md)和本地构建的网页。

**R02 本地阶段**　当时未推送该分支、未开新 PR，未触发远端 CI、Pages 或发版。GitHub 和 Mooncakes 的 0.4.0 仍为上轮发布内容。没有使用真实账本或连接实体打印机。

**后续**　优先评估写入中断而无可信完整备份时的只读差异导出。其次评估超量退货、重复单号的只读定位。未经核实不得自动改账。需要推广至实体门店时，按机型记录中文字符集、条码、切纸和外设行为。

## 0.4.0 发布记录

[PR #34](https://github.com/wcx-dev-4837/moon-escpos/pull/34) 合入主线 `93451a3`，[CI 和 Pages](https://github.com/wcx-dev-4837/moon-escpos/actions/runs/51803648632) 通过。GitHub 与 Mooncakes 已发布 0.4.0，在外部模块安装后验证通过。

[PR #33](https://github.com/wcx-dev-4837/moon-escpos/pull/33) 已合入主线 `b9f8849`，CI 与 Pages 部署通过。发版范围见 [V040](../specs/completed/V040.md)。发布结果及独立安装记录见 [GitHub Release](https://github.com/wcx-dev-4837/moon-escpos/releases/tag/v0.4.0)，注册表版本可用 `moon view wcx-dev-4837/moon-escpos@0.4.0` 核验。

## R01 合并前记录

**本地功能已完成**　分支 `feat/legacy-refund-review` 基于 `e15541e`。本轮远端基准为 `d8183a4`。上一轮 `e15541e` 尚未合入该主线，合并评审需一并考虑折后退款、条码和 JSON 改动。

| 本地提交 | 内容 |
|---|---|
| 00c6fdf | 协作约定、任务卡、PR 清单 |
| df16052 | MoonBit 同单逐 SKU 核对与网页接口 |
| cecad2d | 反重力复核后补充乱序回归，固定清单排序 |
| f8b778f | 网页只读核对与导出、旧版合成样例、浏览器测试 |

## 如何再验一次

按 [核对流程](VERIFICATION.md) 选取合成旧备份，查看 2.00 元超退。核对副本不是完整备份，不能用于恢复。要恢复先重新选择合并或替换，并通过校验。原始文件、历史流水和旧版备份格式均未改写。

本地通过四后端各 374 项、独立差分 104 项、CLI 56 项、Node 93 项、Chrome 6 项、自审脚本测试 6 项。三个下游示例均已在四后端运行。详见 [复核记录](REVIEW.md) 和 [已完成任务](../specs/completed/R01.md)。

## R01 当时的交付边界与后续

本轮交付本地提交和源码包。未推送、未开 PR、未运行远端 CI 或部署 Pages，未创建新 Release，未发布 Mooncakes。未接入真实门店数据和打印机。

新任务从 [协作约定](../AGENTS.md) 和 [任务模板](../specs/templates/task.md) 开始。若继续改进旧账兼容性，优先定义对超量退货、重复单号的只读诊断。当前这些情况会直接报错。发布前核对主线差异、版本号、线上页面与独立安装结果。
