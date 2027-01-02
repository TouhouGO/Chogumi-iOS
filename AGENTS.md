# 给 coding agent 的说明

Chogumi iOS 是 bgm.tv（Bangumi）第三方客户端 Chogumi 的 iOS 版：原生 Swift + SwiftUI（UIKit 按需补充），以 iPhone 为主，iPad 全屏复用同一套布局，不用 KMP。
这一页只是路由表，自己不写规则：做一件事之前，先读对应的那一页。

| 要做的事 | 先读 / 先调 |
|---|---|
| 改任何代码之前 | [LESSONS.md](LESSONS.md)：合进来的工作里做错过什么，挡住它的规则是哪条 |
| 写 Swift / SwiftUI 代码前 | **1. 激活技能**：先加载 `swiftui-pro` 技能，规避过时 API 与状态管理反模式<br>**2. 查证接口**：涉及不确定的修饰符、iOS 26 新特性或 SF Symbols，**严禁猜测**，必须先调用 **Xcode MCP (`DocumentationSearch`)** 或查阅 `/Applications/Xcode.app/Contents/PlugIns/IDEIntelligenceChat.framework/Versions/A/Resources/AdditionalDocumentation/` 核实签名后再写<br>**3. 读规范**：[代码规范](docs/code-standards.md)（原生 SwiftUI 与 iOS 26 系统特性优先，禁止无谓自绘制） |
| 界面视觉、排版、材质与动效规则 | [iOS 26 界面与交互规范](docs/design/ios-ui-system.md)：核心视觉铁律、Dynamic Type 字阶、连续同心圆角、Liquid Glass、分角色动效与空态交互（**严禁硬编码魔法数字或捏造 SF Symbols**） |
| 决定做不做、怎么做 | [流程](docs/dev/workflow.md)「谁来定」 |
| 本地构建、跑测试、跑门禁、预览验证 | 优先调用 **Xcode MCP (`BuildProject` / `RenderPreview`)** 做实时编译与预览自检，编译零报错后才算完成；静态契约门禁运行 `./tools/ci/check.sh`，完整测试与模拟器流程见 [流程](docs/dev/workflow.md)「本地构建与测试」 |
| 写新门禁、改门禁、拍板固化契约 | **凡负责人拍板定案的视觉、交互或架构规则，必须在同一 PR 内同步补齐静态门禁（`tools/guards/`）与回归测试，禁止只靠口头或文档记忆防止退化**；详见 [流程](docs/dev/workflow.md)「新门禁」与 `tools/guards/sources.py` |
| 攒批开 PR、写 PR 正文、合并 | [流程](docs/dev/workflow.md)「合并前」 |
| 改了功能、设置或架构：同一个 PR 里改哪些文档 | [流程](docs/dev/workflow.md)「文档跟着改动走」 |
| 打 IPA、分发给人测试 | [流程](docs/dev/workflow.md)「分发」 |
| 每批合入之后的复盘与记忆同步 | [流程](docs/dev/workflow.md)「复盘」；条目格式在 [LESSONS.md](LESSONS.md) 开头。凡敲定新设计/交互规则、收到负责人纠偏或完成一批合入，**同步更新本地 `.memories/`**（对应专项文件及 `INDEX.md` / `MEMORY.md`，不进仓库） |
| **已定设计标准与决策** | **不进仓库：`.memories/`（gitignore）。先读 `MEMORY.md`、`INDEX.md`、`ios-design-bar.md`（质感标杆）、`ios-craft-notes.md`（工艺）、`ios-ia-wireframe.md`（已定信息架构）、`ios-start-plan.md` 与 `feedback-reuse-android-interactions.md`（复用安卓成熟交互状态机）** |
| 实现交互状态机、排序锚定与已解边界 | **先核对并直接复用安卓仓库 `../Chogumi`**（对应 ViewModel / 纯函数与 `../Chogumi/LESSONS.md`）中已验证成熟的交互状态机与边界逻辑，**严禁自行重写简化版踩回已修旧坑**（详见 `.memories/feedback-reuse-android-interactions.md`） |
| 设计新界面、新交互与动效 | 先出原型给负责人看，点头之后才写代码；**交互逻辑复用安卓成熟方案，但视觉与容器绝不照搬安卓版的页面结构或 Material 3 规则**——严格遵循 iOS 26 原生系统特性与质感标准（见 [iOS 26 界面与交互规范](docs/design/ios-ui-system.md) 与 [代码规范](docs/code-standards.md)） |
| bgm.tv 接口、服务端的脾气（分页、鉴权、限流……） | [开发须知](docs/dev/guide.md) §1；未覆盖的新接口先核对安卓仓库 `../Chogumi/docs/dev/guide.md` §1 与 `.memories/` 实测记录后再补进本文件 |
| 找该改哪个文件 | [开发须知](docs/dev/guide.md) §0「工程结构与改什么去哪里」 |
| 外部贡献者的 issue 与 PR | [CONTRIBUTING.md](CONTRIBUTING.md)、[SECURITY.md](SECURITY.md) |
| 调查报告、原型草稿、录屏、flaky 日志 | 不进仓库：`.memories/` 或 `.devdoc/`（gitignore 本地私密目录）。仓库只放代码与规则 |

## 现阶段

核心界面与交互已按 iOS 26 规范正式落地；新增页面或大的交互变更仍须先出原型给负责人确认，工程实现、测试与合并由 agent 自主推进（见 [流程](docs/dev/workflow.md)「谁来定」）。
暂时没有苹果开发者账号，分发经 GitHub Release 发未签名 IPA（见 [流程](docs/dev/workflow.md)「分发」）。

不在仓库里提到其他同类客户端项目的名字（PR 正文、commit、代码注释、文档都不提）；README 不写 AI 相关描述。
