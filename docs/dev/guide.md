# 开发须知

本文记录仓库结构中各底层模块的唯一职责，以及已验证的服务端特性与数据层约束。工程规则与 Red Lines 见 [代码规范](../code-standards.md)，流程与发布见 [流程](workflow.md)。

## 0. 工程结构与改什么去哪里

### 目录总览

- `Chogumi.xcodeproj`：iOS App 与小组件扩展工程（`Chogumi` + `ChogumiWidgetsExtension`），主应用与小组件从项目继承 iPhone、iPad 设备支持，主应用在 iPad 上支持四个方向，最低 iOS 26.0，Swift 6 严格并发、告警当错误；`ChogumiNetRoute` 仅链接至主 `Chogumi` 目标，绝不接入 `ChogumiWidgetsExtension`。
- `Config/`：默认留空的 OAuth 与公开仓库构建配置、`chogumi://oauth/callback` 回调定义，以及仅供 Debug 导入的本机 OAuth 模板。
- `.github/`：GitHub Actions 持续集成与发版流水线（`ci.yml`、`release.yml`）以及 PR / Issue 模板。
- `tools/`：静态架构与 UI 契约门禁（`tools/guards/`，经 `tools/ci/check.sh` 统一执行）、`tools/netroute/build_ech_xcframework.sh`（构建三切片 `ChogumiECHCore.xcframework`）与 `tools/release/formal_release.py`（未签名正式 IPA 归档与契约校验）。
- `Chogumi/`：App 壳层与全部业务页面（`App/` 运行时装配容器、认证/WebKit 桥接、系统通知与小组件协调器；`Navigation/` 单源路由器与目标注册表；`Shell/` 原生底栏、个人侧栏、搜索坞与版本更新面板；`Features/` 下含 `Auth/`（含 `ProductIntro/` 首次打开产品介绍与原墙登录）、`Today/`、`Explore/`、`Progress/`、`Search/`、`Calendar/`、`SubjectDetail/`、`Mono/`、`Reader/`、`Community/`、`Profile/`、`Career/Story/`、`Messages/`、`Settings/` 及 `Shared/`）。
- `ChogumiWidgets/`：WidgetKit 小组件扩展（仅依赖 `ChogumiModel` 与 `ChogumiUI`，零网络、零数据库、零 `ChogumiNetRoute` 依赖；含「待看」「放送」「继续看」三类小组件）。
- `Packages/ChogumiKit`：本地 Swift Package，拆分 `ChogumiModel`、`ChogumiNetwork`、`ChogumiData` 与 `ChogumiUI` 四层核心模块及完整单元测试。
- `Packages/ChogumiNetRoute`：独立单向解耦网络线路包（仅依赖 `ChogumiModel` 与 `ChogumiNetwork`），内含纯标准库 Go 1.26 ECH 核心（`go/`）、三切片静态库 `ChogumiECHCore.xcframework`、原生 fail-closed 代理与连接诊断引擎。

以下能力后续如规划将各自另起模块接入，当前不设占位代码：TMDB、播放器、漫画阅读器、epub 阅读器。

### 模块职责清单

