<div align="center">

# Chogumi iOS

**好看、流畅的 [Bangumi](https://bgm.tv) 原生 iOS 客户端**  
*原生 Swift + SwiftUI，面向 iOS 26 与 Liquid Glass 设计*

<p align="center">
  <img src="https://img.shields.io/badge/iOS-26.0%2B-111111?style=for-the-badge&logo=apple&logoColor=white" alt="iOS 26.0 起">
  <a href="https://github.com/TouhouGO/Chogumi"><img src="https://img.shields.io/badge/Android%20%E7%89%88-Chogumi-3ddc84?style=for-the-badge&logo=android&logoColor=white" alt="Android 版 Chogumi"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/%E5%BC%80%E6%BA%90-GPL--3.0-orange?style=for-the-badge" alt="GPL-3.0"></a>
</p>

</div>

<br>

### 关于「点格子」进度的重要说明

> [!IMPORTANT]
> **Chogumi 的单集进度系统以「看到此处」为核心逻辑，安装前请务必知悉：**
>
> 1. **默认向前顺推**：在章节键帽中**点下某一集，默认会将该集以及此前的所有单集一并标记为「看过」**（跨度较大时会先预览并确认，防止误触）。
> 2. **不提供单集细分状态**：客户端**不保留网页原版对单个剧集分别标记「想看」「抛弃」等细分状态的操作**（网页端已标过的状态只做展示，客户端内无法单独修改）。

> [!CAUTION]
> **适用建议**：**如果你的日常习惯高度依赖对单个剧集分别标记不同状态，请勿使用本客户端**，以免打乱你的标记习惯。

---

### 核心体验与设计特点

- **自由排布的探索舞台**：探索页不靠算法「猜你喜欢」，而是把版面交给你自己排。内置 7 种竖版封面媒体库模块样式（海报行、双列海报、双列大卡、三列格、斜瀑宽卡、叠层方卡、榜单策展卡）与 5 种分类入口，支持原生零按钮拖拽整理与增删。
- **打通全站路由的多维筛选**：关键词搜索、分类浏览、排行榜与标签页彻底贯通。**题材 × 年代区间 × 制作公司 × 用户标签 × 排序方式**通过抽屉式手风琴摘要矩阵任意叠加，拼出的任何组合都能**一键固定为探索页自定义模块**。
- **物理键帽手感与每周放送天际线**：章节进度采用实体键帽质感与级联触感反馈；每日放送以高密度七日排期轴呈现今日与一周在追节目，点开即跟进。
- **系列脉络与作品数据透视**：同系列正传、续作与剧场版横向贯通；作品页内置 12 维度评分与讨论走势透视、全量章节、单集讨论、角色与制作人员、社区长评及目录管理，并配有统一 BBCode 编辑器与 7 族 Bangumi 表情面板。
- **专注模式与内容过滤**：一键收起整个社区标签（超展开、好友动态、小组与通知小红点），并可独立隐藏他人评分、全站排名与封面角标（保留自己的打分与短评）；完整支持小组屏蔽、官方绝交名单与账号级 NSFW 开关。
- **个人主页、故事式「我的生涯」与桌面小组件**：个人主页采用硬件背板式沉浸视觉，可进入 16 章节故事式全屏生涯回顾并导出分享卡；配套主屏与锁屏交互式「待看」「放送」「继续看」小组件，桌面上直接勾选下一话。
- **系统通知、直连 ECH 与应用内代理**：支持社区未读提醒与本机排程的开播提醒（全部默认关闭，按需开启）；内置设备级直连 ECH 与原生 fail-closed HTTP / SOCKS5 应用内代理，附四站真实端点连接诊断与脱敏报告复制。

---

### 获取与分发

目前暂时没有苹果开发者账号，早期通过 GitHub Release 提供未签名 IPA 供自签工具安装（支持 iOS 26.0 及以上的 iPhone）；取得开发者账号后再考虑 TestFlight 与 App Store。

<details>
<summary><b>关于账户安全与网页会话的说明</b></summary>

<br>

Chogumi iOS 的模块排布、图表统计与系列脉络均在设备本地整理呈现。绝大部分读写走 bgm.tv 官方接口，少数因接口限制依赖网页会话的操作（如移除收藏、取消收藏角色/人物、解除好友、绝交、修改个人资料、删除动态、加入/退出小组、站内短信及发帖/回复人机验证）需配合网页会话完成。

</details>

---

### 本地构建与测试

默认无需任何 OAuth 凭据即可编译和运行全部测试（默认构建使用 Access Token 登录）。如需在 Debug 构建中调试账号密码与浏览器 OAuth 登录，可复制 `Config/OAuthApp.local.xcconfig.example` 为 Git 忽略的 `Config/OAuthApp.local.xcconfig`，填入 `OAUTH_CLIENT_ID` 与 `OAUTH_CLIENT_SECRET`（回调地址固定为 `chogumi://oauth/callback`）。

```bash
# 静态架构、UI 契约门禁与打包脚本单测
./tools/ci/check.sh

# iOS 模拟器构建（含主 App 与小组件扩展）
xcodebuild -scheme Chogumi -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build

# 本地 Swift Package 与 Go ECH 核心单元测试
swift test --package-path Packages/ChogumiKit
swift test --package-path Packages/ChogumiNetRoute
(cd Packages/ChogumiNetRoute/go && go test ./...)
```

正式无签名 IPA 归档与分发渠道配置见 [分发流程](docs/dev/workflow.md#分发)。

---

## 工程结构

<details>
<summary><b>展开查看模块与目录说明</b></summary>

- `Chogumi.xcodeproj`：iOS App 与小组件扩展工程（`Chogumi` + `ChogumiWidgetsExtension`），仅支持 iPhone，最低 iOS 26.0，Swift 6 严格并发、告警当错误；`ChogumiNetRoute` 仅链接至主 `Chogumi` 目标，绝不接入 `ChogumiWidgetsExtension`。
- `Config/`：默认留空的 OAuth 与公开仓库构建配置、`chogumi://oauth/callback` 回调定义，以及仅供 Debug 导入的本机 OAuth 模板。
- `.github/`：GitHub Actions 持续集成与发版流水线（`ci.yml`、`release.yml`）以及 PR / Issue 模板。
- `tools/`：静态架构与 UI 契约门禁（`tools/guards/`，涵盖 UI 令牌、共享原语、进度/搜索、探索、作品统计、阅读器、社区、个人主页、生涯故事、侧栏与消息、设置、版本更新、首次打开介绍、BBCode 与排版、并发、小组件隔离、转场、登录流及网络路由守卫，经 `tools/ci/check.sh` 统一执行）、`tools/netroute/build_ech_xcframework.sh`（构建三切片 `ChogumiECHCore.xcframework`）与 `tools/release/formal_release.py`（未签名正式 IPA 归档与契约校验）。
- `Chogumi/`：App 壳层与全部业务页面（`App/` 运行时装配容器、认证/WebKit 桥接、系统通知与小组件协调器；`Navigation/` 单源路由器与目标注册表；`Shell/` 原生底栏、个人侧栏、搜索坞与版本更新面板；`Features/` 下含 `Auth/`（含 `ProductIntro/` 首次打开产品介绍与原墙登录）、`Today/`、`Explore/`、`Progress/`、`Search/`、`Calendar/`、`SubjectDetail/`、`Mono/`、`Reader/`、`Community/`、`Profile/`、`Career/Story/`、`Messages/`、`Settings/` 及 `Shared/`）。
- `ChogumiWidgets/`：WidgetKit 小组件扩展（仅依赖 `ChogumiModel` 与 `ChogumiUI`，零网络、零数据库、零 `ChogumiNetRoute` 依赖；含「待看」「放送」「继续看」三类小组件）。
- `Packages/ChogumiKit`：本地 Swift Package，拆分 `ChogumiModel`、`ChogumiNetwork`、`ChogumiData` 与 `ChogumiUI` 四层核心模块及完整单元测试。
- `Packages/ChogumiNetRoute`：独立单向解耦网络线路包（仅依赖 `ChogumiModel` 与 `ChogumiNetwork`），内含纯标准库 Go 1.26 ECH 核心（`go/`）、三切片静态库 `ChogumiECHCore.xcframework`、原生 fail-closed 代理与连接诊断引擎。

以下能力后续如规划将各自另起模块接入，当前不设占位代码：TMDB、播放器、漫画阅读器、epub 阅读器。

</details>

---

### 关于名字

Bangumi 番组计划在 2008 年起步时，开发代号叫做 **Chobits**；2009 年才正式定名为「Bangumi 番组计划」（[Bangumi 编年史](https://bgm.tv/about)）。**Chogumi** 这个名字是对前世今生的致敬。

---

<p align="center">
  <a href="PRIVACY.md">隐私说明</a> ｜ <a href="CONTRIBUTING.md">参与贡献</a> ｜ <a href="SECURITY.md">安全问题</a> ｜ <a href="LICENSE">GPL-3.0 许可</a>
</p>

<p align="center">
  <sub>数据来自 <a href="https://bgm.tv">Bangumi 番组计划</a> 与 <a href="https://github.com/bangumi-data/bangumi-data">bangumi-data</a>；以 <a href="LICENSE">GPL-3.0</a> 开源</sub>
</p>
