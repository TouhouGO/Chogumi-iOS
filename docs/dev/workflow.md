# 流程：谁来定、本地构建与测试、合并前、分发、复盘

一次改动怎么被检查、合并与复盘，本地怎么跑。代码规则在 [code-standards.md](../code-standards.md)。

## 谁来定

工程实现、测试、要不要重构、删不删死代码，由做事的 agent 自己定，在 PR 正文写理由，不等负责人。
**界面与交互是例外：信息架构还在和负责人一起设计，先出原型（Swift 原型页、模拟器录屏，或项目线程里的设计稿）给他看，
点头之后才写进工程**；安卓版的页面结构与 Material 3 视觉规则不是这里的参照。
负责人只管方向、界面取舍，和不可逆的事：改写历史、删远端分支、发布 Release、申请或花掉开发者账号的钱、对外发消息。
写下的决定（这份文档、[AGENTS.md](../../AGENTS.md)、[LESSONS.md](../../LESSONS.md)）不顺手翻；要翻就单独一个 PR 说明理由。

## 本地构建与测试

默认无需任何 OAuth 凭据即可编译和运行全部测试（默认构建使用 Access Token 登录）。如需在 Debug 构建中调试账号密码与浏览器 OAuth 登录，可复制 `Config/OAuthApp.local.xcconfig.example` 为 Git 忽略的 `Config/OAuthApp.local.xcconfig`，填入 `OAUTH_CLIENT_ID` 与 `OAUTH_CLIENT_SECRET`（回调地址固定为 `chogumi://oauth/callback`）。

Xcode 工程只能在 Mac 上编译——云端线程没有 Xcode，只能读写 Swift 源码与文档文字，不能验证它们能不能编译、测试过不过。
碰到 `.swift`、`.xcodeproj`、`Package.swift` 的改动，编译与测试这一步交给 Mac 上的本地线程；云端线程改完代码后说明「没跑：待 Mac」，
不要凭读代码推断编译结果。

Mac 上（本机仓库检出目录或独立 worktree）：

```bash
# 静态架构与 UI 契约门禁（含 Python 单测）
./tools/ci/check.sh

# App 与它依赖的 ChogumiKit / ChogumiNetRoute
xcodebuild -scheme Chogumi -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build

# ChogumiKit 四个 Swift Package 测试目标
swift test --package-path Packages/ChogumiKit

# ChogumiNetRoute 独立网络路由包与 Go ECH 核心测试
swift test --package-path Packages/ChogumiNetRoute
(cd Packages/ChogumiNetRoute/go && go test ./...)
```

### 模拟器真实入口回归

在装有 Xcode 与 AXe 的 Mac 运行下列命令。脚本创建并在结束时删除自己的 iPhone 模拟器，将源码复制到临时目录，仅在副本的 `AppContainer` 装配处注入回环网络传输。实际 URL 路由、登录表单、页面、仓库和本地存储贯穿整个流程。首次启动新模拟器需要等待系统完成数据迁移。

```bash
python3 tools/entry-tests/circle.py --runtime com.apple.CoreSimulator.SimRuntime.iOS-27-2 \
    --axe /path/to/axe --evidence .devdoc/entry-tests/27
```

可用 `xcrun simctl list runtimes` 选已安装的 iOS 版本。覆盖游客启动进入圈子、重复页后的手动继续、登录菜单展开时主按钮左半部的命中、圈子空页和同游标重试、同账号续期、切号时放行上一账号的旧请求，以及全部小组和个人日志的整页状态。消息中心另验收从铃铛进入短信分段后，同账号续期保留该分段并重新检查网页会话。模拟器截图和请求记录写入 `--evidence` 指定的目录。

### 新门禁（拍板即落契约）

凡负责人拍板定案的视觉规则、控件交互或共享组件架构（例如禁用重复入口、统一滚轮翻页框架、禁用特定眉栏或副文、唯一共享原语），**必须在同一个 PR 内同步补齐两件事**：

1. **静态门禁（`tools/guards/`）：** 复用 `tools/guards/sources.py` 的 Swift 词法屏蔽器新增或扩展对应检查脚本与 `test_*.py` 单测，接入 `tools/ci/check.sh`，确保任何其他位置无法另写第二份平行实现或偷偷回退；
2. **Swift 回归测试（`Packages/ChogumiKit/Tests/`）：** 先在改动前代码或失败样例上验证红一次，再在实现后全绿。

模拟器上要看界面效果时用 `xcodebuild ... -destination 'platform=iOS Simulator,name=<机型>'` 跑起来，或在 Xcode 里直接运行；
录屏存到共享文件夹，不进仓库（见 [AGENTS.md](../../AGENTS.md)）。