| 模块 | 文件 | 唯一职责 |
|---|---|---|
| `ChogumiModel` | `Failure.swift` | 领域失败枚举 `Failure`、`OAuthError`、`RejectReason` 及 `mayHaveReachedServer` / `isServerError` 判定 |
| `ChogumiModel` | `Outcome.swift` / `Load.swift` | 一次性操作结果 `Outcome` 与 SWR 加载流状态 `Load`（保留已就绪内容与隐藏失败探测） |
| `ChogumiModel` | `AppClock.swift` / `BangumiSite.swift` | 墙钟协议、`Asia/Shanghai` 业务日历口径（含严格 `YYYY-MM-DD` 解析）与站点域名常量 |
| `ChogumiModel` | `SessionModels.swift` / `UserModels.swift` | 无凭据账户身份 `AccountSession`、`SignedInAccount`、`SessionState`、`WebSessionStatus`、`viewerId`，以及用户资料 `UserBo`、好友/绝交集合、`ProfileChange`、`NsfwPreference`、举报目标 `ReportTarget` / `UserModeration` 与日志详情 `BlogDetailsBo` |
| `ChogumiModel` | `TimelineModels.swift` | 时间线查询 `TimelineMode` / `TimelineQuery`、分类 `TimelineCategory`、结构化目标与贴贴归属 `TimelineReactionTarget`、`TimelineItemBo` 与 `reactionsShownOf` |
| `ChogumiModel` | `PagingModels.swift` | 分页结果 `PagedResult`、界面分页状态 `PagedList` 与跨度游标 `PagedCursor` |
| `ChogumiModel` | `SubjectModels.swift` / `ExplicitAdultTag.swift` | 条目领域模型、年月解析、数值缩写及明确成人标签判断 |
| `ChogumiModel` | `SubjectDetailModels.swift` | 关联关系归类与权重分组、系列、阵容提取、网页评分拆分与统计卡片计算（争议度、收藏速度、一生时间线） |
| `ChogumiModel` | `CommentAndCommunityModels.swift` / `CommunityModels.swift` | 评论楼层与状态、贴贴替换、评论区能力规则（`CommentBox` / `TopicType`）、小组与置顶（`pinnedFirst`）、社区帖子流与静音/加入过滤、`TopicFloor` 热度与楼层阅读视图 `FloorReading` 及编辑器草稿模型 |
| `ChogumiModel` | `MonoModels.swift` / `IndexModels.swift` / `PmAndNoticeModels.swift` | 角色/人物作品排序与筛选选项（`sortByRating` / `monoWorkFilterOptions` / `characterVoiceActors`）、目录详情自建收藏门控（`canToggleCollection`）与分类/排序及最小编辑重排 DP（`indexReorderOf`）、日历日期/私信会话/通知类型语义映射（`noticeKindOf`）与后台未读快照 `UnreadSnapshot` |
| `ChogumiModel` | `HomeProgressModels.swift` | 首页进度条目、好友收藏动态与 7 天窗口聚合纯函数 |
| `ChogumiModel` | `CollectionModels.swift` | 收藏枚举 `CollectionType`、`UserCollectionBo`、`CollectionModify.changedFrom` 与按类型唯一规格表 `subjectTypeSpec` |
| `ChogumiModel` | `EpisodeModels.swift` / `EpisodeTracking.swift` | 章节与逐集状态模型、正片进度锚点、分段网格、EP 按钮状态、进度标尺已播集数推断（`gaugeAiredCount` / `gaugeAiredUnwatchedCount`，兼容无单集播出日的已上线剧集）与 `/p1/home` 72 集完整性判定 |
| `ChogumiModel` | `CalendarModels.swift` | UTC+4 放送日口径、`AiringMinute`、`weeklyBroadcastStart` 与每日放送整周/追更分组纯函数 |
| `ChogumiModel` | `SearchDimension.swift` / `SearchTheme.swift` | 五类内容维度词典、选择题材词库与 `resolveTagInput` 语义落位 |
| `ChogumiModel` | `SearchModels.swift` / `SearchForm.swift` | 统一检索条件 `SearchCriteria`、三路路由判定、`presetKey`、纯函数搜索表单状态机与筛选建议 |
| `ChogumiModel` | `ExploreModels.swift` / `ExploreCatalogs.swift` | 探索页货架编排模型、公司名录与五类 135 项预设方案 |
| `ChogumiModel` | `SmileyCatalog.swift` / `BBCodeModels.swift` / `BBCodeParser.swift` / `InAppRoute.swift` | 全 7 家族表情映射、旧站治愈式 BBCode 语法树解析/摘要/字面保护/编辑器辅助/楼层引用反查与强类型站内路由 |
| `ChogumiModel` | `PreferencesModels.swift` / `AppUpdateModels.swift` / `ProgressFilteringAndSorting.swift` / `CareerStatisticsModels.swift` / `CareerStatisticsCalculator.swift` | 偏好与 `appFeatures` 功能可见性、应用内更新领域模型与纯函数（`AppRelease` / `UpdateCheckInterval` / `ManualUpdateCheck` / `UpdateDownloadState` / `updateOfferOf` / `updateCheckDue` / CRLF 安全 `releaseNotesTextOf`）、进度排序/拼音比较/标签筛选/单调倒计时时钟、生涯统计与观影节奏/阵容计算及统计模块自定义布局 |
| `ChogumiNetwork` | `NetworkConstants.swift` | 超时、每域名并发上限、只读重试参数、接口 UA、网页固定 UA 与 `bangumi-data` 源地址 |
| `ChogumiNetwork` | `HTTPTransport.swift` / `NetworkRouting.swift` | `URLSessionHTTPTransport` 传输封装（禁共享缓存、禁自动 Cookie、支持关闭重定向跟踪）与统一网络扩展槽（`NetworkSessionConfiguring`、`HTTPTransportWrapping`、`NetworkTransportConfiguration`、`NetworkTransportFactory` / `SystemNetworkTransportFactory`） |
| `ChogumiNetwork` | `FailureMapping.swift` | 异常 / HTTP 状态码 / P1 错误码 / OAuth 错误体 / `CollectionNotCollectedError` 到 `Failure` 的唯一映射 |
| `ChogumiNetwork` | `APIClient.swift` | 开放接口客户端：按请求显式绑定 `Authorization`、只读瞬断重试与 `api.bgm.tv` 401 单飞刷新 |
| `ChogumiNetwork` | `AuthAPI.swift` / `UserAPI.swift` / `PrivacyAPI.swift` / `TimelineAPI.swift` / `WebLoginAPI.swift` / `UserAndTimelineWireModels.swift` | OAuth 授权换码刷新、用户资料/分页/日志/好友/绝交/举报接口、`/p1/privacy` NSFW 偏好读写、`/p1/timeline` 读写贴贴回复接口与网页账号密码登录 |
| `ChogumiNetwork` | `SubjectAPI.swift` / `NextAPI.swift` / `SearchWireModels.swift` / `SubjectAndHomeWireModels.swift` | `/v0/subjects`（含制作人员）、`/v0/episodes`、`/v0/search/subjects`、`/p1/home`、`/p1/me/friends/subject-collections`、`/p1/calendar`、`/p1/subjects/*`（关联/角色/推荐/吐槽/讨论/评论/目录/收藏者）、`/p1/episodes/*` 及 `/p1/channels/{type}/tags` |
| `ChogumiNetwork` | `CollectionAPI.swift` / `CollectionWireModels.swift` / `BangumiDataAPI.swift` | 用户收藏读写与逐集状态接口（含 PATCH 404 类型化信号）及 `bangumi-data` ETag/304 客户端 |
| `ChogumiNetwork` | `CommunityAPI.swift` / `MonoAPI.swift` / `IndexAPI.swift` / `CommunityMonoIndexAndNoticeWireModels.swift` / `PmPageParsers.swift` | 小组与超展开多态 DTO/接口、角色/人物接口、目录读写与收录接口、通知与话题/评论读写接口（`NextAPI`）、网页私信收件箱/会话/拒绝解析与 HTML → BBCode 还原（`U+2060` 字面转义） |
| `ChogumiNetwork` | `BgmWeb.swift` / `WebHTMLParser.swift` / `WebSessionAPI.swift` / `WebPageAPI.swift` / `ReleaseEndpoints.swift` / `ReleaseAPI.swift` | 网页操作路径与通知/评论直链、反向站内路由与目录收录链接解析、BBCode 图片/表情/封面画质 URL 归一、单层 HTML 实体解码、`CHOBITS_UID` / `formhash` / 确认表单 / 小组加入退出链接 / 话题评论 `ReplyForm`（遇 Turnstile 拒绝）解析、网页会话（含回帖/发信/未读/全读）、透视页图表抓取，以及零凭据 GitHub Release 清单/说明查询与 64 KB 分块 `.ipa` 下载客户端 |
| `ChogumiData` | `CookieCipher.swift` | 使用系统钥匙串 256-bit AES-GCM 密钥加解密网页 Cookie |
| `ChogumiData` | `TokenStore.swift` / `DefaultTokenRefresher.swift` / `AuthRepository.swift` | 凭据隔离、一次性 OAuth `state`、401 单飞刷新与账号密码/浏览器回调/Token 登录及登出编排 |
| `ChogumiData` | `WebSessionRepository.swift` | 网页会话验证、失配作废、只读本机凭据/网页会话就绪快照（`localStatus` / `readLocalAuthDiagnosticSnapshot`，零清理副作用）与站内操作补偿 |
| `ChogumiData` | `OutcomeHelpers.swift` | 异常收口 `outcomeOf` / `storageOutcomeOf` 与 `onWebIfServerError` / `onWebIfUnconfirmed` 容灾 |
| `ChogumiData` | `PageFetching.swift` / `Pager.swift` | `fetchAllPages` 并发取全与列表分页状态机 `Pager`（含 8 槽 LRU 缓存 `show`） |
| `ChogumiData` | `CacheTTL.swift` / `CachedNetwork.swift` | 新鲜度判定与拉取式 `cachedNetworkStream` / `settled()` |
| `ChogumiData` | `SharedFetch.swift` / `WriteFence.swift` / `LRUCache.swift` / `LocalProgressHolds.swift` | 并发去重、账号级读写代数围栏、有界 LRU 缓存与条目级进度写保护 |
| `ChogumiData` | `SubjectSnapshot.swift` / `SubjectAndHomeMappers.swift` / `UserAndTimelineMappers.swift` / `SearchRequestMapper.swift` / `NsfwFilter.swift` | 条目部分/详情快照合并、详情/社区/首页/用户/时间线 DTO 领域映射、三路请求参数映射、本地年份闰年范围及 `NsfwPreferenceRepository` / `NsfwPreferenceSynchronizer` |
| `ChogumiData` | `CacheDatabase.swift` / `CacheDatabase+SearchAndExplore.swift` / `CacheDatabase+CollectionsAndCalendar.swift` / `CacheDatabase+SubjectAndHome.swift` / `CacheDatabase+Users.swift` / `CacheDatabase+CommunityAndDrafts.swift` / `CacheDatabase+EvictionAndStats.swift` | 原生 SQLite3 WAL 缓存库（支持 `SAVEPOINT` 可重入事务与 `isExcludedFromBackup`），覆盖条目、搜索、标签、探索、收藏、章节、逐集状态、放送表、详情子模块、首页进度、用户完整资料、屏蔽/置顶小组、草稿、统计自定义布局持久化与分块缓存淘汰 |
| `ChogumiData` | `PreferencesRepository.swift` / `AppUpdates.swift` / `StatsLayoutRepository.swift` / `CacheEviction.swift` / `LocalCacheJanitor.swift` / `LocalCareerStatistics.swift` / `OtherUserCollectionsCache.swift` | 物理隔离的应用偏好与 `CommunityFeatureGate`、应用内更新状态机与 `.part` 流式 `CryptoKit.SHA256` 校验协调器 `AppUpdates`、统计透视自定义布局仓库、本地缓存淘汰策略与启动清理器、本人生涯统计与他人公开收藏 3 槽内存 LRU 缓存 |
| `ChogumiData` | `CollectionMarkCoordinator.swift` / `EpTapCoordinator.swift` | 全应用唯一的海报长按 4 秒可撤销标记协调器与逐集/书籍 1.5 秒连点合并乐观提交协调器 |
| `ChogumiData` | `CommunityMonoIndexAndNoticeMappers.swift` / `ReplyFallback.swift` / `GroupMuteRepository.swift` / `DraftRepository.swift` / `GroupRepository.swift` / `CommunityRepository.swift` | 社区/小组/话题/角色人物/目录/通知/私信 DTO 领域映射、5xx 回帖基线查重与网页补偿、屏蔽/置顶小组与账号隔离暂存草稿、小组详情与网页加入退出及「我加入的小组」实时 4 路 k-way 归并 |
| 公共聊天室 | 在「设置 → 评分与社区」开启「显示 Dollars」后，从 `PersonalSidebarView` 的快捷入口打开 `DollarsScreen`。`DollarsViewModel` 管前台轮询与发送确认，`DollarsRepository` 绑定发起账号并协调网页与可选的组件服务，`DollarsHistory` 合并消息。`DollarsLine` 按可见消息分组，`RoomBubble` 排版，`RoomActions` 处理气泡操作，`RoomReactions` 复用贴贴名单。`RoomReader` 和 `DollarsTrail` 管理提及、引用定位和逐级返回，`DollarsNotes` 保存账号内的编辑、发件箱与阅读状态。只和短信共用 `ChatBubble`、`ChatComposerRow` 和表情面板 |
| `ChogumiData` | `TopicRepository.swift` / `CommentRepository.swift` / `MonoRepository.swift` / `IndexRepository.swift` / `NotificationRepository.swift` / `PmRepository.swift` | 话题与对象评论区读写及 5xx 网页回退、角色/人物详情与 8 槽作品/64 槽头像 LRU 缓存及 5xx 网页取消收藏、目录 CRUD/失败回滚重排/4 路反查及 5xx 网页取消收藏、社区通知与网页未读短信双源代数同步及网页站内私信仓库 |
| `ChogumiData` | `AccountMe.swift` / `SocialListStorage.swift` / `FriendsRepository.swift` / `BlocklistRepository.swift` / `BlockedUsersFilter.swift` / `UserRepository.swift` / `TimelineRepository.swift` | `/v0/me` 共享读取与网页时区缓存、好友与绝交名单本地持久化/刷新/`WriteFence`/动态列表过滤、用户资料与社交写操作及个人资料修改、纯内存时间线分页与写操作仓库 |
| `ChogumiData` | `SubjectRepository.swift` / `SubjectCommunityRepository.swift` / `HomeRepository.swift` | 作品详情完整域（SWR 子模块缓存、双路关联、系列追踪、评分透视与阵容缓存）、条目社区无落库读写及首页进度四表原子落库与长篇截断回填 |
| `ChogumiData` | `SubjectEpisodesRepository.swift` / `CollectionStore.swift` / `WatchStateStore.swift` / `ProgressOrchestrator.swift` | 章节缓存、个人收藏读写与网页取消收藏、v0 全量逐集状态同步与账本核对及按条目串行的状态式批量进度编排 |
| `ChogumiData` | `CalendarRepository.swift` / `AiringTimeRepository.swift` | `/p1/calendar` 全量缓存与边界 NSFW 过滤、`bangumi-data` 6h TTL / 15m 失败退避刷新 |
| `ChogumiData` | `SearchRepository.swift` / `TagCatalogRepository.swift` / `ExploreLayoutRepository.swift` | 三路搜索与浏览仓库、5,000 条标签目录缓存与探索页自定义货架存储 |
| `ChogumiData` | `ImageCacheRepository.swift` | 两级图片缓存仓库（64 MiB 内存字节 LRU + 250 MiB `Library/Caches/ChogumiImages` 排除备份 SHA-256 磁盘 LRU、`SharedFetch` 单飞去重、`https://api.bgm.tv` 请求附带开放接口 UA；`api.bgm.tv` 可变头像/别名地址跳过磁盘并按 10 分钟内存 TTL 过期，普通响应有限 `Cache-Control: max-age` 在内存与磁盘两级持久化过期时刻并跨重启生效、`no-store`/`no-cache`/`max-age=0` 跳过缓存，支持同步内存命中与候选列表回退加载） |
| `ChogumiUI` | `FailureMessage.swift` / `SearchDisplayText.swift` / `ProgressDisplayText.swift` / `SubjectDetailDisplayText.swift` / `CommunityDisplayText.swift` / `PreferencesAndStatsDisplayText.swift` / `SettingsPresentation.swift` / `UpdateSettingsPresentation.swift` | `Failure` 提示文案、搜索/探索、进度/放送、作品详情/关联/统计/首页分区、社区/目录/私信、偏好/排序/表情家族、设置套件单色线框图标与统一分组卡片/内缩分割线修饰原语（`ChogumiSettingsLeadingIcon` / `.chogumiSettingsListChrome()` / `.chogumiSettingsCardSection()` / `.chogumiSettingsSeparatorLeading()`）及应用内更新设置行/进度/四阶段面板投影的唯一文案与纯展示映射 |
| `ChogumiUI` | `DesignTokens.swift` / `ChogumiButtons.swift` / `TextAndDateFormatting.swift` / `TabularMetaRow.swift` / `TransitionPolicy.swift` / `AppTime.swift` | 集中式主题调色板 `ChogumiThemePalette` / `ChogumiColors`、Dynamic Type 字阶（含独立 `reactionCount`）与三级操作字阶、`ChogumiSpacing` 4pt 间距、`ChogumiControlMetrics` 控件度量、4pt 连续同心圆角、分角色动效 Token 与单源页面过渡策略 `ChogumiTransitionPolicy`、自适应流式折行 `ChogumiFlowLayout`、原生比例/争议度标尺、可折叠文本块 `CollapsibleTextBlock`、肖像双色纹章与章节键帽色彩表、共享主/次操作胶囊按钮（`ChogumiPrimaryButton` / `ChogumiSecondaryButton`）、禁中点 `MetaText`、同列定宽对齐元信息行 `ChogumiTabularMetaRow`、中西文/补零表格日期（`formatTabularPastDate`）/无逗号集数与相对天数格式化及单源前台时钟 `AppTime`（UTC+8 业务日与 UTC+4 放送日） |
| `ChogumiUI` | `CoverBadge.swift` / `WheelCapsulePicker.swift` / `WheelPagerStage.swift` / `ProgressActionPill.swift` / `TodaySectionPresentation.swift` / `ProgressPresentation.swift` / `SearchPresentation.swift` / `CalendarPresentation.swift` / `MonoPresentation.swift` / `SubjectDetailPresentation.swift` / `CommentFloorPresentation.swift` / `ReaderPresentation.swift` / `TimelinePresentation.swift` / `InboxAndMessagesPresentation.swift` | 全应用统一封面四角叠层 `ChogumiCoverBadgeOverlay`（光学暗玻璃标签 `ChogumiCoverTagBadge`、22pt 五态语义收藏圆标 `ChogumiCoverCollectionOrb`、编译期 `AppFeatures` 强门控评分 `ChogumiCoverScoreBadge` 与计数角标 `ChogumiCountBadge` / `ChogumiCoverUnwatchedBadge` / 带外溢角标圆形工具栏钮 `ChogumiBadgedOrbButton`）、横向液态玻璃连续 `Animatable` 滚筒选择器 `WheelCapsulePicker`（支持定宽三槽轨道、外部 1:1 跟手进度注入与中槽复点 `onReselectCurrent`）、共享滚轮翻页舞台与复点回顶刷新决策 `ChogumiRootTabRetapPolicy` / `ChogumiRootTabRetapTracker`、四态进度推进胶囊 `ProgressActionPill`、好友叠压头像簇 `StackedAvatarCluster`、两行贴贴表情网格几何 `ReactionGridLayout`、统一楼层投影 `CommentFloorHeaderPresentation` 与按楼层 `sourceAnchorID` 锚定绝交二次确认 `ModerationBlockConfirm`、避让右侧滚动条并与滚动/快拖互斥的长按原语 `ChogumiScrollSafeLongPressPolicy` / `ChogumiScrollGuardedLongPressRecognizer` / `.chogumiScrollSafeLongPress` 及楼层子交互防穿透门控 `ChogumiFloorTouchGate`、只读短信底部提示栏 `ChogumiPmReadOnlyNoticeBar` 与气泡宽度封顶布局 `PmBubbleMaxWidthLayout`、动态范围策略 `TimelineFeedScope` 与动态详情完整内容投影 `TimelineDetailContentPresentation`，以及今日/进度/搜索（含 `SearchFilterBentoPresentation` 与题材置顶抽屉顺序 `orderedDrawers` 及 `resolveExplorePinState`）/每日放送/角色人物/作品详情（含单胶囊收藏拇指坞 `SubjectThumbDockPresentation`）/阅读目录（含 `IndexDetailsPresentation.showsCollectControl`）业务页面的纯状态投影与展示模型 |
| `ChogumiUI` | `PageStateViews.swift` / `SectionLoadAndNotices.swift` / `LoginGate.swift` | 整页状态机 `PageState<T>` / `ServerOutageReason` / `resolvePageState` / `resolvePageFailure`、垂直居中安全视口舞台 `PageStateScrollStage` 与 `PageStatusView` / `SemanticStatusBadge`、`Load<T>` 区块态映射与 `SectionLoadView`、45° 斜纹微缩线框空态 `EmptyWireframeView`、单通道失败提示中心 `FailureNoticeCenter` + `FailureNoticeHost`（含 `chogumiNoticeBottomInset` 底部避让）、编译期受控登录门 `LoginGate` / `GatedAction` 与克制引导 `SignInPrompt` |
| `ChogumiUI` | `MediaProtocols.swift` / `CachedAsyncImage.swift` / `DecodedRawDataImage.swift` / `ImageViewerPresentation.swift` / `SubjectPoster.swift` / `ImmersiveHeroScaffold.swift` / `EpisodeProgressGauge.swift` | 零网络依赖媒体/路由/全局看图环境协议、跨平台 `ImageIO` 离主线程静态/GIF 解码 `CachedAsyncImage` 与内存字节图解码 `DecodedRawDataImage`、全屏看图请求工厂/物理阈值/魔数导出格式 `ImageViewerPresentation`、单连续圆角封面 `SubjectPoster` + 不透明短评长按预览卡 `SubjectCollectionCommentPreviewCard` / `.subjectPosterContextMenu` + 双色角色纹章 `CharacterPortraitCrest` + 下边缘氛围取色、防 `+60pt` 刷新漏色全幅沉浸头部 `ImmersiveHeroScaffold` 与 6 档等宽等距琥珀泛光集数进度尺 `EpisodeProgressGauge` |
| `ChogumiUI` | `ExpandingGlassPrimitives.swift` / `ChogumiFormTextField.swift` / `ProductIntroPresentation.swift` | 封面墙排布与中心聚拢错峰引擎 `CoverWallLayoutEngine`、单遍相位时钟与持续漂移及停靠键盘底缘重叠策略 `CoverWallClock` / `CoverWallMotionPolicy`（含 `keyboardBottomOverlap`）、整屏刚体进退滑动修饰器 `FullScreenCoverSlideModifier`、软键盘焦点交接重叠高度稳定器 `LoginKeyboardOverlapState`、固定焦点身份自适应高度滚动布局 `IntrinsicHeightScrollLayout`、渐进散焦修饰器、连续圆角展开液态玻璃操作簇 `ExpandingGlassActionCluster`、首次打开 6 页动态产品介绍纯策略/状态机/Core Text 字标飞点几何/关键帧/探索模板与叶序星图计算 `ProductIntroPresentation`，以及登录与网络代理表单共用的单实例原生 UIKit 文本输入原语 `ChogumiFormFieldConfiguration` / `ChogumiMaskedTextBuffer` / `ChogumiFormFocusGroup` / `ChogumiFormTextField`（底层 `UITextField.isSecureTextEntry` 永久关闭、密文经 `ChogumiMaskedTextBuffer` 应用内原地视觉掩码并阻断密文态拷贝/剪切/拖拽/写作工具与脱敏 VoiceOver、保护第三方输入法 `markedTextRange` 预编辑态、凭据与密文字段经 `suppressesPasswordAutoFill` 统一落至 `.oneTimeCode` 抑制 iOS 27.2+ 密码自动填充启发式挂载、经 `ChogumiFormTextFieldLayout.resolvedSize` 过滤竖直非有限提案与 `scheduleDeferredInputViewReload` 异步退栈重载、严禁 UIKit `isSecureTextEntry = true`、`.asciiCapable`、凭据 `textContentType`、重写 `textInputMode` 与同步查询 `UITextInputMode.activeInputModes` 避免输入法与安全候选流 XPC 死锁） |
| `ChogumiUI` | `TapChart.swift` | 绘图、点按/拖拽命中与 VoiceOver 共享唯一 `[ChartMark]` 几何的统计图原语（含宽度预算柱图、比例条、邻点中线切分折线图与 `@GestureState` 轴向锁） |
| `ChogumiUI` | `BBCodeView.swift` | 全节点 BBCode 与全 7 家族表情富文本渲染原语、列表外 SHA-256 稳定键 `[mask]` 揭示存储 `BBCodeMaskRevealStore`、同行混排文字与大小表情连续遮罩带（`MaskBackdropSlot` / `BBCodeMaskMetrics`）及同组 `maskIndex` 联动的 `[mask][img]` / `[mask][photo]` 剧透图片遮罩（未揭开前剔除 `visibleGalleryItems` 看图画廊）、折叠态显式换行预裁省略号 `segmentsForCollapsedPureText`、跟随正文可用栏宽的图片组 `BBCodeImageWidthMeasurementModifier` 与有界 LRU 图片宽高比缓存 `BBCodeImageAspectRatioCache` |
| `ChogumiNetRoute` | `NetworkRouteCapabilities.swift` / `NetRouteModels.swift` / `NetworkDiagnostics.swift` / `NetRouteStorage.swift` / `ProxyConfigurationBuilder.swift` / `DirectECHEngine.swift` / `RoutingHTTPTransport.swift` / `ConnectivityProber.swift` / `NetRouteController.swift` | 独立单向解耦网络线路包（仅主 App 链接、绝不接入 `ChogumiKit` 与 `ChogumiWidgetsExtension`）：分发渠道编译宏能力门控、路由模型与主机/端口清洗校验、分层故障归因与 7 结论连接诊断引擎 `diagnoseNetwork` 及签名级隔离脱敏报告 `formatDiagnosticReport`、非敏感 JSON 落盘与 `ThisDeviceOnly` 系统钥匙串代理凭据存储、fail-closed 原生 `Network.ProxyConfiguration` 构造与局域网地址分类、Go C-ABI 直连 ECH 桥接与取消转发、单请求路由锁定与逐跳重定向传输层、四站真实端点无复用探测与 `/v0/me` 只读令牌核对器 `DefaultNetRouteProber` 及设备级路由状态机 |
| `ChogumiNetRoute`（Go 核心） | `Packages/ChogumiNetRoute/go/ech/*` / `go/cabi/*` / `go/include/chogumi_ech.h` / `Frameworks/ChogumiECHCore.xcframework` | 零第三方运行时依赖的纯标准库 Go TLS 1.3 fail-closed ECH 核心（严格 `bgm.tv` / `*.bgm.tv` 主机白名单、零 DNS 污染内置边缘与占位 `ECHConfigList` 重试捕获、EWMA 错开竞速与 HTTP 403 `error code: 1034` 冷却轮换）及 `c-archive` 进程内 C-ABI 静态归档三切片 |
| `Chogumi`（App 壳） | `Config/Base.xcconfig` / `Config/Debug.xcconfig` / `Chogumi/Info.plist` | OAuth 及公开仓库默认留空、`chogumi://oauth/callback` 回调、局域网权限与 URL Scheme。Debug 可从本机配置导入 OAuth 凭据 |
| `Chogumi`（App 壳） | `Chogumi/App/OAuthConfigLoader.swift` / `WebAuthenticationBroker.swift` / `WebSessionBridge.swift` / `ChogumiUIBindings.swift` / `AppContainer.swift` / `ChogumiApp.swift` / `RootView.swift` | `Info.plist` OAuth 配置加载、`ASWebAuthenticationSession` 授权回调桥接（取消、关闭或回调校验失败时非取消作废挂起 OAuth `state`）、iOS 26 原生 `WebPage`/`WKWebsiteDataStore` 会话桥接（冷启动与运行期热同步 `ProxyConfiguration`、`WebViewDataStoreCustomizer` 扩展槽与账号离开清理）、`ImageDataProviding` / `MediaURLResolving` 壳层适配器、全应用单一运行时依赖装配容器（先引导 `NetRouteController` 再构造共享 `httpTransport` 与 `WebSessionBridge`，含偏好/当前用户资料/未读计数可观察运行态、海报快捷标记与逐集打卡后台失败单通道转发及登录/登出控制）以及根视图单源 `AppRouter` 与 `ChogumiUI` 环境注入 |
| `Chogumi`（导航与壳层） | `Chogumi/Navigation/AppRouter.swift` / `AppDestinationRegistry.swift` / `Chogumi/Shell/MainShellView.swift` / `SidebarContainerController.swift` / `NativeTabBarController.swift` / `PersonalSidebarView.swift` / `SearchOverlayShellView.swift` | App 壳层单源导航路由器 `AppRouter`（分标签返回栈含独立设置路由链、冷启动标签策略、进度预置筛选 `ProgressLaunchPreset`、专注模式过滤与设置栈迁移与搜索上下文）、顶层标签与二级目标注册表、主壳总协调视图、左边缘 28pt 触发双层 1:1 跟手侧滑容器、原生 `UITabBarController` + 单一常驻分离浮钮 `detachedActionTab` 封装、个人面板侧栏与底部拇指区 `.safeAreaBar` 搜索浮层 |
| `Chogumi`（共享业务面板） | `Chogumi/Features/Shared/CollectionEditSheet.swift` / `IndexCollectSheet.swift` / `CommentFloorView.swift` / `CommentModerationHost.swift` / `ChogumiImageViewerController.swift` / `SSOTFeatureHelpers.swift` | 跨页面复用的半屏收藏编辑与 10 星连续触控柱状评分弹窗（含标签选择与自定义输入、正片/书籍进度步进、吐槽、隐私开关、移除收藏确认）、与 `SubjectPoster` 解耦的标准海报收藏上下文菜单 `.subjectCollectionContextMenu`、联动 5 分钟 15 次编辑配额守卫的半屏目录收录与新建面板 `.indexCollectSheet`、全应用唯一评论/讨论/留言楼层与可视化两行 Bangumi 表情贴贴及长按举报/绝交浮层组件 `ChogumiCommentFloorView`、共享评论与用户审核宿主 `CommentModerationController` / `ModerationReportSheet` / `.commentModerationHost`、全应用唯一原生全屏图片查看器 `ChogumiImageViewerPresenter` / `ChogumiImageViewerViewController`（`UIPageViewController` + `UIScrollView` + `VisionKit` 实况文本/抠图 + 液态玻璃浮钮 + `PHAssetCreationRequest` 无损保存与系统分享），以及统一 `3:4` 海报徽标卡 `SubjectPosterBadgeCard`、贴贴协调器 `CommentReactionCoordinator`、回复草稿协调器 `CommentReplyDraftHelper` 与逐集写入双基线守卫 `EpisodeMutationReadiness` |
| `Chogumi`（登录与启动） | `Chogumi/Features/Auth/LaunchFlowCoordinatorView.swift` / `LoginScreen.swift` / `LoginCoverWallView.swift` / `CoverWallDataSource.swift` / `AuthFlowModel.swift` / `ProductIntro/*.swift` | 启动阶段与登录呈现协调宿主、首次游客冷启动 6 页动态产品介绍「一张封面的六次变身」（`ProductIntroModel` / `ProductIntroWordmarkDot` / `ProductIntroHero` / `ProductIntroStage`，无缝聚拢转接登录墙并在落墙停稳或登录成功后写入 `productIntroSeenVersion`）、斜向滚动新番封面墙登录页（浏览器授权 / 账号密码含 GIF 验证码 / Access Token 三路认证，顶栏按能力门控提供网络设置弹窗入口与不可达直连提示）与登录状态机 |
| `Chogumi`（今日） | `Chogumi/Features/Today/TodayScreen.swift` / `TodayViewModel.swift` / `TodayToWatchSectionView.swift` / `TodayScheduleTimelineView.swift` / `TodayContinueSectionView.swift` / `TodayShelvesView.swift` / `TodayToolbarViews.swift` / `TodaySkeletonView.swift` | 「今日」主标签页：置顶待看竖版卡片（顺序冻结防连点跳动）、连续横轴追更时间表、继续观看/阅读、也在进行与好友在看近 7 天聚合货架 |
| `Chogumi`（进度） | `Chogumi/Features/Progress/ProgressScreen.swift` / `ProgressViewModel.swift` / `EditorialProgressCardView.swift` / `ProgressPosterGridView.swift` / `ProgressSkeletonViews.swift` | 「进度」主标签页：顶栏媒介 Menu + 五态连续滑动滚轮胶囊（支持非左边缘全屏横向 1:1 跟手切换）+ 列表/三列网格与排序/用户标签筛选/「列表显示短评」菜单、编辑感列表卡片（6 档进度尺、`90×28pt` 主胶囊与底部可选安静 1 行短评摘录）与三列纯净网格（`42×24pt` `+1` 胶囊与长按原生短评预览卡） |
| `Chogumi`（搜索） | `Chogumi/Features/Search/SearchScreen.swift` / `SearchViewModel.swift` / `SearchTopControlBar.swift` / `SearchGlobalIdleStageView.swift` / `SearchGlobalResultsStageView.swift` / `SearchFilterSheetView.swift` / `CollectionSearchStageView.swift` / `SearchMetrics.swift` | 顶层全站搜索与个人进度检索控制台：全站空闲态（历史与精选组合）、三路分页检索（作品/角色/人物）与「筛选」抽屉式同心手风琴摘要矩阵 `.sheet`（`SearchFilterSheetView`）、以及本地收藏即时过滤与快捷推集 |
| `Chogumi`（每日放送） | `Chogumi/Features/Calendar/CalendarScreen.swift` / `CalendarViewModel.swift` / `CalendarDayStripView.swift` / `CalendarSectionsView.swift` | 「每日放送」独立二级页：UTC+4 `04:00` 切日吸顶 7 日条、置顶「我在追」分组卡与带实时「现在 HH:mm」指针线的全天时刻轴 |
| `Chogumi`（作品详情与单集讨论） | `Chogumi/Features/SubjectDetail/SubjectDetailScreen.swift` / `SubjectDetailViewModel.swift` / `SubjectDetailNavigation.swift` / `SubjectHeroAndSynopsisView.swift` / `SubjectLuminousEpisodesRailView.swift` / `SubjectOverviewRailsView.swift` / `SubjectInfoAndTagsSheet.swift` / `SubjectCommunitySectionView.swift` / `EpisodeDiscussionSheet.swift` / `EpisodeDiscussionScreen.swift` / `SubjectEpisodesScreen.swift` / `SubjectPeopleScreen.swift` / `SubjectRelationsScreen.swift` / `SubjectStatsScreen.swift` / `SubjectSecondaryCommunityScreens.swift` | 沉浸式渐进模糊溶底全幅海报作品详情页（首帧零白闪调色板缓存、底部液态玻璃拇指操作坞、横向发光章节轨、圆形角色轨、关联与系列轨、无框线滑轨社区摘要与吐槽流）、单集楼层讨论独立二级页，以及全量章节、角色制作、关联作品、数据透视（自定义模块与交互 `TapChart`）和长评/讨论版/目录二级纵深页 |
| `Chogumi`（角色与人物） | `Chogumi/Features/Mono/MonoScreen.swift` / `MonoViewModel.swift` / `MonoHeroStageView.swift` / `MonoWorksAndCastsView.swift` / `MonoSecondaryViewsAndSheets.swift` | 角色与人物统一详情页：单一圆形肖像氛围舞台、单枚克制 CV 胶囊与多声优半屏清单 `MonoVoiceActorsSheet`、底部拇指收藏胶囊、关联角色/人物横轨、横向 `3:4` 出演/参与作品封面轨与全量筛选半屏、人物 `58×58pt` 正圆代表角色横轨与双端配音半屏、社区收录目录及复用 `ChogumiCommentFloorView` 的吐槽留言流 |
| `Chogumi`（生涯故事） | `Chogumi/Features/Career/Story/CareerStoryScreen.swift` / `CareerStoryViewModel.swift` / `CareerStoryTheme.swift` / `CareerStoryPrimitives.swift` / `CareerStoryCover.swift` / `CareerStoryShareCard.swift` / `CareerStoryChapter.swift` / `Chapters/*.swift`（16 章） | 全屏故事式「我的生涯」回顾播放器（`fullScreenCover` 挂载）：6 内容域切换、16 个独立视觉艺术章节、左右跟手平面视差转场、0.22s 长按暂停、下滑关闭、`CareerStoryCover` 3:4 竖版封面策略（方/横封模糊垫底）、离屏 `1080×1920` 分享卡片渲染与他人模式降级 |
| `Chogumi`（设置与网络） | `Chogumi/Features/Settings/SettingsScreen.swift` / `SettingsUpdateView.swift` / `SettingsNetworkView.swift` / `SettingsAboutView.swift` / `Chogumi/Shell/AppUpdateSheet.swift` 等 | 独立全屏应用设置套件（外观、首页与进度、评分与社区、内容过滤、系统通知与放送提醒、设备级「网络」路由与四站连接诊断/只读登录态核对/脱敏报告复制页 `SettingsNetworkView`、应用内版本检查与预发布通道页 `SettingsUpdateView`、全局四阶段 SHA-256 校验与原生分享导入面板 `AppUpdateSheet` 及条件含 Go Standard Library `BSD-3-Clause` 署名的关于页 `SettingsAboutView`） |

