# 安全政策（Security Policy）

## 安全边界说明

- **账号与凭据**：Steam 密码与验证码仅用于当次认证，不落盘、不写入日志；账号名与 refresh token 保存在应用私有目录 `noBackupFilesDir/login.bin`，通过 Android Keystore AES-GCM 加密，并关闭系统应用备份。设备已被恶意 root 控制时的运行期内存读取不在保护范围内。
- **高危数据禁止记录**：账号密码、登录/刷新令牌、二维码内容、Depot 解密密钥、CDN 短期签名、订阅 URL 与用户下载内容严禁写入任何日志、文档或提交记录。
- **隐私诊断隔离**：本公开仓库仅包含无操作空桩 `android/app/src/noPrivacyDiagnostics`，不包含任何隐私诊断实现或 ADB 日志读取入口；应用内手动导出与分享的日志始终为纯脱敏状态。
- **Web 壁纸隔离**：本地 Web 壁纸运行在禁用文件访问、Cookie、持久化 DOM 存储与多窗口的隔离 WebView 中，默认纯离线，仅在用户按作品显式开启联网策略后放行受控的公网 HTTPS 443 请求。

## 报告安全漏洞

如发现凭据泄露、路径穿越、WebView 沙箱逃逸或网络策略绕过等安全问题，请勿直接在公开 Issue 中披露完整利用细节；请通过本仓库已启用的 GitHub **Security Advisories（私密漏洞报告）** 提交复现步骤与影响范围（入口：`Security → Advisories → Report a vulnerability`），维护者将在核实后尽快修复并发布说明。