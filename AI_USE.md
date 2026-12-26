# AI 使用披露

本项目在 `wcx-dev-4837` 设定的架构边界、协议子集与门店业务规则下，使用 AI 编程助手（Codex / Antigravity）辅助完成规范检索、原创 MoonBit 实现、在线工作台、测试用例、跨语言差分脚本与交付文档整理。所有 AI 生成的代码均经过四后端实际编译、零警告类型检查、单元/对抗测试、三个纯公开接口下游工作流、浏览器多标签页回归及独立 Python 参考实现差分验证；具体验证状态以对应提交的 GitHub Actions 运行记录为准。

旧版退款核对任务采用先定预期、再审改动的分工。Antigravity 提出分次退款、同号异店与报告顺序等复核意见，Codex 编写实现并在隔离环境验证。采纳项与已由原实现覆盖的项见 [复核记录](docs/REVIEW.md)。

R02 对 0.4.0 做了三轮静态复核。Antigravity 检查基线、候选实现和后续差异，补充中断后的单项写入、支付渠道和外部验包建议。Codex 负责复现、改动、测试和验包。该轮记录为本地验证，范围见 [R02 验收卡](specs/completed/R02.md)。

项目不将“编译与仿真预览通过”等同于“所有热敏打印机硬件固件全兼容”，也不以公开检索未见同类模块推断全生态绝对唯一。核心库对未实现的 ESC/POS 指令族、输入资源预算上限、UTF-8 字符集前提以及第三方参考许可边界，分别在 [README.md](README.md)、[docs/DESIGN.md](docs/DESIGN.md)、[docs/protocol-coverage.md](docs/protocol-coverage.md)、[THIRD_PARTY.md](THIRD_PARTY.md) 与 [docs/competition/duplicate-check.md](docs/competition/duplicate-check.md) 中如实说明。在线工作台仅在用户本地浏览器存储演示与业务草稿，不收集或上传任何个人数据。