## 1. 服务端与数据层规则

### 1.1 分页游标与一次取全

- `Pager` 切回已访问的条件时，保留原始页和下一页游标，按当前屏蔽名单重新执行 `present`。`refresh(keepItems: true)` 复用 `reload`，新首屏成功前始终保留可编辑的旧快照，续页请求排在刷新之后。
- bgm.tv 分页接口在服务端先按 `limit / offset` 切数据库结果集，再跳过注销账号、不可见条目或 NSFW 内容；单页不足 `limit` 甚至整页为空，都不代表已经到达末页。
- 下一页 `offset` 一律由 `PagedCursor.nextOffset` 按 `responseLimit > 0 ? responseLimit : requestedLimit` 与过滤前 `total` 计算；仅当 `total <= 0` 时退化为空页终止。
- 一次取全（`fetchAllPages`）在第一页拿到 `total > 0` 后并发拉取其余所有页（支持并发上限控制）；若相邻两页非空数据完全相同，说明翻页未前进，立即抛出 `Failure.badResponse`。

### 1.2 凭据隔离、排除备份与 Cookie 加密

- 令牌快照（`FileTokenStorageBackend`、`chogumi_tokens.json`）、缓存数据库（`CacheDatabase`、`chogumi_cache.sqlite`）与图片磁盘缓存（`ImageCacheRepository`、`Library/Caches/ChogumiImages`）均独立于系统偏好存放，并在落盘时设置 `isExcludedFromBackup = true`。
- 网页会话 Cookie 的权限高于单一 OAuth 作用域，写盘前通过 `KeychainCookieCipher` 的 256-bit AES-GCM 密钥加密，密文存入令牌快照；密钥优先存于系统钥匙串，仅在运行环境缺少钥匙串签名权限（`errSecMissingEntitlement` / `-34018`，如未签名模拟器或侧载包）且配置 `fallbackKeyURL` 时回退至 `ChogumiAuth/chogumi_webcookie.key`（`0o600` 权限、排除云备份、iOS 首次解锁后可访问）；其他钥匙串异常、密钥失效或密文损坏仅丢失网页会话并提示重新用账号密码登录，不清空 OAuth 登录态。

