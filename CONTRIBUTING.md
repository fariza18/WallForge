# 贡献指南与维护者政策

欢迎参与 **WallForge · 轻幕** 的问题反馈、测试验证与代码贡献。

## AI 工具与模型训练政策（重要）

本项目原创源码采用标准 [MIT License](LICENSE) 发布，以保持与开源生态和第三方组件的兼容性。在此基础上，项目维护者明确声明以下**社区政策与贡献准入规则**：

- **维护者反对将本仓库用于 Claude / Anthropic**：维护者明确反对将本仓库的源代码、文档、提交记录与构建配置用于 **Anthropic** 及其 **Claude** 系列模型的数据抓取、训练、微调、评估或相关产品集成。
- **不接受由 Claude / Anthropic 生成或辅助的贡献**：向本仓库提交的 Pull Request、补丁或文档修改请勿使用 Claude / Anthropic 相关产品生成或改写；维护者保留直接关闭不符合本政策的 Pull Request 或 Issue 的权利。

> **法律边界说明**：本节属于项目维护者的明确立场与本仓库的社区贡献准入政策，**不修改** [LICENSE](LICENSE) 中的标准 MIT 授权正文，也不对第三方依据 MIT 协议或 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 中各开源协议合法享有的权利附加额外法律限制。

## 贡献与提交规范

1. 先阅读 [README.md](README.md) 了解架构、构建方式与安全边界。
2. 严禁在代码、文档、日志或提交记录中写入任何账号凭据、Steam Token、二维码、Depot 解密密钥、CDN 短期签名、订阅 URL、正式签名密钥（`*.jks` / `key.properties`）或用户下载内容。
3. 本仓库为公开构建仓库，不得引入隐私日志采集或绕过正版所有权校验的代码。
4. 提交 PR 前请确保 `flutter analyze` 与 `flutter build apk --release --split-per-abi --target-platform android-arm64` 正常通过，并同步更新受影响的文档。