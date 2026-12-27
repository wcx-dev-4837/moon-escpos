# moon-escpos 协作约定

开发前先读 [交接记录](docs/HANDOFF.md) 和当前任务卡。核对分支、工作区、基准提交和交付范围，保留已有改动。仓库里的业务样例用合成数据，不提交真实门店流水、联系方式或密钥。

## 一次迭代

1. **定义结果**　从 [任务模板](specs/templates/task.md) 复制到 `specs/active/`。写出一个用户动作、正常与异常输入、旧数据、不可改变的结果和排除项。把需用户决定的业务规则单列。
2. **独立复核**　先按任务卡推导预期，再阅读实现。涉及协作时，按用户指定分工。记录复核方实际看过的材料、建议与取舍。没有独立审查时如实标注。
3. **复现与修复**　先在基准上复现，再添加针对行为的回归测试。协议和金额逻辑在 MoonBit 里实现，网页负责交互与存储。金额用整数分，跨语言传输大额时使用十进制字符串。一个提交处理一个可验证的问题，携带对应测试。
4. **验证**　按 [CI](.github/workflows/ci.yml) 跑相关测试和整体验证。先检查格式、四后端和 `.mbti` 差异。改网页先构建再测，改备份要覆盖旧版文件、异常数据、并发和失败后零写入。更新文档中的使用步骤、边界与已知限制。
5. **交接**　把结果记入 [复核记录](docs/REVIEW.md)，完成的卡移动到 `specs/completed/`，更新交接记录。区分本地提交、远端分支、PR、主线 CI、Pages、Release 与 Mooncakes。只执行本轮已授权的交付动作。

## 快速检查

```sh
moon fmt --check
moon info --target all
git status --short
moon check --deny-warn --target all
moon build --deny-warn --target all
moon test --deny-warn --target all
moon test --release --deny-warn --target all
node web/build.mjs
node --test web/*.test.mjs
npm ci --prefix web/browser --ignore-scripts --no-audit --no-fund
node --test web/browser/*.test.cjs
```

完整验收另含三组下游示例、独立差分、CLI、源码自审和独立验包，命令及依赖见 CI。浏览器测试使用隔离配置。真机结果单独注明型号和复现方法。