### 1.3 多身份显式挂令牌与 401 刷新边界

- `URLSessionHTTPTransport` 禁用系统自动 Cookie 与共享 `URLCache`；`APIClient` 在构造每次请求时清空并仅按 `APIRequest.accessToken` 显式写入 `Authorization`，防止并发换号期间旧请求串用新账号凭据。
- `TokenStore.withSessionToken` 在请求前后校验 `AccountSession`（含 `generation`、`userId` 与 `username`）；中途登出或换号时抛出 `SessionChangedError`（映射为 `Failure.sessionChanged`），舍弃过时结果。
- 仅 `https://api.bgm.tv` 返回 HTTP 401 且请求曾携带令牌时触发 `DefaultTokenRefresher`；`https://next.bgm.tv`（p1）的 401 不触发 OAuth 刷新。刷新器串行去重，只有 OAuth 端点返回 400 / 401 且错误明确为 `invalid_grant`（含新站 Fastify `INVALID_REFRESH_TOKEN`）时才清理会话；应用凭据或回调配置错误、限流等其他 4xx 保留凭据并由原请求抛回具体失败（途中换号则转为 `.sessionChanged`）；断网、超时与 5xx 保留登录。
- OAuth 授权（`GET/POST https://next.bgm.tv/oauth/authorize`）、换码与刷新（`POST https://next.bgm.tv/oauth/access_token`）统一走新站同源端点：上游 `bangumi/server-private` 的 `next.bgm.tv/oauth/authorize` 会忽略请求携带的 `scope` 参数，签发令牌的实际权限完全由开发者后台 `bgm.tv/dev/app` 上为该 OAuth 应用勾选的 scope（`chii_oauth_clients.scope`）决定；应用需在后台启用 `collection`、`indices`、`topic`、`relationship`、`notify`、`user` 6 组读写权限（共 12 项，不需要 `read:wiki` / `write:wiki`），`AuthAPI.authorizeURL` 仍保留 12 项逗号分隔 `scope` 参数以便兼容，旧站 `bgm.tv/oauth/authorize` 拒绝带 `scope` 参数。个人 Access Token 页面暂未开放细粒度 scope 勾选，因此完整 `/p1` 权限需通过 OAuth 授权登录获取。新站令牌有效期 14 天（`expires_in` 1,209,600 秒），刷新沿用 `chii_oauth_refresh_tokens` 表的 `refresh.scope`（令牌到期后的线上续期仍属未实测推断）。
- `POST https://next.bgm.tv/oauth/access_token` 错误体采用 Fastify JSON 格式（`error` 为 HTTP 状态短语，机器码在 `code` 字段，如 `INVALID_AUTHORIZATION_CODE`、`INVALID_REFRESH_TOKEN`、`INVALID_CLIENT_ID`、`INVALID_CLIENT_SECRET`、`APP_NONEXISTENCE`、`REDIRECT_URI_MISMATCH` 等），由 `FailureMapper` 按 `code` 优先于 `error` 经 `OAuthError.of` 统一归类；`authorization_code` 换码返回整型 `user_id`、`refresh_token` 省略 `user_id`（`TokenResponseDTO` 兼容字符串/整型/缺省，`TokenStore.refreshSession` 在未返回新 `refresh_token` 时保留既有刷新令牌）；授权确认表单支持空 `action`、`?client_id=...` 纯查询串相对 `action` 与 `#fragment` 路径校验，且仅提交首个未禁用 `submit` 按钮。
- 三种登录方式在提交会话前验证候选令牌；密码方式同时准备网页 Cookie。按发起时的会话世代原子替换整份令牌快照。验证失败或中途取消时保留旧会话。长期会话订阅在读盘失败后继续等待恢复，刷新令牌撤回引发的注销也经同一 `TokenStore` 送达界面。
- 浏览器 OAuth 回调经 `AuthAPI.parseOAuthCallbackURL` 剥离查询串与片段后核对 `redirectURI`，再由 `AuthRepository` 在 `loginLock` 与 `oauthStateLock` 下先恢复本机会话并原子核对消费 `state`（`OAuthStateMatch` 区分 `.matched` / `.mismatch` / `.noPending`）：有待处理授权但不匹配时保留真 `state`，无待处理授权或会话世代已变更时安静忽略，本机核对写盘失败报 `.storage`，匹配的 `?error=...` 经 `oauthCallbackFailure` 分类并按 `PendingLoginFailure` 交付登录页。

### 1.4 只读瞬断重试与业务错误码

- 仅当 `APIRequest.isReadOnly` 为真（无网页操作标记的 `GET` 或 `/v0/search/subjects` 只读 `POST`）且错误属于 `.timeout` 或 `.interrupted` 时，按指数退避加抖动最多重试 2 次；HTTP 4xx / 5xx、`.offline` 与非只读写请求不重试。
- `FailureMapper` 优先识别 p1 的 `CAPTCHA_ERROR`、`NOT_JOIN_PRIVATE_GROUP_ERROR`，以及 403 缺权限与账号限制：`/p1/*` 返回 `code: "NOT_ALLOWED"` 且 `message` 匹配 `you don't have permission to <read|write>:<domain>` 或 `/v0/*` 返回 `description: "insufficient token scope"` 归为 `.rejected(.tokenScopeMissing)`（网页回退 `keptFromWeb` 原样透传）；`PATCH /p1/privacy` 明确返回 `code: "NOT_ALLOWED"` 且 `message == "you don't have permission to set nsfw subject preference"` 归为 `.rejected(.nsfwSettingNotAllowed)`；普通业务拒绝（如关帖、禁言）与未知 403 保留 `.http(status: 403)` 交由上层处理。

### 1.5 网页会话与 5xx 写容灾

- bgm.tv 服务端将网页登录 Cookie 与请求 `User-Agent` 绑定，`WebLoginAPI` 的密码与验证码仅提交旧站 `https://bgm.tv`（`/login`、`/signup/captcha`、`/FollowTheRabbit`），向 `https://next.bgm.tv/oauth/authorize` 授权时经 `ScopedLoginCookies` 仅携带域与路径匹配的 `chii_auth`，授权页的临时 `csrf-secret` 只用于当次授权表单提交，绝不回写旧站持久 `WebSession`；`WebSessionAPI` 使用无版本号的固定 `NetworkConstants.webUserAgent` 与不跟随跳转的传输通道，并在发送前强校验目标地址及 `Referer` 均属于 `https://bgm.tv`。
- 开放接口稳定 5xx 的非幂等动作经 `Outcome.onWebIfServerError` 走网页会话补偿（超时不触发）；幂等覆盖写可用 `Outcome.onWebIfUnconfirmed`。执行前先访问 `/settings/privacy` 验证 `CHOBITS_UID` 与当前会话一致并提取 `formhash`，不一致即作废网页会话并抛出 `.rejected(.webLoginRequired)`。

### 1.6 SWR 缓存与 SQLite 升降级策略

- `cachedNetworkStream` 采用按需拉取序列：`settled()` 在取到第一拍有效缓存后立即退出，即使缓存已过期也不额外触发后台网络请求；完整订阅时按 `CacheTTL` 决定是否异步回写更新。
- 并发同键请求经 `SharedFetch` 合并，发起者退出时其余等待者重新竞争发起请求。底层操作自身抛出 `CancellationError` 时所有等待者直接收到取消结果；账号级读写通过 `WriteFence` 按写代数隔离，丢弃写操作期间在途的陈旧读结果。
- `CacheDatabase` 开启 WAL 并以 `PRAGMA user_version` 管理表结构；高版本降级打开时直接清理旧库并按当前目标版本重建。

### 1.7 搜索、分类与标签三路分流及目录缓存

- `SearchCriteria.searchSource` 按条件形状决定数据源，不以「搜 / 不搜」硬拆两条孤立逻辑：
  - 纯分类 / 标签浏览（空关键词，且无多年度范围与排他型混合筛选）走 `GET /p1/subjects`（支持 `trends` 热度排序，且不受 `offset` 1,000 上限限制）；仅传单一 `tags`、无类型与维度约束时处于标签浏览形态，`SearchSort.collects` 显示为「标注数」。
  - 含关键词、多年度范围或 `rank / collects` 复合筛选走 `POST /p1/search/subjects`（`offset` 上限 1,000）。
  - 含有效检索条件且按日期 `.date` 排序走 `POST /v0/search/subjects`（同样受 `offset` 上限 1,000 约束；时间范围起止日按公历闰年规则补足两位月日与四位年份）。
- 固定探索页模块的匹配键 `SearchCriteria.presetKey()` 归一化条目类型、关键词、各维度 `metaTag` 排序、标签列表排序及年份时间（有意忽略 `sort`），保证同名同条件以不同排序打开时仍能命中同一枚已固定货架。
- `SearchRepository` 对第 0 页结果优先复现 SQLite TTL 缓存（30 分钟）并支持 SWR `firstPage` 流式刷新；单页过滤 NSFW 后有效条目不足 5 条时通过 `loadSparse` 继续向后拉取补足首屏密度，防止过早停翻。人物搜索接口合同无 `filter.nsfw`，由仓库层在游标推进后按响应 `nsfw` 字段本地过滤并触发稀疏补页；近期搜索历史绑定会话归属，换号或登出时自动清库。
- `SubjectSnapshot` 将写库语义拆分为仅覆写基础字段的部分快照（`detail: false`，搜索与榜单写入）与完整详情快照（`detail: true`），避免列表浅数据抹掉本地已有简介、`infobox`、标签与收藏统计，并在同一批落库前对重复 `subject.id` 顺序折叠。
- `TagCatalogRepository` 匿名拉取各条目类型 `/p1/channels/{type}/tags`（每页 100 条、最多 5,000 条、并发度 2）。`tag_catalog_meta` 将最近成功刷新时间（`refreshed_at_ms`）与失败重试退避截止时刻（`retry_after_ms`）独立存储：任意刷新失败（空库或过期快照重刷）均写回/续期 5 分钟退避（`now + 5m`），避免故障期间反复打满分页；已有旧快照时保留旧快照并返回成功，空库失败则返回失败，成功替换快照时清零退避。前缀/子串建议查询使用 `LIKE ... ESCAPE '\'` 转义通配符，且始终结合 `ExplicitAdultTag` 过滤显式成人词条。

