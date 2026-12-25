# 变更记录

## 0.4.0（2026-12-25）

- **旧版退款核对**　新增 `retail.audit_refunds`、本机及完整备份的只读核对入口。逐项列出超额和无原单的退货，可下载专用核对副本。入账与恢复仍拒绝超额退款。
- **退换货**　新增 `retail.plan_refund_items` 和网页「按原单实付计算」。成交与恢复备份时按同店原单逐 SKU 核对累计退货数量和折后金额。旧流水超额时保留原记录并阻止完整备份通过校验。
- **条码**　反解析按实际码制检查载荷，非法条码保留为未知事件，后续指令仍能解析。预览同步限制编码后的字节长度。
- **JSON**　新增 `parse_integer_json`，对原始数字做精确整数检查，防止极小数值下溢或小数被舍入成整数。允许等值的整数写法如 `10e-1`。代码页必须在 0 到 255 之间。

### 工程审计与跨语言差分加固

- **输入资源预算与对抗测试**：限制自定义纸宽列数为 `16..=512`（CLI 与票据 JSON 拒绝越界值，编程接口按实际排版列数导出 JSON），票据 JSON 兼容省略版本号的输入，显式版本号仅接受数字 1，最大 `4,194,304` 代码单元与 `10,000` 操作上限，限制外部位图与 Netpbm 输入尺寸/像素预算；新增 `hostile_wbtest.mbt` 覆盖全严格前缀截断（`0..N-1`）、帧长度篡改与控制字符走私拦截（四个后端各 **374 项** MoonBit 测试零警告通过）。
- **跨语言独立预言机差分验证**：在 `web/bridge` 暴露版本化 `moon-escpos/1` 测试协议；新增纯标准库 `scripts/cli_smoke.py`（40 项多格式契约 + 16 项拒绝用例）与 `scripts/differential.py`（联合 `python-escpos 3.1`、`python-qrcode 8.2`、`python-barcode 0.15.1` 与 Python `Fraction` 验证 **104 个**双向协议、光学矩阵与优惠分摊守恒场景）。
- **下游工作流与仓库自审**：新增 `examples/gateway`（灰度抖动店标、协议反解析审计与补打剥离钱箱）和 `examples/refund_audit`（整单优惠最大余数分摊、防套利分批退货与防注入 CSV）两个纯公开 API 可执行示例；新增 `scripts/audit.py` 与 `scripts/test_audit.py` 自动审计 `moon.mod`、安装文档版本同步、实质生产代码规模与有效工程提交历史，并消除 `.github/scripts/check-package.ps1` 的版本号硬编码。
- **合规与边界治理文档**：新增 `AI_USE.md`、`THIRD_PARTY.md`、`docs/protocol-coverage.md` 与 `docs/competition/duplicate-check.md`；CI 锁定并公开存证 MoonBit 工具链版本。

## 0.3.1（2026-12-21）

- 修复备份恢复后检索命中商品的编辑状态同步，统一跨端商品检索与对账 CSV 的 Unicode 空白及大小写处理。

## 0.3.0（2026-12-21）

- 新增灰度图像固定阈值 / Floyd-Steinberg / Atkinson 误差扩散抖动与 Netpbm PGM `P2` 解析。
- 新增 `EAN-8`、`UPC-A`、`ITF` 一维条码编解码及 ISO SVG 模块渲染，新增 `ESC t` 代码页选择与 `FS &` / `FS .` 汉字模式指令闭环。
- `retail` 包新增 Hamilton 最大余数法整单优惠分摊（`allocate_sale_discount`）、防套利分批退货核算（`plan_refundable_cents`）、多关键词商品检索/扫码匹配与防公式注入对账 CSV 导出。

## 0.2.1（2026-12-20）

- 新增独立可复用子包 `wcx-dev-4837/moon-escpos/retail`（库存变更计划、会员与关联退货流水校验、营业日/渠道销售报表）及 `examples/checkout` 示例。
- 新增 `docs/VERIFICATION.md` 复现指南、`python-qrcode` 像素级测试对照与 Chrome 多标签页并发入账/备份一致性回归测试（Web Locks + 写入标记复核）。

## 0.2.0（2026-12-19）

- 新增 `GS v 0` 单色光栅位图、`ESC p` 钱箱脉冲、`ESC B` 蜂鸣指令，以及退换货红字冲销单与交接班日结 Z-Report 模板。
- 新增纯 MoonBit QR Model 2（版本 1–40、UTF-8 ECI 26）与 `EAN-13` / `CODE128` / `CODE39` 可扫码 SVG 渲染。
- 上线静态 Web 小票设计器，支持 WebUSB / Web Serial 热敏打印机直打、本地商品库、扫码枪加购、会员管理、销售报表与本地数据备份恢复。

## 0.1.0（2026-12-11）

- 初审核心 MVP：`Receipt` / `ReceiptOp` 声明式 IR、58mm/80mm/自定义纸宽 `ReceiptBuilder`、东亚 CJK 双宽折行与多列对齐、ESC/POS 核心指令编码器与字节流反解析器、终端字符画与 SVG 双模虚拟小票预览、JSON 编解码与服装销售单 CLI。
