# 参与贡献

Chogumi iOS 以 GPL-3.0 开源，欢迎 issue 与 PR。动手之前先读这几页，它们就是评审标准：

- [AGENTS.md](AGENTS.md)：改代码前先读哪份文档
- [代码规范](docs/code-standards.md)：单一真源、无死代码、原生 SwiftUI 与 iOS 26 特性优先；违反红线的 PR 不会合入
- [界面与交互规范](docs/design/ios-ui-system.md)：字阶、圆角、Liquid Glass、动效与无障碍铁律
- [流程](docs/dev/workflow.md)：合并前跑什么检查、PR 正文写什么、构建与验证流程
- [开发须知](docs/dev/guide.md)：bgm.tv 接口边界、缓存与会话事实
- [教训](LESSONS.md)：做错过的事和挡住它的规则

## 报告问题

- Bug：使用问题反馈模板，写清复现步骤、App 版本（设置 › 关于 Chogumi）和设备系统版本，能附截图或录屏更好。bgm.tv 网站本身的问题请到 Bangumi 的[番组开发小组](https://bgm.tv/group/dev)反馈。
- 功能建议：使用功能建议模板，说清想要什么、在什么场景下使用。
- 安全问题：见 [SECURITY.md](SECURITY.md)，不要开公开 issue。

## 提交 PR

1. 从最新的 `main` 开分支，一个 PR 只聚焦一件事或同一批关联改动。
2. 推送前在 Mac 本地跑通以下检查，门禁、单测与构建都要绿：
   - `./tools/ci/check.sh`
   - `swift test --package-path Packages/ChogumiKit`
   - `swift test --package-path Packages/ChogumiNetRoute`
   - `(cd Packages/ChogumiNetRoute/go && go test ./...)`（改动 Go ECH 核心时）
   - `xcodebuild -scheme Chogumi -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build`
3. 修 bug 附回归测试（禁止在测试中使用 `Task.sleep`），并在 PR 正文贴出它在改动前代码上失败的那一行。
4. 改界面附浅色与深色模式（以及必要时的减弱动态效果 / 动态字号）模拟器截图或录屏。
5. PR 标题是一句中文：做了什么、关键点；正文按模板写为什么、改了什么、怎么验证、没做什么。
6. 提交、注释与文档用中文，标识符用英文；仓库内不提及其他同类客户端项目名称。

外部贡献者的 PR 在 GitHub Actions 全绿并完成评审后合入，署名保留。

## 本地构建

默认无需 OAuth 凭据即可编译与运行测试（仅使用 Access Token 登录）。如需在 Debug 构建中调试账号密码与浏览器 OAuth 登录，复制 `Config/OAuthApp.local.xcconfig.example` 为已被 `.gitignore` 忽略的 `Config/OAuthApp.local.xcconfig` 并填入自己在 bgm.tv 开发者平台申请的凭据，切勿提交该文件。