### 1.8 收藏改写、逐集进度与条目级写保护

- `CollectionMarkCoordinator` 按提交序号清理在途状态。传输层取消时在同一条目锁内按原会话回读，回读失败则撤下乐观状态并保留本地记录。
- 收藏与逐集分页必须包含数组 `data` 和非负整数 `total`。任一页结构异常时返回 `.badResponse`，不替换该分区。过滤后的合法空页仍按 `total` 推进。
- 收藏差量与字段约束：
  - `CollectionModify.changedFrom` 对已有收藏仅保留实际变动的字段，防止改状态在时间线重发未改动的旧吐槽；新建收藏时剔除为 `0` 的 `epStatus` / `volStatus`，避免服务端多发「读到 0 话 0 卷」动态。
  - `PATCH /v0/users/-/collections/{subject_id}` 的 `ep_status` 与 `vol_status` 仅对书籍条目合法（非书籍条目服务端返回 400）；`CollectionStore.updateCollection` 按 `EpisodeTracking.tracksCounts` 自动剥离（本地尚无条目元数据时先向服务端解析条目类型，不默认按非书籍丢弃书籍进度），并在剥离后无字段时跳过空 PATCH。
  - 仅在 `modify.type != nil` 且 `PATCH` 返回 404（`CollectionNotCollectedError`）时回退 `POST` 创建收藏；其余 4xx 与未传 `type` 的 404 原样失败。
  - 网页移除收藏经 `WebSessionRepository.perform` 打开 `/subject/{id}/remove?gh=`，回读 `getCollection` 确认 404 后才删除本账号的收藏与逐集缓存。
- 逐集状态与批量进度写入：
  - 条目级 `ep_status` 是已看记录条数而非「看到第几集」，所有当前集 / 下一集 / 已播未看判定一律经 `EpisodeTracking` 从逐集状态与正片列表推导；合法的 `sort = 0.0` 与空进度 `.empty` 严格分离，集号格式化经 `formatEpisodeSort` 保留 `12.5` 等分集小数。对整季上线但未录入逐集 `airdate`（或仅录入首集多年以前首播日）的剧集，首页「待看」8 槽继续使用保守的 `airedUnwatchedCount`（仅计明确 `airdate <= today`）避免旧剧刷屏，而进度卡片与「今日」继续行进度尺统一经 `EpisodeTracking.gaugeAiredCount` / `gaugeAiredUnwatchedCount` 结合条目开播日 `subject.date` 与周播跨度推断已播集数，确保已上线未看集数稳定呈现琥珀积压态。
  - 逐集刷新走 `GET /v0/users/-/collections/{subject_id}/episodes` 全量分页（返回显式 `type = 0` 且不受 `/p1/home` 72 集窗口截断）；章节列表走 `GET /v0/episodes?subject_id=...`，零集条目以 `episodes_meta` 标记确认空集。
  - `ProgressOrchestrator.markWatchedUpTo` 按条目加可重入串行锁，仅对状态需要变化的正片按固定顺序（看过 → 无记录 → 想看 → 抛弃）分状态各发一次批量 `PATCH`（遵守每用户 5 分钟 10 次限流；批量 404 不回退创建收藏），本地写穿仅 upsert 变化的正片行（不删 SP/OP/ED）并在同事务同步 `ep_status`。
  - 所有服务端来源的收藏与逐集落库均经 `LocalProgressHolds` 跳过正写或 `beginRead()` 之后本地改写过的条目，防止在途读回覆盖最新进度。

### 1.9 每日放送与 `bangumi-data` 放送时刻

- 放送日按 UTC+4 切日（北京时间 04:00 / 日本时间 05:00），深夜番 `0:00–3:59` 归入前一天 `24:00–27:59`（`AiringMinute`），与 bgm.tv 放送表及章节 `airdate` 归日口径一致。
- `CalendarRepository` 对 `GET /p1/calendar` 校验星期键必须属于 `1...7`（非法直接按 `.badResponse` 失败），缓存存全量（含 `nsfw` 兜底标记）并在输出边界按 `NsfwControlling` 实时过滤；同时安全合并 `P1SlimSubjectDTO.interest`（不覆盖 `detailsLoaded == true` 的完整收藏行）。
- `AiringTimeRepository` 拉取 GitHub 上游 `bangumi-data` 原始 JSON（匿名、`If-None-Match` / 304、忽略 `text/plain` 直接按 JSON 解码），6 小时成功 TTL、15 分钟失败退避，仅认 `R/.../P7D` 每周周期；同一 `subjectId` 重复录入时保留 `begin` 更晚的修正记录。

### 1.10 作品详情子模块、关联双路合并、透视页统计与条目社区

- 子模块缓存（`subject_sections`）按 `(subject_id, section, viewer_id)` 分区存储，游客（`viewerId = 0`）与登录账号严格隔离；正文未变时保留原 `updated_at_ms`、仅推进 `fetched_at_ms`，模型关键字段（如 `SubjectRelationBo.score`、`RelatedCharacterBo.role`）缺失时按解码失败触发重拉。
- `GET /p1/subjects/{id}/relations` 的 `offprint=false`（非单行本）与 `offprint=true`（仅单行本，关系 1003）严格互斥：`SubjectRepository.getRelations` 并行拉取两路且任一路失败即整体失败（不静默缺组），合并时非单行本优先按 `id` 去重，缓存存全量并在输出边界按 `NsfwControlling` 过滤；关系语义由 `relationKindOf(relationId:relatedType:)` 按被描述方分表判定，不依赖服务端中文名。
- `SubjectRepository.getRecs` 将推荐条目合并进 `subjects` 表、子模块缓存仅存 id 列表并在输出边界过滤 NSFW；`getSeries` 沿前传与续集方向并行追踪同类型作品（每方向最多 8 步、环路重叠仅留前部）。
- 网页「透视」页（`/subject/{id}/stats`）不带 OAuth 令牌，冷缓存页服务端现算期间会连续返回 502：`WebPageAPI.getSubjectStatsCharts` 遇 5xx 按固定间隔重试（默认 5 秒、最多 20 次），并用括号配对扫描提取内嵌 `CHART_SETS = {...}` JSON；争议度（总体标准差）仅在总票数 ≥ 100 时展示，各人群维度均分仅在单组票数 ≥ 20 时展示。
- `SubjectCommunityRepository`（吐槽、讨论版、评论、目录、谁在看、单集讨论）只走网络与内存不落库：被删楼层（`CommentState.deleted`，原始状态 `1 / 2 / 5 / 6 / 7`）强制将正文置空，防止泄露原始内容；`GET /p1/subjects/{id}/collects` 严格受服务端 `offset <= 500` 上限约束，超界置 `nextOffset = nil`。服务端 HTML 转义文本统一经 `WebHTMLParser.unescapeHTMLEntities` 严格单层解码。

### 1.11 首页进度、空数组保底与长篇截断回填

- `/p1/home` 响应体较大且耗时高，`HomeRepository.getHomeProgress` 采用缓存优先（`CacheTTL.homeProgressMillis` = 10 分钟），请求时仅反序列化 `progress` 区块；未登录请求传 `accessToken: nil` 完全省略 `Authorization` 头（带空令牌会返回 401）。
- 服务端首页各区块独立 `.catch()`，单块异常会以 HTTP 200 返回空数组且无失败标志：`commitHomeSnapshot` 在单事务内合并条目快照（保留 `eps` / `volumes`）、写入完整收藏（`detailsLoaded = true`）与窗口逐集状态，且仅在 `progress` 非空时替换 `home_progress` 的非受保护行并更新 `home_progress_meta`；三张用户进度表均经 `LocalProgressHolds` 跳过读取在途本地改写过的条目（不复活已移出条目、不覆盖新窗口、不删除新加入条目），空数组时既保留本地缓存也在刷新结果中继续返回已保留的缓存列表。
- `/p1/home` 的 `eps[]` 在条目超 72 集时被截断为 73 元素窗口：`HomeRepository` 绝不向界面发射截断窗口，通过 `EpisodeTracking.isEpisodeListComplete` 识别截断条目并经 `WatchStateStore.refreshEpisodeHistory` 有界并发（4 路）回填全量章节与逐集状态；自动刷新对本地章节新鲜、正片齐备且 `watchedRows == epStatus` 的长篇跳过重拉，下拉强制刷新（`refresh: true`）一律重新分页核对。
- `HomeRepository.getFriendsSubjectCollections` 不落库、仅登录可读，批量合并条目快照入 `subjects` 表，展示聚合经 `aggregateFriendsActivities` 按 7 天窗口按作品合并好友并去重。

### 1.12 用户资料、好友/绝交名单、个人设置与 NSFW 偏好同步

- **用户资料双源合并与完整缓存**：`UserRepository.getMe` / `getUser` 以 v0（`/v0/me` 或 `/v0/users/{username}`）为必需真源，并行增强 p1 完整资料（`/p1/users/{username}`）、真实目录计数（`/p1/users/{username}/indexes` 与 `collections/indexes` 各 `limit=1` 的 `total`）与真实好友数（`/p1/users/{username}/friends?limit=1` 的 `total`）；不使用 p1 `stats.index` 与滞后 1 小时的 `stats.friend` / `isFriend` 缓存。增强项失败不阻断主页展示。本地 `users` 表按 `(viewer_id, id)` 持久化全部基础与扩展统计字段并记录 `profile_complete`（仅当 p1 与各项计数全部成功时为真）；未完整降级写入的记录绝不作为新鲜完整资料短路后续读取或 `settled()`，个人资料编辑页仍只经 `getEditableProfile()` 实时直读 p1。
- **社交写操作 5xx 网页回退**：
  - `DELETE /p1/friends/{username}` 在服务端 5xx 时改由网页会话请求 `/disconnect/{uid}?gh={formhash}`，并经 `FriendsRepository.confirmWrite` 回读自己的好友列表验证目标已不在列；
  - `PUT / DELETE /p1/blocklist/{username}` 在服务端 5xx 时改由网页会话提交 `/settings/privacy` 绝交表单或点击对应 `ignore_reset={uid}` 链接，并回读 `/p1/blocklist` 验证终态后落盘更新 `BlocklistRepository`。
- **绝交与好友名单存储**：两份名单按账号独立存于 `ChogumiAuth/`（排除系统备份）并受 `WriteFence` 保护，避免写前陈旧读取覆盖写后最新名单。`BlocklistRepository.current()` 首次读取限时等待 `firstWaitMillis`（默认 3 秒），超时先发射 `.none` 而后台继续拉取并在落盘后补发；无缓存失败退避 1 分钟；`blockedUsers()` 以并发上限 6 经 `/user/{uid}` 公开跳转解析用户名再拉 p1 资料。
- **网页 `/settings` 串行现读现交**：NSFW 偏好修改仅在 `PATCH /p1/privacy` 明确返回 `.rejected(.nsfwSettingNotAllowed)` 时落盘 `canSetNsfwSubject = false`（缺权限 `.tokenScopeMissing` 与未知 403 不改动账号可修改性；5xx 或超时走幂等网页回退 `onWebIfUnconfirmed`，回读遇缺权限原样透传 `.tokenScopeMissing`）；个人资料四项修改（`ProfileChange`：昵称、签名、自我介绍、JPEG 头像）共用 `/settings` 表单，必须经 `WebSessionAPI` 串行门控逐次现读现交并回读服务端确认已落地；遇到不可判定控件（`<select multiple>`、带 `name` 的提交 `<button>`、未知 `<input>` 类型、目标被 `disabled`）立即中止返回 `.privacySettingUnavailable`，绝不误清其他设置。
- **NSFW 同步去重**：`NsfwPreferenceSynchronizer` 严格按 `session.isAuthenticated ? session.generation : nil` 去重触发 `/p1/privacy` 刷新，覆盖启动恢复、直接换号与同号重登，单次网络失败不中断长期观察。

### 1.13 时间线与动态绝交过滤

