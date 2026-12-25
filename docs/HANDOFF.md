# 开发交接 · 0.4.0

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