## 合并前

仓库已配置 GitHub Actions CI（[`.github/workflows/ci.yml`](../../.github/workflows/ci.yml)），拆分为 3 个并行任务：`guards`（`ubuntu-latest` 跑 `./tools/ci/check.sh`）、`go-tests`（`ubuntu-latest` 跑 Go ECH 单测）与 `ios-build-and-tests`（`xcode-27` 跑 `ChogumiKit` / `ChogumiNetRoute` 单测与 iOS Simulator 构建）。草稿 PR 不触发 CI；私有仓库仅在非草稿 PR 与手动 `workflow_dispatch` 上运行（跳过 `main` 的 push 自动全量以节省 macOS 分钟数），公开仓库合入 `main` 后自动补跑包含 Release 构建的全量检查。

合并门槛：

- 本地（Mac）跑过 `./tools/ci/check.sh`、`xcodebuild build`（Debug 与 Release）、`swift test --package-path Packages/ChogumiKit` 与 `swift test --package-path Packages/ChogumiNetRoute`（改动 Go ECH 核心时同时跑 `cd Packages/ChogumiNetRoute/go && go test ./...`），在要合的那个提交上全绿，PR 正文写清楚在哪个提交、跑了什么。
- 开 PR 后等待 GitHub Actions CI 与审查 bot（`chatgpt-codex-connector[bot]`）完成评审；每条意见逐条核实，成立的在同一个 PR 里修复并重新验证后再合。
- **负责人指出的可见缺陷必须连带清查全部兄弟模块：** 负责人指出任一界面、交互或工程问题后，提交前必须立即排查全部兄弟页面、同类桥接容器与共享组件是否存在同类缺陷并一并修齐，并将根因与约束记入 [LESSONS.md](../../LESSONS.md)。
- 只改文档、`docs/`、`AGENTS.md`、`LESSONS.md`、issue 模板这类不触发编译的文件，不需要跑本地构建。
- 外部贡献者的 PR 须在 GitHub Actions 全绿并完成评审后合入，署名保留（详见 [CONTRIBUTING.md](../../CONTRIBUTING.md)）。

### 攒批

- 改动攒成一个 PR 再开，不一个小问题一个 PR；一个 PR 可以收几件相关的小事，正文逐件写为什么、改了什么、怎么验证。
- 准备合并前落后 main 的分支先 `git merge origin/main`（不 rebase、不 force-push 已推过的分支），在合并后的结果上重新跑本地检查。

### PR 正文

标题是一句中文：做了什么、关键点。正文按模板（`.github/PULL_REQUEST_TEMPLATE.md`，还没有的话先写清这四块）：

- **为什么**：要解决的问题或要达到的效果。
- **改了什么**：关键点；改了共享模块（`ChogumiModel` / `ChogumiData` / `ChogumiNetwork` / `ChogumiUI`）时列出每个调用方为什么仍然成立；
  改了哪些文档（没改的写为什么不用改——「文档跟着改动走」）。
- **怎么验证**：跑了什么、在哪个提交上；回归测试贴它在改动前代码上失败的那一行；改界面附模拟器截图或录屏；
  没跑的逐项写「没跑」（本地构建、测试、模拟器人工检查、真机、真实接口）。
- **没做什么**：这次有意留下的、需要后续处理的。

**文档跟着改动走。** 改动涉及的功能、设置、架构，在同一个 PR 里更新 `docs/` 对应的段落。PR 正文「改了什么」列出改了哪些文档；
没改的写明为什么（例如只是内部重构、文档里没写到这一层）。

合并：squash，删分支；审过之后又推了提交就重新审，合并时核对 head sha 是审过的那个。

## 分发

还没有苹果开发者账号，App 不能签名发给设备、也上不了 TestFlight。早期分发计划：