- **纯内存分页、`until` 游标与坏游标 500 恢复**：`TimelineRepository` 不建本地 SQLite 表，按 `(AccountSession, TimelineQuery)` 维护 `Pager` 与每页 `until` 游标（上一页最后一条动态 ID）。服务端过滤隐藏/删除动态后可能返回短页，因此仅以空页或 `next >= cursor` 判定末页。个人时间线（`/p1/users/{username}/timeline`）在窗口包含关联条目已删除的坏行时会稳定返回 HTTP 500（上游 `bangumi/server-private#1467`）：遇到 500 时先以 `limit=1` 探针并二分收缩 `limit` 抢救坏行前的正常条目；若紧邻游标即是坏行且 `until=1` 健康探针返回 200（排除全站 500 故障），则指数向下跨过坏行并有界二分收紧边界，防止翻页永久卡死。
- **绝交动态实时过滤**：全站（`.all`）与好友（`.friends`）时间线经 `BlockedUsersFilter` 在取页时并行等待首份绝交名单并在展示映射时过滤，原始条目保留在 `Pager` 内，绝交或取消绝交后当场重算；个人时间线（`.user`）为主动查看目标用户主页，不过滤也不等待绝交名单，且在切换查看其他用户时淘汰无订阅者的旧个人 feed。
- **写操作排队与回退**：`publish` / `reply` / `delete` / `react` 经 `TokenStore.queuedAuthenticatedOutcome` 按会话排队串行执行；`publish` / `reply` 收到 403 映射为 `.postingNotAllowed`；`delete` 仅允许删除本人已加载动态，开放接口 5xx 时扫描前 5 页网页个人时间线匹配 `a.tml_del` 并以 `ajax=1` 提交校验 `"status":"ok"`，成功后直接从本地各 feed 摘除而不回读带缓存的读端点；`react` 按 `TimelineReactionTarget` 分流说说（`/p1/timeline/{id}/like`）与单条带短评收藏（`/p1/subjects/-/collects/{collectId}/like`）。

### 1.14 社区帖子流、小组、屏蔽/置顶与编辑器草稿

- 小组发帖、发布动态与动态回复使用 `ReaderDraftPersistenceGate.restore` 区分读取失败与确实无稿。失败保留原稿，提示可重试。只有会话、目标与恢复代数仍一致且没有新编辑时才接受重试结果。
- **「我加入的小组新帖」实时 k 路归并**：服务端 `GET /p1/groups/-/topics?mode=joined` 的回复数、最后回复时间与加入名单均有长时缓存（最高 24h / 1h）；`CommunityRepository.getGroupFeed` 绝不调用 `mode=joined`，而是先经 `GroupRepository.getJoinedGroups` 拉取实时加入列表，再由 `mergeNewestGroupTopics` 以并发上限 4 按小组逐路取页并按最后回复时间倒序合成一页（单路失败保留 `nextOffset` 并记入 `failedRuns` 不拖垮整页；遇 `SessionChanged` 立即中止；全路失败无结果抛出首个失败；`GroupFeedCursor.seenKeys` 跨页保留已返回帖子的 `topic.key` 防止翻页途中顶帖在下一页重复出现）。超展开「小组」分类同样走可翻页的全站小组新帖流，其余分类一次取满上限 `200` 无下一页。
- **小组加入 / 退出与本机置顶/屏蔽**：开放接口无加入/退出端点，`GroupRepository.setJoined` 通过网页会话打开 `/group/{name}` 匹配 `/group/{name}/join|bye` 链接并跟随确认表单提交，随后回读 `GET /p1/groups/{name}` 验证 `membership.role >= 0` 是否匹配目标状态（不匹配或链接缺失返回 `.groupMembershipUnavailable`）。本机置顶名单（`pinned_groups`）与屏蔽小组名单（`muted_groups`）按账号存于 SQLite。
- **账号绑定草稿与暂存区**：`DraftRepository` 通过 `bind()` 捕获编辑起点的 `AccountSession` 生成 `DraftOwner`，话题回复草稿（`topic_reply_drafts`）与通用草稿（`post_drafts`，含按 `timelineReplyDraftKey(timelineId:postId:)` 隔离的动态回复）统一经 `draftLock` 与内存 `PendingPayload` 暂存区提供读己所写并严格写回原归属账号，空白内容自动删除；350ms 防抖、`ChogumiApp` 监听 `scenePhase != .active` 全局 `flushPending()`、未绑定早打字缓冲以及 `ownerGeneration` / `editingSession` 会话校验保证切后台、快退或切换账号时不丢字也不串号。

### 1.15 话题与对象评论区 5xx 回帖容灾

- 个别话题或评论区在开放接口通过 Turnstile 校验后的写入事务可能稳定返回 HTTP 500；`TopicRepository.reply` 与 `CommentRepository.reply` 共用 `replyWithWebFallback`：
  - 仅在账号本地存有网页会话时于发送前先读一遍楼层作基线；
  - 开放接口回 5xx 时先重读楼层查重——若基线外已出现本人同父楼同正文的新楼层（支持 HTML 实体解码与 `\r\n` 归一比对），直接返回该楼 ID 避免重复发帖；
  - 未写入则经 `WebSessionRepository.reply` 现读网页提取 `ReplyForm`（检测到 `.cf-turnstile` 或 `cf-turnstile-response` 立即拒绝不绕过验证），提交正文与楼中楼父级信息后再重读楼层确认新楼 ID，未确认归为 `.replyUnavailable`。
- 话题发言/评论区回复 403 映射为 `.postingNotAllowed`，话题编辑楼层 403 映射为 `.editNotAllowed`；被删楼层（`CommentState.deleted`）正文强制置空。

### 1.16 角色/人物与目录（含最小编辑重排）

- **角色与人物缓存及 5xx 取消收藏**：`MonoRepository` 进程内以 64 槽 LRU 缓存人物头像（允许缓存无图 `nil`），以 8 槽按 `(viewerId, type, id)` 隔离的 LRU 缓存全量出演/参与作品并在输出边界按 `NsfwControlling` 过滤（切换开关不重拉）；取消收藏遇服务端 5xx 时改由网页 `/{character|person}/{id}/erase_collect?gh={formhash}` 并回读详情确认 `isCollected == false`，否则返回 `.monoUncollectUnavailable`。
- **目录最小编辑重排、配额守卫、自建门控与 5xx 取消收藏**：`/p1/indexes/{id}` 在未收藏时可返回 `collectedAt = 0`，`P1IndexDTO.toDetailsBo` 按 `(collectedAt ?? 0) > 0` 判定 `isCollected`；与网页端一致，自建目录不允许收藏也不暴露取消收藏入口（`IndexDetailsBo.canToggleCollection == !isOwn`）。开放接口取消收藏目录（`DELETE /p1/collections/indexes/{id}` 与 `DELETE /v0/indices/{id}/collect`）在服务端恒返回 5xx，`IndexRepository.setCollected(indexId:collected: false)` 遇 5xx 自动经 `onWebIfServerError(reason: .indexUncollectUnavailable)` 改由网页会话请求 `BgmWeb.indexUncollectPath(id:formhash:)`（`/index/{id}/erase_collect?gh={formhash}`，`Referer: https://bgm.tv/index/{id}`），随后回读 `getIndex` 确认 `isCollected == false`，仍为已收藏则返回 `.rejected(.indexUncollectUnavailable)`。服务端单账号目录编辑频控为每 5 分钟 15 次（`indexEditsPerWindow` / `indexEditWindowMillis`）；`indexReorderOf` 以 $O(n^2)$ DP 保留最长递增有序子序列、在 `[0, 16_777_215]` 内以 1024 步长或区间中值填隙，生成改动条数最少的 `IndexOrderChange` 序列。`IndexRepository` 按账号维护 5 分钟滑动窗口编辑台账（含全部目录写操作与 HTTP 429 饱和感知），`reorderEntries` 在写入前先原子预留 `changes.count` 个额度，配额不足时直接返回 `.rejected(.indexEditQuotaExceeded)` 且不发出部分写入；中途遇非 429 失败时尽力将已写成的条目写回 `previous` 原值并原样返回失败。`membershipsOf` 以有界 4 路并发拉取个人全部目录及对应类别收录行反查收录归属。

### 1.17 社区通知、双源未读代数同步与网页站内私信

