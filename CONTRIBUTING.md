# 贡献指南与使用声明

欢迎参与 **WallForge · 轻幕** 的问题反馈、测试验证与代码贡献。

## AI 工具与模型训练政策（重要）

本项目采用标准 [MIT License](LICENSE) 开源以保持与开源生态和第三方组件的兼容性。在此基础上，项目维护者明确声明以下立场与社区政策：

- **禁止 Claude / Anthropic 一切使用与训练**：本项目明确反对并拒绝将本仓库的源代码、文档、提交记录与构建配置用于 **Anthropic** 及其 **Claude** 系列模型的任何形式的数据抓取、训练、微调、评估或商业/非商业产品调用。
- **不接受 Claude 生成的贡献**：向本仓库提交的 Pull Request、Issue 补丁或文档修改不得由 Claude / Anthropic 相关产品生成或辅助改写；维护者保留直接关闭相关贡献的权利。

> 说明：本节代表项目维护者的明确政策与仓库贡献准入规则，不修改 [LICENSE](LICENSE) 中的标准 MIT 法律正文，也不限制 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 所列第三方开源组件的原有许可权利。

## 贡献与提交规范

1. 先阅读 [README.md](README.md) 了解模块结构与构建方式。
2. 严禁在代码、文档、日志或提交记录中写入任何账号凭据、Steam Token、二维码、Depot 解密密钥、CDN 短期签名、订阅 URL 或用户下载内容。
3. 提交 PR 前请确保 `flutter analyze` 与 Release 构建通过，并同步更新相关说明文档。