1. 模拟器上验证功能正常（Mac 本地跑，`xcodebuild ... -destination 'platform=iOS Simulator,...'`）。
2. 在干净、已提交的工作区运行正式打包脚本 [tools/release/formal_release.py](../../tools/release/formal_release.py)（单测见 [tools/release/test_formal_release.py](../../tools/release/test_formal_release.py)，已纳入 [tools/ci/check.sh](../../tools/ci/check.sh)；不要为了「能发」去绕开苹果的签名机制）：
   - 正式归档从已记录的 Git 提交导出源码。使用 `--source-repository <owner/repo>` 指定 iOS 公开源码仓库。`--release-repository <owner/repo>` 默认沿用源码仓库，可为更新附件指定独立仓库。开发包两项默认留空，应用内更新入口显示未配置。正式发布默认要求通过环境变量 `CHOGUMI_OAUTH_CLIENT_ID` 与 `CHOGUMI_OAUTH_CLIENT_SECRET` 注入 bgm.tv OAuth 凭据（脚本写入 `0600` 临时 `.xcconfig` 经 `-xcconfig` 传给 `xcodebuild`，不进命令行参数与日志、归档后即删，并在 `Chogumi.app/Info.plist` 核对凭据与 `chogumi://oauth/callback` 回调地址，同时禁止小组件扩展包含任何 OAuth 键）；仅在无凭据本地试打仅 Access Token 包时显式传入 `--allow-empty-oauth`（脚本核对归档凭据必须为空）。
   - `--network-channel` 取 `full`、`proxy` 或 `system`，分别启用完整路由、仅应用内代理或仅系统网络。脚本将渠道传给 SwiftPM 并核对主程序是否包含 Go ECH 核心。IPA 内含 iOS 隐私说明和 GPL 许可，含 Go 核心时校验 Go 许可。
   - 默认归档至 `build/release/chogumi-<versionName>-<versionCode>/`（也可通过 `--output-dir <目录>` 指定输出目录），内部固定调用 `xcodebuild archive`（`Release` 配置、`generic/platform=iOS`、`CODE_SIGNING_ALLOWED=NO`、`CODE_SIGNING_REQUIRED=NO`、`CODE_SIGN_IDENTITY=""`）与非点号独立路径 `-derivedDataPath /tmp/chogumi-release-pkg-dd`（避免点号目录导致丢失 `Metadata.appintents/extract.actionsdata`，也避免与验证目录锁冲突；严禁用未剥离符号的 `xcodebuild build` 替代 `archive`）。
   - 归档后自动核验 `Chogumi.app/Info.plist` 版本号（`CFBundleShortVersionString` 与正整数 `CFBundleVersion`）、主程序符号已剥离且 `dSYMs/Chogumi.app.dSYM` 完整、`Metadata.appintents/extract.actionsdata` 非空，以及 `PlugIns/ChogumiWidgetsExtension.appex` 存在且未链接 Go ECH 符号。
   - 校验通过后原子产出确定性 `Payload/Chogumi.app` 结构的 `Chogumi-<versionName>-Release-unsigned.ipa`、与客户端检查更新契约对齐的 `release.json`（含 `versionName`、整型 `versionCode` 与唯一 `.ipa` 的 `sha256` 映射表）及 `Chogumi-<versionName>-Release-unsigned.ipa.sha256` 校验文件。
3. 也可通过 GitHub Actions [`.github/workflows/release.yml`](../../.github/workflows/release.yml)（在公开仓库推送 `v<versionName>` 标签，或手动触发 `workflow_dispatch`）在 `xcode-27` runner 上读取仓库 Secrets 中的 `CHOGUMI_OAUTH_CLIENT_ID` / `CHOGUMI_OAUTH_CLIENT_SECRET` 并调用 `tools/release/formal_release.py` 自动构建未签名 IPA、校验契约并创建草稿 GitHub Release（标签发版强制要求 OAuth Secrets 就绪；草稿经负责人设备验收后再手动对外发布，脚本与 CI 均不直接发正式版）。
4. 拿到开发者账号后，这一节改成走 TestFlight，旧的「附 IPA」流程留作记录。

正式发布只有一条管线，签名密钥与账号凭证不写进仓库、不打印到终端——这一条和安卓版共通，拿到账号后照搬安卓仓库
`docs/dev/guide.md` §4.5 的管线思路（受控配置、CI 里不读密码）重新搭一套。

## 复盘

**合并之前，先把这个 PR 里的错记下来。** 返修的、审阅查出且成立的，以及负责人验收指出的全部问题，在合并之前、同一个 PR 里记进
[LESSONS.md](../../LESSONS.md) 与对应文档（单独一个提交，PR 正文「改了什么」列出来）；若问题由负责人指出，须在提交前同步清查全部兄弟模块是否带有同类缺陷；凡敲定新设计/交互标准或收到负责人纠偏，同步更新本地 `.memories/` 对应专项文件及 `INDEX.md` / `MEMORY.md`（不进仓库）。不是每次改动都记，合并前记一次；
同一类错不能每审一次出一次。

每批合入之后找三种事：

1. **返修的**：同一处第二次改。
2. **不该合的**：合入后才发现违反规范、推翻了写下的决定、带进了死代码或第二份实现。
3. **验证太糙的**：没跑的写成跑了、红的那一行没贴、推断当成了实测。

每找到一件在 [LESSONS.md](../../LESSONS.md)「在看的」记一条，格式在那个文件开头。同一条在 3 个不同日子出现过，搬进
[代码规范](../code-standards.md) 或这份文件（标「转正」与日期），LESSONS.md 里只留一行指过去。