- **通知语义与双源未读**：`GET /p1/notify` 无论是否传 `unread` 参数，其返回的 `total` 均恒为当前账号全部未读通知数（`chiiUsers.user_new_notify`）；`NoticeKind` 严格按站点链接表映射（`3/4` 为条目讨论、`7/8` 为日志、`16` 未定义）。未读私信读取网页顶栏 `/json/notify` 的 `pm_count`（无网页会话恒为 0、不发请求）。`NotificationRepository` 以 `CommunityFeatureGate` 与 `session.isAuthenticated` 为唯二闸门，并用 `accessGeneration` / `writeGeneration` / `readGeneration` / `messagesEpoch` 保证清已读或换号期间迟到的旧读数不倒灌覆盖。
- 「显示 Dollars」默认关闭。`PreferencesRepository` 保存选择，`AppFeatures.dollars` 统一控制侧栏和路由。专注模式隐藏入口并保留选择。点对方头像直接打开主页。消息只给 UID，`UserRepository` 在打开资料时通过公开的 `/user/{uid}` 解析用户名，v0 和 p1 用同一用户名取资料，核对 UID 后再缓存。复用 `chogumiScrollSafeLongPress` 长按插入 `@昵称 `，不会触发跳转或发送。同一份草稿内同名的不同账号使用不同标记，后选的同名账号在编辑时追加「（#UID）」。标记、原昵称和账号随草稿保存，发送时去掉用于消歧的后缀。增强模式发送时把选定的用户编码成 `[user=UID]昵称[/user]`。普通模式发纯文本，不能据此推断会送达提及通知。
- Dollars 消息中的 UID 可以是数字或十进制字符串。「Bangumi娘」使用 UID `0`，保留头像、昵称和正文，和普通消息一起去重并推进游标。零号头像没有用户资料和提及操作。负数、缺失或无法解析的 UID 仍按整批异常处理。
- 原站公共聊天室使用网页 Cookie。进入时校验账号，可见期间每 1.5 秒请求 `GET /dollars?since_id=…`。首批传 0，后续传最后一条的 Unix 秒减一。空响应为 JSON `null`。仅 `is_html` 为真时转换网页正文。原站纯文本只解一层实体，组件纯文本保持原样。原站编号只取 ASCII 数字并保留前导零，缺少数字时保留原编号。按编号、用户、时间和正文的 SHA-256 摘要区分同秒同号消息。组件可返回数组或含 `messages` 的对象。
- 组件用 `edited_at` 标记修改，用 `is_deleted` 标记撤回，撤回记录允许缺正文。按组件编号更新已有消息，只有未映射的原站副本可以按摘要与未编辑的组件消息合并。同秒、同编号、同作者、同正文的不同组件记录分别保留，发生冲突的列表键附加组件编号，重复轮询沿用已分配的键。已编辑版的摘要还包含组件编号。已知原文时仅按原始摘要过滤原站副本。首次遇到的已是修改版或撤回记录时，按原站编号、UID 和秒级时间过滤未映射副本，后续修改不能把中间版本当成原文。其他组件编号的发言照常显示。撤回记录和原始摘要随历史窗口淘汰。
- 用户选择连接 Re:Dollars 后，前台每 3 秒向 `rd.ry.mk/api/v1/messages` 请求增量，每十轮更新最近一页，失败退回原站并延迟重连。`since_db_id`、`before_id`、引用和回应使用组件记录号，原站编号只用于合并。历史默认在内存保留 500 条，可以主动向前加载至约 2,000 条。轮询挤掉最早消息时清除到头标记，允许重新向前翻。搜索、收藏定位和媒体筛选限当前已加载消息。引用与搜索摘要隐藏剧透。
- 跳转时优先记录点中的引用所在行，保存这一屏的消息身份与各自的纵向偏移，最多保留 32 层。返回时以仍存在的原行或相邻行为准，手动打断不会消耗返回点。连续查看提及共享一个出发点，目标进入视口后才扣减待看数。静音隐藏提及提醒，查找中的「提及我」始终覆盖全部已加载的可见记录。出发时在末尾且末条未变，单层返回与回到最新共用一个按钮。回到最新或主动发言入队时清空路径。剧透按消息键在本次阅读中保留展开状态，摘要始终隐藏原文。
- 列表的 SwiftUI 滚动位置由当前视图独立保存。阅读状态只下发定位请求，系统回写的偏移不再触发下一个定位。输入栏和表情面板伸缩由列表的尺寸锚点处理。长图加载改变内容底边时，等本轮布局完成再按实测高度校正，用户正在拖动、阅读历史或沿引用返回时不追到底部。加载气泡和消息共用一个滚动容器。首批消息在拖动中到达时，保留占位内容到滚动停止，再按离底距离接续阅读。气泡回复使用共享的横向手势识别，纵向滚动由列表处理。点引用、逐级返回和回到最新在视图写入位置时启用动画，沿用同一列表。等待滚动结束再按实测行高校正，手指触碰可中断。
- `DollarsNotes.outbox` 按账号保存待发内容与跟踪状态，兼容旧的单条记录。同一账号会话仍有任务在途时，新打开的页面共用发送队列、草稿与历史，避免把排队中误判为可以重试。组件令牌只属于各自页面。进程重启后不会自动重发。发送使用点击时的文字、引用、附件和编辑版本。入队落盘成功后清理对应版本和同一份附件，立即允许下一次发送。上传期间可以继续输入和切换表情。点「取消附件」时只取消对应的在途上传，迟到的上传结果不能再入队。已经传到托管端的数据无法由取消操作撤回。上传或写入失败保留编辑内容。待发气泡保留引用，迟到的回执不清新草稿、不改变阅读位置。
- 逐条核验网页账号，核验超时或断连时消息仍可手动重发。核验通过后，在实际提交前按最新历史保存本人同文消息键、最新消息时间和最大组件编号。保存失败不得发出请求。只提交一次 `POST /dollars?ajax=1` 的 `message` 字段，再回读原站一次。未提交或明确拒绝才可手动重发，结果不明只能核对或结束跟踪，重启不会补发。每次轮询只认不早于该秒、组件编号更新（如有）的本人同文新消息。一个回读键仅可确认一条待发记录。向前翻页只补记旧记录缺少的范围，不产生回执。
- 贴贴沿用 `commonReactions` 和 `ChogumiReactionPickerGridView`，通过 `SmileyCatalog` 在贴贴编号和原码间转换，点已选项时发回原码取消。按 `emoji` 原码分组，保留旧字符。长按经 `ChogumiReactionTouchOverlay` 打开共享 `ReactionUsersSheet`，名单直接取消息中的用户编号、昵称和头像，无需授权或额外请求。屏蔽须确认，只在本聊天室生效，同时取消对该用户的回复，保留草稿。
- 组件授权提供手动令牌和 [RD OAuth](https://github.com/maho0x/re-dollars-preact/blob/main/src/utils/api/auth.ts)。`RoomOAuth` 使用独立临时 WebKit 存储。Bangumi 主文档禁用网页脚本，由应用的隔离脚本环境打开授权窗口，校验窗口、来源、消息类型和本次随机 state。回传值只提交给 `POST /auth/token-login` 换取专用令牌。换码和 `GET /auth/me` 均核对当前 UID，手动令牌直接走后者。组件身份只在本次页面内存里有效，绑定发起会话。组件返回 401 不改变应用登录态。
- 编辑与撤回经 [组件消息接口](https://github.com/maho0x/re-dollars-backend/blob/main/src/services/messagesApi.ts) 的 `PUT` 和 `DELETE /messages/{id}` 提交。与轮询及发言共用串行队列，入锁后校验消息版本、本人身份和授权。收到肯定回执才合入当前历史。编辑保留引用，迁移收藏、已读和逐层返回位置。撤回清理对应收藏与回复对象。失败保留编辑内容，重新授权后由用户决定是否再保存。
- `DollarsPresence` 在已连接组件且聊天室处于前台时通过 [WebSocket](https://github.com/maho0x/re-dollars-backend/blob/main/src/ws/hub.ts) 按差量订阅和查询其他可见发言者。连接不带 Cookie 或令牌。`presence.open` 只启用推送。仅在本账号开启分享时发送带本人编号的 `join`。关闭分享销毁旧连接后匿名查询，切号、离开页面、退到后台或断开组件都取消订阅。在线服务断线后清空状态并延迟重试，不影响发言。
- 照片缩略和 JPEG 编码在主线程外完成。图片与语音点击发送后才上传至 `up.ry.mk` 公开托管，正文使用 `[img]` 或 `[audio]`。语音仅在点播时从这两个 HTTPS 主机无凭据读取，禁止跳转，最多 4 MiB，无法播放时可自行打开链接。条目卡只读本账号本地收藏与进度。组件和托管请求不得附带应用的 Bangumi 网页凭据或 OAuth 令牌。
- **纯网页站内私信与 HTML → BBCode**：开放接口无私信能力，`PmRepository` 全部走旧站网页会话：列表页按 `page = position + 1` 分页直至空页；`PmPageParsers.conversation` 完整兼容自定义非纯数字用户名与无回复表单的只读/系统会话——从 `form#pmReplyForm input[name=msg_receivers]` 提取可选字符串 `replyReceiver`，对 `/user/` 路径做百分号解码，`.pm-chat-title strong` 无 `<a>` 子节点时回退取 `strong` 文本保留「系统通知」等会话标题，无有效收件人时置 `replyThreadId = nil` 且不抛 `.badResponse`。领域层经 `userKeyOrNull(username:uid:)` 阻断系统会话 `uid == 0` 产出 `"0"`；`PmReplyTarget.resolveForChat` 在已知正数 `receiverId` 时沿用 `"<uid>/<threadId>"` 草稿键兼容既有草稿，未知数字 UID（默认头像自定义用户名）时回退用户名键防止落入 `"0/..."` 串稿，只读或不可回复会话返回 `nil`；`PmRepository` 以双索引 `PeerMemo`（正数 `peerId` + 小写 `username`，严禁写入 `peerId <= 0`）维护会话映射，对非数字 `peerKey` 与空 `peerId` 跳过 `/user/{id}` 重定向探针，并在删光末封导致会话消失时同步清理双索引。仅凭昵称不能自动打开未读会话。已读同名候选按 UID 或用户名核实，只有匹配成功或直接打开指定会话才发布已读事件。按 `AccountMe.webTimeZone` 解释网页发送时刻、经 `PmPageParsers.bbcodeOfHtml` 将旧站 HTML 还原为 BBCode（字面 `[`、`(bgm`、`&` 统一复用 `BBCodeParser.literal` 插入 `U+2060` 保护防止二次解析）、广播 `conversationsRead` 并异步触发 `NotificationRepository.messagesChanged()`；发信（`PmOutgoing` / `WebSessionAPI.sendMessage`）支持非纯数字收件人字符串并在未知数字 UID 时回退 `/pm/compose.chii`（`PmRecipientFilter.isValidUsername` 同步放行连字符 `-`），以 3xx 跳转至 `/pm/conversation/{id}.chii` 确认成功，2xx 停留写信页按 `span.alarm` 区分 `.pmReceiverNotFound` 与 `.pmNotSent`；删信走 `/pm/erase/{id}.chii?gh=` 后重读会话确认该封已不在列，否则报 `.pmDeleteUnavailable`。

### 1.18 BBCode 解析、站内路由、缓存淘汰与跨页操作协调

- 账号活动时间随收藏分区同步、逐集同步与本地进度写入在同一事务更新，独立于服务端记录时间。淘汰时取 `account_progress_activity`、首页、近期收藏与逐集记录、可选外部同步记录中的最新值。旧服务端时间不能单独证明本机闲置。删除前在会话提交锁内复核身份，换号则放弃本轮。
- **BBCode 旧站语义与单源字面保护**：`BBCodeParser` 遵循 bgm.tv 旧站治愈式嵌套策略（交叠或手误已知闭合标签隐式收口，不按 next 站 fail-raw 泄漏源码），`[code]` 逐字捕获，未知标签经预建闭合标签索引二分查找消除指数级回溯；配对标签（`mask`、`url`、`user`、`subject`）校验剩余闭合标签计数不足以闭合当前栈深时退回字面文本避免吞掉后续正文，`[img]` / `[photo]` 经懒建单趟 `ImageBoundaries` 二分校验单行叶子闭合（拒绝内部换行、`[/` 与同种开标签，保证海量未闭合标签下维持线性耗时）；`[subject=id]` 生成语义节点 `.subjectLink(id, children)`，表情路径与图片 URL 归一归属 `ChogumiNetwork/BgmWeb`，`PmPageParsers` 直接复用 `BBCodeParser.literal` / `literalText`。
- **偏好隔离、统计布局与缓存淘汰**：`PreferencesRepository` 独立落盘 `ChogumiPreferences/chogumi_preferences.json`（保留系统备份，不含 NSFW 开关与令牌），并实现 `CommunityFeatureGate`；`LocalCacheJanitor` 在单事务内按 90 天清理闲置旧账号进度（保留当前登录账号与未知活跃时刻账号）、按 30 天 / 上限淘汰非受保护条目及从属章节/子模块（当前收藏作品的 `CHARACTERS` / `PERSONS` 阵容受查看者视角保护）、按 7 天 / 200 条清理搜索首屏缓存及 30 天 / 1,000 人清理用户缓存。
- **生涯统计与他人收藏边界**：`LocalCareerStatistics` 与 `OtherUserCollectionsCache` 共用唯一纯函数 `StatisticsInput.calculateCollectionStatistics()`；他人公开收藏仅存进程内 3 用户 LRU 缓存并随 `AccountSession` 切换作废，绝不写入本地 `user_collections` 表。
- **海报长按标记与逐集点击协调**：`CollectionMarkCoordinator`（4 秒可撤销窗口、全 App 至多一笔待提交、切作品即刻提交、提交途中防闪回叠加）与 `EpTapCoordinator`（1.5 秒连点防抖合并、乐观写穿与 `LocalProgressHolds` 占用、特别篇即时 FIFO 串行提交、递增意图 `LocalPublish` 门控防旧请求覆写/回滚新意图）均经 `ProgressOrchestrator.withSubjectLock` 串行条目写入。

### 1.19 系统通知与放送提醒

- **无服务端推送与两类本地调度**：bgm.tv 无推送接口，社区提醒与放送提醒全部在本机算；设置入口位于「设置 › 通知」（登录可见），两类开关默认关闭，均需系统通知授权。
  - **社区提醒**：通过 `BGAppRefreshTask`（`io.github.touhougo.chogumi.notifications.refresh`，`Info.plist` 声明 `BGTaskSchedulerPermittedIdentifiers` 与 `UIBackgroundModes: fetch`）按 15 分钟 / 30 分钟 / 1 小时 / 3 小时最短间隔请求后台刷新，轮询 `NotificationRepository.unreadSnapshot()` 并交由纯函数 `noticeRoundOf` / `messageRoundOf` 判定投递与撤回；首次开启、换号或位于前台时仅推进基线不爆弹历史未读，40 条截断页不以缺席误撤旧通知，仅在 `UNUserNotificationCenter.add` 成功后才记入 `SystemNoticeLedger`（失败项留在 `deferred` 下轮补发）。专注模式下禁用社区提醒，桌面角标随未读总数同步并在关闭或切专注模式时清零。
  - **放送提醒**：基于本机缓存的 `AiringReminderSource`（整周放送表、时刻表、在追收藏与逐集状态均绑定同一 `AccountSession`，零网络读取、不受专注模式限制），经纯函数 `plannedAiringNotifications` / `plannedDailyDigestNotifications` 在系统 64 条上限内维护未来 7 天滚动 `UNCalendarNotificationTrigger` 排程（开播时模式按北京时间绝对时刻触发，未公布时刻的作品按北京时间 12:00 触发；每天定时模式按本地日历日步进处理夏令时并在无更新日静默）。
- **冷启动代理挂接、快捷动作与会话绑定**：`ChogumiAppDelegate` 在应用启动完成前挂接 `ChogumiNotificationDelegate` 并注册 5 组通知类别与快捷动作（「标为已读」与「看过了」），同时申请 `.providesAppNotificationSettings` 支持系统通知设置直达应用内配置页；每条通知 `userInfo` 绑定 `(accountId, sessionGeneration)`，执行「标为已读」与「看过了」（经 `EpTapCoordinator.advanceResolvedAndWait` 等待提交落定）前强制核对当前活跃会话，换号或登出后旧通知动作一律作废。

## 2. 网络线路（直连 ECH / 应用内代理）

网络线路能力以独立单向解耦包 `Packages/ChogumiNetRoute` 落地，采用混合方案：**应用内代理使用 100% 原生 iOS 26/27 `Network.ProxyConfiguration`**，**直连 ECH 使用嵌入式的纯标准库 Go 核心（进程内 C-ABI `ChogumiECHCore.xcframework`）**，默认模式保持为系统网络（`.system`）。业务 API 客户端、数据仓库、业务页面与 `ChogumiWidgetsExtension` 对线路实现完全解耦。

### 2.1 iOS 26/27 原生 ECH 的硬性限制（实测事实）

- **目标站点 DNS 未发布 `ech=` 参数**：经标准 HTTPS DoH 实测，`bgm.tv`、`api.bgm.tv`、`next.bgm.tv` 与 `lain.bgm.tv` 的 HTTPS/TYPE65 DNS 记录仅返回 `alpn=h2` 与 Cloudflare `ipv4hint`，**均不含 `ech=` 配置**。即使在 `Network.framework` 配置回退 DoH，`URLSession` 也无法从 DNS 取得 ECH 公钥，仍会发送明文 SNI；同时系统未提供公开 API 固定边缘 IP 或强制禁止明文 SNI 回落。
- **公开 SDK 无可用 ECH 接口**：iPhoneOS 26/27 SDK 中 `Security.framework` 的 `sec_protocol_options_set_enable_encrypted_client_hello` 与对应 getter 明确标记为 `API_UNAVAILABLE(macos, ios, watchos, tvos)`，`Network.framework` 的 ECH 端点选项仅存在于私有 SPI，因此无法通过纯原生 Apple API 注入引导 `ECHConfigList`、捕获 `RetryConfigList`、强制 fail-closed ECH 或在 HTTP 403 `error code: 1034` 时轮换边缘节点。

### 2.2 单向解耦边界、WidgetKit 隔离与分发渠道编译开关

- **单向依赖与边界约束**：`Packages/ChogumiNetRoute` 仅单向依赖 `ChogumiModel` 与 `ChogumiNetwork`；`Packages/ChogumiKit` 绝不反向依赖或引用 `ChogumiNetRoute` / `ChogumiECHCore`。在主 App 内仅允许边界目录（`Chogumi/App/`、`Chogumi/Navigation/`、`Chogumi/Features/Settings/`、`Chogumi/Features/Auth/`）导入 `ChogumiNetRoute`，其余全部业务模块严禁直接引用；`ChogumiECHCore` C-ABI 符号仅封装在 `Packages/ChogumiNetRoute/` 内部。
- **WidgetKit 严格隔离**：`ChogumiWidgetsExtension` 为纯离线只读快照扩展，交互式勾选意图在主 App 进程执行；`Chogumi.xcodeproj` 严禁将 `ChogumiNetRoute` 或 `ChogumiECHCore` 链接至 `ChogumiWidgetsExtension`，避免 30 MB 扩展内存预算承载 Go 运行时开销。
- **分发渠道编译门控**：`ChogumiNetRoute/Package.swift` 读取 `CHOGUMI_NETWORK_CHANNEL`。`full`（默认）链接直连核心并启用应用内代理，`proxy` 仅保留应用内代理，`system` 使用系统网络并隐藏应用内线路入口。App 入口与关于页读取包导出的 `NetworkRouteCapabilities`。正式打包使用 `--network-channel` 提供相同配置，并核对归档中的 Go ECH 核心。
- **v1 范围约束（零镜像 UI）**：v1 仅提供直连 ECH 与应用内代理，不含任何镜像站 UI 或死代码；`RoutingHTTPTransport.RouteDecision` 与上层逐跳重定向结构自然保留未来扩展槽。

### 2.3 流量收口、进程外边界与禁止静默回退

- **进程内统一收口**：`AppContainer` 在初始化早期先构造并执行 `netRouteController.bootstrap()`，再将其 `transportFactory`（`RoutingHTTPTransport`）注入 `APIClient`（v0 / p1 / `bangumi-data` / 令牌客户端）、`WebLoginAPI`、`WebSessionAPI`、`WebPageAPI` 与 `ImageCacheRepository`；同时将 `activeProxyConfiguration` 与 `onProxyConfigurationChanged` 接入 `WebSessionBridge`，同步更新现有及新建的 `.nonPersistent()` `WKWebsiteDataStore.proxyConfigurations`（覆盖 `TurnstileChallengeSheet` 等站内网页视图）。全工程（含 `ChogumiNetRoute`）严禁调用 `URLSession.shared`。
- **进程外与特例边界（界面须如实披露）**：
  - `ASWebAuthenticationSession`（系统浏览器 OAuth 授权）与外部 Safari 链接（`UIApplication.shared.open`）运行在系统浏览器进程内，**不受**应用内代理或直连 ECH 控制；账号密码登录与 Access Token 登录全部走应用内传输层，完整支持直连与代理。
  - 内嵌人机验证 `WKWebView`（`TurnstileChallengeSheet`）在 `PROXY` 模式下经 `WKWebsiteDataStore.proxyConfigurations` 走应用内代理，在 `DIRECT` 模式下保持跟随系统网络。
  - `SVGRasterizer` 使用无外联严格 CSP 的离线沙盒 `WKWebView`，不发出任何网络请求。
- **设备级互斥模式与单请求路由锁定**：线路配置独立于账号并在登录前生效（登录页顶栏提供 `globe` 入口，`.system` 模式下遇到连通性错误显示「连不上 bgm.tv，可以试试直连」引导），仅允许 `.system`、`.direct`、`.proxy` 三种互斥模式。每次进入 `RoutingHTTPTransport.perform(_:followRedirects:)` 时捕获一次不可变 `RouteDecision`，切换代理时对被替换的旧 `URLSession` 调用 `finishTasksAndInvalidate()` 优雅收尾在途请求；底层会话与直连引擎一律禁用自动跳转，由 `RoutingHTTPTransport` 在路由层之上逐跳跟随（最多 10 跳，按 RFC 9110 处理 301/302/303/307/308，跨源剥离 `Authorization` 与 `Cookie`，外站跳入 `https://*.bgm.tv` 自动落入直连）。
- **禁止静默回退（fail-closed）**：处于 `.direct` 但核心启动失败或未就绪（`.directUnavailable`）时，`bgm.tv` / `*.bgm.tv` 请求一律直接失败，绝不静默降级回 `.system`；代理生效后经 `Network.ProxyConfiguration.allowFailover = false` 强制 fail-closed，代理不可达时直接报错绝不绕回系统网络（传输层 `.proxyUnavailable` 策略同样 fail-closed）。

### 2.4 应用内代理（原生 `Network.ProxyConfiguration` 与钥匙串凭据）

- **fail-closed 代理构造**：`ProxyConfigurationBuilder` 支持 HTTP CONNECT（`ProxyConfiguration(httpCONNECTProxy:tlsOptions: nil)`）与 SOCKS5（`ProxyConfiguration(socksv5Proxy:)`），主机名交由代理端远端解析，并**显式锁死 `configuration.allowFailover = false`**；仅当 `authEnabled == true` 且凭据非空时调用 `applyCredential(username:password:)`。
- **凭据隔离（零明文回退）**：非敏感配置与表单草稿由 `FileNetRouteConfigStore` 原子写入 `Application Support/ChogumiNetRoute/netroute_config.json`（排除系统云备份、首次解锁后文件保护），`NetRoutePersistedConfig` / `ProxyConfig` / `ProxyDraftNonSecret` 绝不含用户名或密码字段，且模块内严禁使用 `UserDefaults`。代理用户名与密码唯一由 `KeychainProxyCredentialStore` 存于系统钥匙串（服务名 `io.github.touhougo.chogumi.netroute.proxy`，访问策略严格锁定 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`，零明文文件回退）；关闭身份验证时主动删除钥匙串条目。
- **试连生效与局域网权限**：打开代理开关时若已有有效已确认配置则立即激活，否则进入 `.fillIn` 保持系统传输直至试连通过；修改已连配置进入 `.changed` 期间在途流量继续走原已确认代理。点击「连接 / 应用」后经 `DefaultNetRouteProber.probeProxy` 发起一次性 8 秒临时会话 `HEAD https://bgm.tv/`（`followRedirects: false`，收到任意 HTTP 响应即判定连通；结束后立即 `finishTasksAndInvalidate()`），成功后才切换生效并持久化，失败则不改写现网路线，并以 `userSwitchGeneration` / `probeGeneration` 丢弃过期探测结果。`Chogumi/Info.plist` 声明 `NSLocalNetworkUsageDescription`；`LocalNetworkAddressClassifier` 纯离线识别回环、私网/链路本地与公网地址，局域网代理试连失败时经 `NWLocalNetworkDenialChecker` 检测 `NWPath.UnsatisfiedReason.localNetworkDenied` 并提供跳转系统设置入口。

### 2.5 直连 ECH（嵌入式纯标准库 Go 核心 + 进程内 C-ABI `XCFramework`）

- **纯标准库 Go 核心与 C-ABI 集成**：`Packages/ChogumiNetRoute/go/` 仅依赖 Go 标准库（`crypto/tls` 原生 RFC 9849 ECH、`net/http`、`crypto/x509` 委托苹果系统根证书校验，许可 `BSD-3-Clause`，零第三方运行时依赖），经 `tools/netroute/build_ech_xcframework.sh` 以 `go build -buildmode=c-archive` 打包为含 `ios-arm64`、`ios-arm64_x86_64-simulator` 与 `macos-arm64` 三切片的 `ChogumiECHCore.xcframework`。
- **进程内 FFI（无本机回环监听端口）**：`GoDirectECHEngine` 直接调用 `chogumi_ech_create` / `roundtrip` / `cancel` / `reset_network` / `destroy` / `free_response`，彻底规避 iOS 后台挂起回收 `127.0.0.1` 监听套接字与系统代理劫持回环地址的风险。所有阻塞 C-ABI 调用均派发至独立并发 `DispatchQueue`（不占用 Swift 并发协作线程池），经 `withTaskCancellationHandler` 映射 `chogumi_ech_cancel`，`Unmanaged` 回调盒严格在 `chogumi_ech_destroy` 返回后释放；多条 `Set-Cookie` 响应头经 `DirectECHBridgeCodec` 以 Foundation 兼容格式合并还原，保证网页登录与会话解析无损。
- **零 DNS 引导、严格域名范围与 fail-closed TLS**：核心内置 Cloudflare 边缘地址与结构合法的占位 `ECHConfigList`（`public_name = cloudflare-ech.com`），首握收到 `*tls.ECHRejectionError.RetryConfigList` 后自动重试一次并经回调持久化，**`&tls.Config` 强制要求 `EncryptedClientHelloConfigList` 与 `MinVersion: tls.VersionTLS13`（生产 Go 代码严禁 `InsecureSkipVerify: true`）**，永不退回明文 SNI。`AllowedHost` 与 `ValidateURL` 严格限定仅放行 `https://bgm.tv` 与 `https://*.bgm.tv`（仅允许默认 443 端口），发往其他域名的请求在 Swift `RoutingHTTPTransport` 层直接走系统传输。边缘拨号按 EWMA 错开并发竞速，支持连续失败退避与 HTTP 403 `error code: 1034` 冷却轮换；`NWPathChangeObserver` 在检测到设备网络路径指纹真实变化时调用 `resetNetwork()` 淘汰旧连接池并重置边缘健康表。

### 2.6 连接诊断、只读登录态核对与脱敏报告

- **四站真实业务端点**：`DefaultNetRouteProber.probeSite`（8 秒超时，`ContinuousProbeClock` 单调时钟计量毫秒延迟，系统与代理模式经 `RoutingHTTPTransport.performUnpooledProbe` 构造一次性无复用临时会话测量真实拨号与 TLS 握手延迟，直连模式复用当前 ECH 引擎）并发探测经线上核验直达真实后端且健康时稳定返回 200 的公开只读端点，彻底消除根路径假阳性与假阴性：
  - `bgm.tv`（网页）：`HEAD /`
  - `api.bgm.tv`（接口）：`GET /v0/episodes?subject_id=1&limit=1`（显式携带应用 `User-Agent`，绕过根路径假 200 与边缘缓存直达 v0 网关）
  - `next.bgm.tv`（新接口）：`GET /p1/channels/2/tags?limit=1`（绕过根路径静态 SPA HTML 直达 p1 后端）
  - `lain.bgm.tv`（图片）：`HEAD /pic/user/l/icon.jpg`（`lain.bgm.tv/` 根路径恒回 404，默认用户头像资产稳定 200）
- **结构化状态码与分层故障归因**：`classifyProbeHttpStatus` 保留真实 HTTP 状态码并严格区分 `.ok`（2xx/3xx）、`.blocked`（403/429/451）与 `.serverError`（5xx/52x 及其他 4xx，避免把服务端故障误导为本地网络不通）；网络异常经传输层 `URLSessionTaskMetrics` TLS 握手标记与 Go ECH `networkErrorCode` 统一归类为 `.dnsFailed`、`.tlsOrSniBlocked`、`.timeout`、`.proxyUnavailable`（含 HTTP 407）、`.directUnavailable`、`.connectionFailed`。
- **零副作用只读登录态核对**：`ChogumiNetRoute` 通过 `DiagnosticAuthReading` 协议与 `ChogumiData` 保持严格单向解耦，由 `AppContainer` 注入桥接 `WebSessionRepository.readLocalAuthDiagnosticSnapshot()`。本机检查仅读取 `TokenStore` 与 `CookieCipher` 解密能力（产出 `WebSessionStatus`：`.ready` / `.absent` / `.unreadable`），**严禁在诊断路径清理或覆盖已存密文与会话**；当已登录且 `api.bgm.tv` 探测 `.ok` 时，`DefaultNetRouteProber.checkAuth` 直接经底层路由传输发出裸 `GET https://api.bgm.tv/v0/me`（绕过 `APIClient` 的 401 自动刷新器，遇 401/403/5xx 绝不刷新或清除本机会话），并在响应返回后同时复核 `(session, accessToken)` 是否一致（同会话并发刷新轮换令牌时最多只读重查一次，换号或连续轮换回落 `.localPresent`，彻底杜绝旧令牌 401 误报失效）；登出或切号时由 `AppContainer` 通知 `NetRouteController.handleAccountSessionChanged()` 立即清空旧账号诊断状态。
- **综合诊断结论与签名级脱敏报告**：五项异步任务（四站并发 + `api` 就绪门控后的 `checkAuth`）全部收齐后由纯函数 `diagnoseNetwork` 按严格优先级产出 7 类结论（`proxyUnreachable` / `directFailed` / `networkBlocked` / `serverDown` / `partialDegraded` / `authExpired` / `authCheckFailed` / `allOk`；仅当 `.system` 线路 + 编译支持直连 + `.networkBlocked` 时提供一键「打开直连」动作）。`formatDiagnosticReport` 从函数参数签名上彻底隔离 `AccountSession`、`ProxyConfig`、用户名、UID、OAuth 令牌、Cookie、代理主机/端口与本机路径，仅输出版本摘要、本地时区时间、线路类型、四站状态/状态码/耗时、只读登录态摘要与诊断结论；点击「复制诊断结果」写入 `UIPasteboard.general.string` 并按轮次键将按钮原地切为「已复制」（零浮动提示打扰）。

所有架构与安全边界均由静态门禁 `tools/guards/check_netroute.py`（NR1–NR10）永久锁定。
