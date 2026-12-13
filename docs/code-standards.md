# 代码规范

本文规定 Chogumi iOS 的工程架构红线、界面状态与共享组件唯一实现规则及验收标准；视觉、排版、材质、动效与空态细则见 [iOS 26 界面与交互规范](design/ios-ui-system.md)（严格遵循原生 iOS 26 体系，不照搬安卓版的 Material 3 规则）。
审阅者逐条对照，哪条不满足就在 PR 上点名哪条；违反红线的 PR 不合入。
规则从哪里来：做错过的事先记在 [LESSONS.md](../LESSONS.md)，同一条在三个不同日子出现就搬到这里（标「转正」与日期）。

## 四条红线（违反任何一条 = PR 不合入，没有例外）

1. **单一真源。** 一个业务判定（映射、推导、按类型分支）只住在 `ChogumiModel` 或 `ChogumiData` 里的一个纯函数 / 类型里，
   `ChogumiUI` 与 App 壳都从它推导；别处不再写第二份同样的判定。模块边界写在各 target 的入口文件开头（`ChogumiModel.swift`、
   `ChogumiNetwork.swift`、`ChogumiData.swift`、`ChogumiUI.swift`），新代码照着边界走：模型不碰网络细节，网络不管缓存与离线，
   UI 不直接取数据。
2. **不留死代码。** `Package.swift` 的每个 target 已经开了 `treatAllWarnings(as: .error)`，App target 开了
   `SWIFT_TREAT_WARNINGS_AS_ERRORS` 与 `SWIFT_STRICT_CONCURRENCY = complete`：编译告警即构建失败。没用的属性、没人引用的函数、
   替换后的残留代码，编译器未必报，当场删，不留「以后可能用到」的代码。
3. **不为省事耦合。** 不为了绕开模块边界把逻辑复制一份到调用方；一条规则两处要用就抽到它该在的那个模块（通常是
   `ChogumiModel`），不越过边界互相引用实现细节。
4. **原生 SwiftUI 与系统特性优先。** 工程最低部署目标为 iOS 26.0，界面、材质、导航栏与滚动动效优先采用原生 SwiftUI 与 iOS 26
   系统能力（如 `backgroundExtensionEffect`、`scrollEdgeEffectStyle`、`toolbar` / `safeAreaBar`、`glassEffect`、`refreshable`、
   `visualEffect` 等），跟系统安全区、动态材质与帧率管线保持一致。有系统原生能力覆盖的场景，严禁遍历或隐藏 `UIVisualEffectView`
   内部子视图、手绘像素级模糊遮罩或自绘替代系统刷新的控件；对系统 API 行为与视图层级不确定时，先查阅本机 Xcode 内置文档
   （`/Applications/Xcode.app/Contents/PlugIns/IDEIntelligenceChat.framework/Versions/A/Resources/AdditionalDocumentation/`）与
   Apple 官方文档核准后再实现。

### 不是红线的事

- 现阶段做不做、怎么做由做事的 agent 自己定（[流程](dev/workflow.md)「谁来定」）；界面与交互的决定权在负责人，工程实现的决定权在 agent。

## 唯一状态、加载与报错通道

本节与下方两节同时约定 `ChogumiUI` 及 App 壳层的统一原语命名与落点（各共享原语按界面模块落地后，全部业务页面必须直接复用，严禁另建平行版本）。

- **`Load<T>` 承载「先缓存、后网络」分区状态，整页状态唯一经 `PageState<T>` 解析。** 页面或独立分区的异步加载状态唯一用一个 `Load<T>`（`ChogumiModel`）表达，不并排拆成 `items` + `isLoading` + `error` 三件套；整页渲染统一由 `PageState<T>` / `resolvePageState`（`ChogumiUI`）将 `SessionState` 与 `Load<T>` 收口为 `.initializing` / `.loading` / `.content` / `.unauthenticated` / `.offline` / `.serverUnavailable` / `.failed` / `.empty` / `.placeholder`，并由 `PageStateScrollStage` + `PageStatusView` 在导航栏与底栏之间的安全视口垂直居中呈现（四个根标签页的 `registry.rootView` 统一经 `ChogumiRootTabBarSafeAreaPolicy` 与 `RootTabBarSafeAreaStabilizer` 在推入/弹出二级页引发 `UITabBar` 显隐期间锁死静息底部安全区，确保居中内容零上下跳变且推入子页保持原生底部安全区；全仓任何读取忽略安全区尺寸的 `.onGeometryChange` 探针必须置于 `.ignoresSafeArea(...)` 内侧，由 `tools/guards/check_shared_primitives.py` 锁死）。未读到数据前永远保持 `.pending` / `.initializing` 并绘制同框架骨架占位，**绝不拿默认布局或默认值顶替**（避免首帧闪默认内容与重复进场动画）。屏上已有内容时经 `Load.advance(to:)` 保留现有内容，并用 `Load.hiddenFailure(of:)` 取出被遮盖的刷新失败送往全局失败提示通道。
- **`PagedList<T>` 与 `Pager` 承载分页列表。** 所有按偏移或游标翻页的列表状态唯一用 `PagedList<T>`（`ChogumiModel`），首屏加载、条件记忆切换、跨页去重、触底续取与旧请求作废唯一经 `Pager`（`ChogumiData`）。判定确认空唯一读 `PagedList.isConfirmedEmpty`，不以本页返回条数反推末页；重载忙时收到的续取请求在重载落定后补做，不静默丢弃。
- 普通整页分页由 `ChogumiPagedListPage` 负责首载、无缓存失败、确认空、下拉刷新和可见页尾。业务页提供骨架、空态、行与操作。「全部小组」「我的帖子」远端分区和个人归档使用这条入口。
- 应用壳从 `AuthRepository.sessionSnapshots()` 同时取得身份与会话世代。偏好与首次会话读取完成后挂载主壳。账号 ID 决定私有页面和返回栈的生命周期。写操作使用用户确认时的 `AccountSession`，人机验证期间随待发送内容保留该会话。草稿按账号 ID 保存，同账号重登后可用新凭据再次发送。已经进入的本地结果提交和身份替换共用 `TokenStore` 的提交锁，网络请求在锁外执行。换号保留按原账号落盘的草稿。消息页同账号换凭据时保留选中的分段或正在编写的内容，同时重新核验网页访问权。同账号重新认证沿用已加载的界面，圈子只接续仍在途的分页。
- **分页页尾统一用 `ChogumiPaginationFooter`。** 它直接读取 `PagedList`，负责续取中的进度、翻页失败的重试及已到底的反馈。常规滚动列表由可见页尾触发续取。还有游标时，空列表或续页未增加可见条目的列表显示「继续加载」。动态扫描预算、详情页过滤与目录全量排序保留各自的触发条件，仍使用同一个组件呈现翻页反馈。
- **报错通道二分与零多余成功提示。**
  - **整页或分区无内容可显示时的失败：** 整页经 `PageStatusView`（按 `.offline` / `.serverUnavailable` / `.failed` 区分语义）、分区经 `SectionFailureView` 展示内联重试错误态（使用 `Failure.userMessage` 与重试入口），不消费、不弹临时浮层。
  - **已有内容时的刷新失败与写操作失败：** 统一发往唯一全局失败提示通道 `FailureNoticeHost`（每条当前展示提示无论是否附带重试按钮均由 `FailureNoticeCenter` 按每条 ID 与递增世代令牌隔离并在 `3s` 后自动消失，替换、队列递补或重复触发时重置完整 `3s` 窗口，手动关闭或点击重试时立即取消挂起计时；底部浮动底栏、搜索坞及跨 `UIHostingController` 推入页的局部拇指坞均通过 `chogumiNoticeBottomInset(_:)` 同时经偏好键与 `FailureNoticeCenter` 作用域注册上报避让高度，离屏自动注销，防止提示条遮挡操作区）；写失败时保留用户输入与草稿，仅在写成功后关闭编辑器。**操作成功不弹多余 Toast**（界面状态更新或可撤销窗口即是反馈）。
  - **编辑面板写失败：** 收藏、个人资料与目录编辑的失败提示由当前面板内的 `FailureNoticeHost` 呈现，保留输入并使用同一提示样式。账号相关表单在打开时绑定会话，读写沿用该会话世代。
  - 错误全程传递强类型 `Failure`（`ChogumiModel`），文案映射唯一集中在 `Failure.userMessage`（`ChogumiUI`），严禁解析、拼接或嗅探错误字符串。
- **兄弟入口同源订阅与跨异步写一致。** 读写同一份数据的兄弟入口（例如他人主页按钮、自己主页好友计数与楼层菜单，或首页、进度页、日历、搜索、详情页、全量章节与统计页的进度状态）必须同时订阅 `CollectionStore.observeLocalChanges()` 与 `WatchStateStore.observeLocalChanges()`（逐集乐观写、单集切换回滚与服务端刷新均在本地落库后即时广播条目 ID 集合），禁止在某处加载时一次性读快照或仅依赖粗粒度在途状态造成 UI 滞后与状态分裂；特别篇点击串行网络提交的同时须将失败回滚的服务端回查与局部回写置于提交锁外，防止一次失败阻塞后续点击。跨 `await` 操作在用户触发那一刻捕获目标账号会话，落库或回写前校验会话与写入世代，不将过期结果落到更新状态或切换后的账号上；应用级持久化读取失败时不静默终止后续订阅。
- **写操作未登录拦截唯一经 `LoginGate`。** 所有需登录的写操作入口（收藏、标进度、贴贴、评论、关注、绝交、目录编辑、发帖、私信等）统一经 `LoginGate` 以编译期受控的写动作封装拦截并导向登录页；共享写组件只接收经 `LoginGate` 包装的回调，禁止在业务页面内联 `if isLoggedIn` 分支或仅弹「请登录」提示；游客无内容页面统一展示非强制登录引导。

## 唯一共享组件与原语

- **封面、统一角标与角色肖像（`SubjectPoster`、`ChogumiCoverBadgeOverlay`）。** 全应用作品封面唯一由 `SubjectPoster` 绘制，底层图片加载统一经注入的缓存数据通道完成（严禁直接调用 `URLSession.shared`），将图片连同所有角标、排名与渐变遮罩裁进同一个 `.continuous` 连续圆角容器，防止任意一层露出直角。封面四角叠层唯一经 `ChogumiCoverBadgeOverlay` 组合 `ChogumiCoverTagBadge`、`ChogumiCoverCollectionOrb`、`ChogumiCoverUnwatchedBadge` 与 `ChogumiCoverScoreBadge`（强制接收 `features: AppFeatures` 并在内部门控 `publicRatings && coverScores`），禁止在业务视图另写平行角标胶囊。过渡源修饰符（`.chogumiCardZoomSource` / `.chogumiZoomSource`）必须挂在 `Button` 外侧（`.buttonStyle` / `.accessibilityLabel` 之后，避免 `Button` 内部 `GestureMask.gesture` 屏蔽触达探针）且严格位于外层 `.subjectCollectionContextMenu` / `.contextMenu` 之前（T5），防止长按预览抖动与手势遮蔽；零内边距无框列表行（如 `TimelineEntryBodyView`）挂载 `.chogumiZoomSource` 时须显式传入 `cornerRadius: nil`，避免 `matchedTransitionSource` 裁切齐边贴贴图标、海报角与回复计数。角色缺少立绘时使用定制双色角色肖像纹章回退，严禁借用其他作品海报冒充角色头像。
- **元信息、2×2 四角锚定列表行与格式（`MetaText`、`ChogumiEditorialCornerRow`、`ChogumiReplyCountPill`、`ChogumiTabularMetaRow`）。** 单行自由流式元信息经 `MetaText` 以约一字宽间距在同一基线排布；社区与目录类列表项统一经 `ChogumiEditorialCornerRow` + `ChogumiReplyCountPill` 按 2×2 四角锚定（左上标题、左下作者、右上计数/回复微囊、右下补零日期垂直齐平于同一右缘，无障碍大字号自动堆叠回落），三列定宽行经 `ChogumiTabularMetaRow` 搭配 `ChogumiTextFormatting.formatTabularPastDate` 实现，**全局禁止使用「·」「•」「・」「⋅」「∙」「‧」「･」作为分隔符**（服务端原文人名等专有名词除外）。界面文案中汉字与阿拉伯数字、拉丁字母之间保留一个半角空格（不改写服务端原文）；剧集数字与分段范围统一以 `Text(verbatim:)` 去除千分位逗号并配 `.monospacedDigit()`；贴贴表情芯片计数唯一使用独立字阶 `ChogumiTypography.reactionCount`；高频进度胶囊锁定共享恒定尺寸，6 档集数进度表达复用同一进度标尺原语。
- **全幅沉浸头图原图加载与解码垫图（`BgmWeb.coverURL`、`DecodedImageMemoryCache`）。** `BgmWeb.coverURL(..., quality: .original)` 统一剥离 `lain.bgm.tv` `/r/{N}`、`/r/{w}x{h}` 缩放前缀并将旧尺寸段（`/pic/cover/{c|m|s|g}/`）升级至未压缩原图 `/pic/cover/l/`；详情页全幅头图前景图以 `quality: .original` + `maxPixelSize: nil` 保持原图锐度，背景模糊图层以轻量 `200px` 规格解码；`DecodedImageMemoryCache.firstImage(in:maxPixelSize:)` 在精确像素档未命中时按候选顺序回退命中最高像素已解码图，实现列表缩略图到原图的零闪烁过渡。
- **主题色与复用色集中收束（`ChogumiThemePalette`、`ChogumiColors`）。** 跨组件复用色、明暗自适应语义色（画布、卡片、描边、五态收藏色、评分星色、光学暗玻璃角标色、浅纸底与 UIKit 桥接色）统一收口至 `ChogumiThemeColorRamp` / `ChogumiThemePalette` 并经 `@Environment(\.chogumiThemePalette)` 解析；业务页面严禁散落硬编码 RGB 字面量（实时图片取色与 ID 哈希双色纹章算法除外）。
- **时间与单调倒计时（`AppTime`、`CommitClock`）。** 墙钟时间唯一经 `AppClock`（`ChogumiModel`）读取，纯日期与相对时间格式化函数必须显式接收当前时间戳与时区参数（严禁在纯函数内隐式读取 `Date()`）。前台整分钟推进的当前时刻、业务日（北京时间 UTC+8，`BangumiSite.businessDate(atMillis:)`）与放送日（UTC+4 凌晨 4 点切日，`airingNow(atMillis:)`）唯一订阅 `AppTime`，不为每个页面另起计时循环；所有待提交与撤销倒计时每帧读取单调时钟 `CommitClock.nowNanos()` 与 `CommitClock.remainingFraction(...)`，不依赖可被系统动画缩放改写的动画时长。
- **全幅沉浸头部（`ImmersiveHeroScaffold`）。** 顶部全幅头图与轮播橱窗唯一走 `ImmersiveHeroScaffold`。外层统一声明视口坐标系并锁定静止顶部安全内边距，绝不吸收 `UIRefreshControl` 展开产生的 `+60pt` 增量，确保物理顶边 `y = 0` 无漏色；静止时顶栏绝不重复显示头图标题，并配合原生 `.scrollEdgeEffectStyle(.soft, for: .top)` 与海报衍生双色溶底自然过渡。
- **统计图：画与点唯一一份几何（`TapChart`）与评分透视 26 画法唯一分派（`StatsDrawingDispatcherView`）。** 所有可点按统计图唯一走 `TapChart`（支持默认悬浮气泡与 `Callout == EmptyView` + `onSelectionChanged` 无遮挡顶栏实时读数两种模式）。绘图、点按命中与气泡锚点共享同一份计算出的几何标记集合；命中优先落于绘制矩形内、其次在扩展命中区内按距绘制矩形中心最近决胜（绝不按声明顺序），零宽或零高标记不生成命中区；密集柱图与折线图按总宽预算收敛间距并在邻点中线切分命中区，保证 100+ 密集柱仍全部保持正宽度；无障碍子节点仅对应实际绘制的标记，测量候选节点绝不进入无障碍树；评分透视主页面与模块编辑器实时预览共用唯一 `StatsDrawingDispatcherView` 覆盖全 26 种 `StatsDrawing`，持久化布局未落定前保持 `layoutLoad == .pending` 骨架态，图上所有文案与分档名走统一展示文案定义，不散落硬编码副本。
- **富文本与行内 `[mask]`。** BBCode 解析唯一经 `BBCodeParser`（`ChogumiModel`），图片与表情地址由注入的解析器提供（`ChogumiUI` 不直接依赖 `ChogumiNetwork`）。含行内表情的混排段落经 `BBCodeInlineLineBreaker.layoutBlocks` 与 `kCTTrackingAttributeName` 度量（对齐 SwiftUI `Text` 字距与排版宽度余量）：连续纯文本区间合并为原生 SwiftUI `Text` 块交由 TextKit 2 自然断行，避免按视觉行硬切产生单字孤行；含表情的混排行经 `BBCodeInlineFlowPlanner` / `BBCodeInlineFlowLayout` 保留安全越界折行，杜绝右侧裁切。行内 `[mask]` 遮罩随正文逐字自然折行并保持隐藏与揭示两态 `0.0pt` 几何恒等：纯文本行按 `BBCodeHiddenMaskAttribute(maskIndex:)` 合并同组 run 并保持相邻不同 `[mask]` 独立分隔，含行内表情的混排行由 `BBCodeInlineFlowLayout` 按连续相同 `maskIndex` 的联合 `CGRect` 统一铺设 `MaskBackdropSlot` 连续圆角遮罩带（覆盖文字、常规小表情、大尺寸 `musume` / `blake` 表情与 BMO / 文本回退词元，表情子视图隐藏态不单独绘制药丸底色以杜绝内边距断缝，揭示态关闭遮罩底带命中测试以放行内联链接点击）；同一 `[mask]` 内被块级 `[img]` / `[photo]` 切分的相邻片段采用 `BBCodeMaskMetrics.intraMaskBlockSpacing`（`ChogumiSpacing.xxs = 4pt`）紧凑衔接；行内 `[mask]` **豁免 44pt 最小触控热区外扩**，避免点击热区膨胀吞噬相邻正文或链接，同时保持清晰的点按揭示与无障碍语义。
- **按钮与控件层级（`ChogumiPrimaryButton`、`ChogumiSecondaryButton`、`ChogumiControlMetrics`）。** 常规主操作、次操作、状态页按钮与圆形玻璃图标钮统一复用共享按钮组件与度量令牌（字阶 `actionPrimary` / `actionSecondary` / `actionCompact`），严禁各页面散落手写按钮字号、最小宽高与胶囊内边距。
- **共享圆形头像人物网格与章节双色级联（`ChogumiPersonGridItem`、`EpisodeCascadeCoordinator`、`EpisodeKeycapSurface`）。** 「谁在看」面板与好友/关注列表统一复用 `ChogumiPersonGridItem`（复用 `MonoCircularAvatarView`，构造函数强制接收 `features: AppFeatures` 门控右下角评分胶囊与右上角好友角标）与 `ChogumiPersonGridLayout`；详情页章节横轨与全部章节 5 列网格统一复用四层平滑交叉渐变的 `EpisodeKeycapSurface`、`EpisodeCascadeCoordinator` 与 `.episodeKeycapStateFeedback` 双色过渡原语（前进翡翠充能 vs 后退暖琥珀退潮）。进度页列表/网格 `+1` 原位打卡统一经 `ProgressPresentation.stableOrder` 在首次非空展示即锁定条目顺序（后台同步期间不得解除锚定），仅在显式下拉刷新、切换筛选/排序/标签、原地搜索或切换账号时立刻重排并重新锁定。
- **共享滚轮横向 1:1 翻页框架、复点回顶刷新策略、嵌套水平手势避让与底部搜索坞（`ChogumiWheelPagerStage`、`ChogumiWheelSwipeController`、`ChogumiRootTabRetapPolicy`、`chogumiWheelSwipeExcluded`、`ChogumiSearchThumbDock`）。** 探索页（切换五类作品）、进度页（切换五种收藏状态）、圈子页（切换动态 / 小组 / 超展开）与全站搜索结果页（切换排序方式）严格共用同一套原生 `NavigationStack` + `.toolbar`（左上语义图标或头像 + 居中无共享背景 `WheelCapsulePicker` + 右上语义图标按钮，零顶部分割线）与共享三槽循环 1:1 横向跟手翻页舞台 `ChogumiWheelPagerStage` / `ChogumiWheelSwipeController`（`ChogumiUI`），且 2 项及以上的循环滚轮（如年代/区间筛选下的「排名 / 收藏」双排序）左右两侧均完整回绕显示并保持滑切方向一致，严禁对 2 项滚轮掏空左侧槽位或在任何业务页另起第二套 `UIPanGestureRecognizer` 翻页器、自定义顶栏；四大根标签复点底栏当前标签（`AppRouter.requestRootTabRetap(for:)`）与复点顶栏滚轮中槽（`WheelCapsulePicker.onReselectCurrent`）统一经 `ChogumiRootTabRetapPolicy` 与 `ChogumiWheelPagerScrollStore.isScrolledDown(for:)` 判定平滑回顶、短时双击回顶刷新或到顶刷新；页内横向滚动条与自定义水平交互区（影院浮雕画廊、年代药丸横轨）经 `UIScrollView` 检测与 `.chogumiWheelSwipeExcluded()` 自动向内让渡触控；含子 `Button` 的自定义水平轮播（如 `ExploreCinemaHeroView`）统一使用共享轴向锁定手势 `.chogumiHorizontalPanGesture(...)`（共享 `ChogumiHorizontalPanPolicy` 与 `ChogumiHorizontalCarouselSwipeMath`，要求外层纵向 `UIScrollView` 泛滚动识别器等待失败并保留 `28pt` 左边缘避让），严禁在轮播舞台上叠加普通 SwiftUI `.gesture(DragGesture(...))` 导致横滑被子按钮吞吃或与纵向滚动冲突。进度页搜索与全站搜索及筛选浏览严格分流——进度页原地弹出共享 `ChogumiSearchThumbDock` 实时筛选五态分区；底栏右侧搜索钮（`openContextualSearch` / `openSearch`）唯一负责唤起顶层全站搜索浮层（`SearchOverlayShellView`：探索页按 `exploreSearchAll` 偏好默认进入当前分类按标注数排序的激活搜索且收起键盘，开启后或由今日/圈子触发则进入「全部」空闲舞台并聚焦输入框）；探索页「筛选」、新番/新刊/排行胶囊、模块「全部」与分类磁贴以及作品详情标签点击统一经 `AppRouter.openBrowseSearch` 原生推入当前标签 `NavigationStack` 返回栈（`.searchBrowse` 独立浏览子页）；探索页模块编辑器经 `SearchFilterSheetController` 直接复用唯一 `SearchFilterSheetView`。
- **探索页用户可见文案统一称「模块」、已启用模块失败可见与零按钮原生整理。** 探索页与搜索页全部面向用户的文案统一使用「模块」（严禁出现「货架」）；探索页模块仅在已确认空结果（`.ready([])`）时隐藏，冷缓存遇网络/服务端失败（`.failed`）时必须保留模块标题与内联重试条（`ExploreInlineShelfFailureView`），严禁将已启用模块静默折叠为 `EmptyView()`；制作公司标志经 `ExploreLogoTrimmer` 裁除大片白边后承托于纯白底板（`ExploreCompanyLogoPlateView`），缺图或失败回退中性图片图标且人物封面地址经 SQLite 跨冷启动缓存；探索页模块整理采用原生 `List` + `.environment(\.editMode, .constant(.active))` + `.deleteDisabled(true)` + `.onMove` + `.swipeActions` + 底部撤销胶囊，严禁堆叠每行上下移动或删除按钮。
- **内容阅读与策展三件套、统一 BBCode 编辑器、独立块级插件与 HIG 排版常数（`ChogumiReplyThumbDock`、`ChogumiComposerSheet`、`ChogumiSmileyPicker`、`BBCodeBlockPlugin`、`ChogumiReadingMetrics`、`ChogumiBinarySlidingSwitch`、`ReaderPresentation`）。** 话题详情（`.topic`）、日志长评（`.blog`）、目录留言（`.index`）、单集讨论（`.episode`）与动态详情统一复用 `FloorReadingCache`（两级缓存楼层投影与 `resolveQuoteTargets` 引用反查，禁止在视图 `body` 计算属性内实时重算）、`ReaderReplyComposerStore`（将草稿正文隔离在模态弹窗叶子视图 `ReplyDockComposerSheetContent` 内，底部收拢态圆钮仅订阅布尔 `hasUnsentDraft`，父级阅读页禁止读取草稿 `text`）、`ReaderFloorAnchorController`（楼中楼两阶段定位、正向大幅增高重锚、吸收自身滚动回声、用户 `onScrollPhaseChange` 立即让权且单 `focusPostId` 仅消费一次）、`ChogumiCommentFloorView` + `CommentFloorExpansionStore`（`LazyVStack` 的 `ForEach` 直接遍历 `reading.replies` / `reading.floors` 并以单层定形容器包裹分隔线与楼层，避免变子数慢路径）+ 折叠式底部液态玻璃回复拇指坞 `ChogumiReplyThumbDock`（`ReaderReplyComposerState.isExpanded` 默认恒为 `false`，常态仅于右下角呈现单枚圆形撰写钮，点击或轻点指定楼层后经 `LoginGate` 由挂载于滚动容器外侧的 `.chogumiReplyComposerSheet(...)` 拉起全应用唯一的 `ChogumiComposerSheet`，取消与提交关闭前统一经 `teardownInputSession` 注销输入焦点，底层滚动容器施加 `.ignoresSafeArea(.keyboard, edges: .bottom)` 且不挂 `.scrollDismissesKeyboard` 以防弹窗键盘收放触发跳楼；同步覆盖自发楼层编辑、小组发新帖、发动态与角色/人物留言，清空正文强制经破坏性 `confirmationDialog` 二次确认；全应用所有 `.confirmationDialog` 与 `.popover` 必须直接挂载在对应的具体触发按钮、菜单、气泡、列表行或楼层 `1×1` 手指触点锚视图上，严禁挂载在外层全屏 `Form` / `List` / `Group` / `ZStack` / `VStack` 或无约束 `Color.clear` 容器上，由 `tools/guards/check_shared_primitives.py` 锁定；配合 `.safeAreaInset(edge: .bottom, spacing: 0)` 与 `.scrollEdgeEffectHidden(true, for: .bottom)`，严禁在阅读页使用全宽 `.safeAreaBar(edge: .bottom)` 模糊遮罩或常驻左侧宽输入框）。社区自制组件（如贴贴投票 `/dev/app/3792`）以独立模组经 `BBCodeBlockPlugin` 注入 `BBCodeView`，绝不写入核心渲染器。全社区与阅读页面的侧边距、行距、字距、段距与楼层节奏唯一引用 `ChogumiReadingMetrics` 常数真源。贴贴能力唯一经 `reactionsOf(surface:)` 派生（话题与单集 12 枚 `commonReactions`，日志与目录留言恒为空数组）。目录详情（`.index`）顶栏收藏入口唯一经 `IndexDetailsBo.canToggleCollection`（`!isOwn`）与 `IndexDetailsPresentation.showsCollectControl(for:)` 门控（自建目录隐藏收藏入口并阻断收藏写操作），二元切换「收录 / 留言」唯一采用原生双段滑动控件 `ChogumiBinarySlidingSwitch`（严禁改用三槽循环滚轮 `WheelCapsulePicker` / `ChogumiWheelPagerStage`），7 类收录对象唯一经 `IndexDetailsPresentation` 区分 3 种真实媒体形态（作品 3:4 海报、角色/人物正圆头像、章节/日志/话题无图纯排），自己目录的评语修改与 `O(n²)` 最小编辑拖拽重排经串行队列与 5 分钟 15 次编辑配额守卫协调，失败原地回滚并重拉服务端真源。
- **人机验证内嵌容器（`TurnstileChallengeMessage`、`TurnstileChallengeSheet`）。** Cloudflare Turnstile 的 `300×65pt` 验证部件须承载于对称留白后的 `TurnstileChallengeMessage.widgetFrameWidth × widgetFrameHeight`（`304×73pt`）`WKWebView` 内；HTML 视口固定声明 `width=device-width, initial-scale=1.0, user-scalable=no`，外层容器置 `line-height: 0; font-size: 0` 且 `#widget iframe { display: block; }` 消除基线行盒偏移，UIKit 侧固定设置 `webView.scrollView.contentInsetAdjustmentBehavior = .never` 防止半屏安全区挤裁外框描边。
- **静态架构与 UI 契约门禁（`tools/guards/`）。** 凡负责人拍板定案的视觉、交互与共享原语规则，必须在同一 PR 内同步写入 `tools/guards/` 静态门禁（附 Python 单测）与 Swift 回归测试，并经 `./tools/ci/check.sh` 零违例通过，从工具层杜绝第二套平行写法与回退。
- **视觉、材质与动效细则。** Dynamic Type 8 级字阶、三级按钮层级、整页状态机、连续同心圆角、Liquid Glass、分角色动效曲线与空态规则统一以 [iOS 26 界面与交互规范](design/ios-ui-system.md) 为准。

## 列表状态与导航解耦

- **列表项跨滚出状态存在列表之上。** 懒加载容器（`LazyVStack`、`LazyVGrid`、`List`）中滚出视口的行会被销毁重建。所有影响高度或交互持续性的状态——展开/折叠态、BBCode 已揭示 `[mask]` 集合、异步图片已解析尺寸（缓存宽高比以防回滚跳动循环）、以及单次进场已播标记——必须提升至列表之上，按稳定定长 ID（条目 ID、楼层 ID 或内容摘要，绝不用正文全文）键控持有；骨架占位与真内容共用同一布局框架，滚回首帧高度与离开时一致。
- **路由、过渡策略与 URL 解析唯一收口。** 站内强类型路由唯一定义在 `InAppRoute`（`ChogumiModel`）；bgm.tv 系链接正反拼装与解析唯一收口于 `BgmWeb`（`ChogumiNetwork`，含 `BgmWeb.parseInAppRoute(_:)`），别处禁止手写或解析 `bgm.tv` / `lain.bgm.tv` 地址；导航返回栈与路由调度唯一由 App 壳层 `AppRouter` 持有并向下注入（严禁在 `AppRouteDestination` 或 `*NavigationActions` 闭包签名中混入过渡源载荷），页面级过渡与减弱动态效果降级唯一经 `ChogumiTransitionPolicy`（`ChogumiUI`）解析，不在业务子页散落独立转场分支：同栈离散竖版作品卡与完整人物网格卡（`ChogumiPersonGridItem` 显式传入 `.mono(type:id:)` 的外层 `VStack`，严禁挂在裸 `1:1` 正圆头像或 `<= 48pt` 行内迷你缩略图上）通过 `Button` 外侧且 `.subjectCollectionContextMenu` / `.contextMenu` 之前的 `.chogumiCardZoomSource`（默认 `background: nil` 保持透明，仅自带实底卡显式传入底色）或透明外置标题卡专用的 `.chogumiCardZoomTouchScope` + 内层不透明海报 `.chogumiCardZoomPosterAnchor`，配合按分标签 `expectedNamespace` 隔离的零干扰 `TouchDownRecognizer` + `ChogumiPushZoomRegistry` 与目标页 `.containerBackground(..., for: .navigation)` 瞬态配对 `.chogumiPushZoomDestination`（`.cardExpand`），驱动作品详情（`SubjectDetailScreen`）与角色/人物详情（`MonoScreen`）连续展开与下拉归位，纯文本链接、行内小图、搜索浮层、侧栏及开启减弱动态时自动走原生 120Hz `NavigationStack` 压栈（配合 `SubjectCoverHintCache` / `MonoPortraitHintCache` 与已解码内存缓存首帧零闪烁直出，筛选浏览 `.searchBrowse` 恒走同栈原生压栈）；模态锚定 `.navigationTransition(.zoom)` 统一经 `.chogumiAnchoredSheetTransition` 服务可见控件触发的 `.sheet` 与个人主页生涯大卡 `.fullScreenCover`（全局图片查看器保持 `.overFullScreen` 英雄浮层）；全屏登录覆层（`LaunchFlowCoordinatorView` + `LoginScreen`）唯一在 `if isLoginPresented` 外层包裹 `ZStack { ... }.ignoresSafeArea(.all)`（阻断第三方输入法 XPC 握手期间的 `.keyboard` 安全区布局重入，经 `CoverWallMotionPolicy.resolvedContainerSafeAreaInsets` / `resolvedBottomStageInset` 还原前景安全边距，`.offset(y:)` 子树内部严禁再对 `.container` 或 `.all` 调用 `.ignoresSafeArea`），背景海报列经 `Equatable` 的 `CoverWallColumnStripView` 隔离 120Hz `TimelineView` 相位推进（仅更新 3 列 `offsetY` 而不重算海报子树），由 `CoverWallMotionPolicy.loginPresentationTransition(reducedMotion:viewportHeight:)` 与 `FullScreenCoverSlideModifier`（`.geometryGroup()` 包裹整屏物理视口刚体纵向滑动，减弱动态退回 `.opacity`）配合非 `@Observable` 运行时 `LoginKeyboardRuntime`、异步合并派发的 `UIResponder.keyboardWillChangeFrameNotification` / `keyboardWillHideNotification` + `CoverWallMotionPolicy.keyboardBottomOverlap`、`LoginKeyboardOverlapState` 软键盘焦点交接稳定器、表单滚动区 `.scrollDismissesKeyboard(.never)`（防止切入更高第三方输入法夹紧卡片高度时内部滚动误触发收起键盘）、场景失活前（`UIScene.willDeactivateNotification`）同步注销 `UIResponder.resignFirstResponder` + `resetForSceneDeactivation()`（防止跨应用切换返回时第三方输入法扩展与系统安全键盘争抢 `UIKeyboardTaskQueue` 死锁，同时完整保留展开态与已输入文本）以及与 `SettingsNetworkView` 共用的单实例原生 UIKit 输入原语 `ChogumiFormTextField` + 非 `@Observable` `ChogumiFormFocusGroup`（底层 `UITextField.isSecureTextEntry` 永久保持 `false`，密文字段由 `ChogumiMaskedTextBuffer` 在应用内原地无损切换圆点视觉掩码与明文态并阻断密文态拷贝/剪切/拖拽/写作工具与脱敏 VoiceOver、保护 `markedTextRange` 预编辑组合态、凭据与密文字段经 `suppressesPasswordAutoFill` 统一映射为 `.oneTimeCode` 抑制 iOS 27.2+ 密码自动填充启发式挂载，全链路禁用 SwiftUI `TextField` / `SecureField` / `@FocusState`、UIKit `isSecureTextEntry = true`、`.asciiCapable`、凭据 `textContentType` 与重写 `textInputMode` / 查询 `activeInputModes`）驱动；全应用任何置于 `ToolbarItem(placement: .principal)` 内的原生分段 `Picker` 统一挂载 `.chogumiNavigationSegmentedPicker(width:)` 预留顶部光学净空，确保交互式右滑返回期间胶囊顶缘高光不被导航栏顶边界裁切；全站搜索浮层采用 `1:1` 零缩放背景散焦（`defocusTargetScale = 1.0`，并在 `.progressiveDefocus` 后紧接 `.ignoresSafeArea()` 覆盖状态栏与灵动岛）与 `GlassEffectContainer(spacing: SearchOverlayMetrics.dockGlassMergeSpacing)`（`ChogumiSpacing.xs = 8pt < 12pt` 静息间距，收放融合且静息干净分离）尾缘液态玻璃胶囊双向收放；进度页行内搜索采用 `.safeAreaInset(edge: .bottom, spacing: 0)` 配全状态 `.scrollEdgeEffectHidden(..., for: .bottom)` 与同步零动画 `UITabBar` 交接；页内视图切换、分段切签与多分区舞台统一以零缩放 `inPlaceFadeTransition` 配 `ChogumiMotion.stageCrossfade` 原位交叉淡变。
- **模块边界与业务页面零直接依赖。** `ChogumiUI` 仅依赖 `ChogumiModel`（严禁 import `ChogumiNetwork` 或 `ChogumiData`），并同时面向 iOS 26 与 macOS 26 编译。各业务页面只接收领域状态与语义动作回调，彼此不直接引用具体页面类型、不互相构造路由或持有对方状态，跳转编排唯一落在 App 壳层。

## 原型与验收铁律

- **原型交付前先过规范。** 新界面与交互原型给负责人审看之前，必须逐条对照本规范与 [iOS 26 界面与交互规范](design/ios-ui-system.md) 自检（核对零胶囊汤、无 `.rounded`、无中点分隔符、无多余成功提示、未读态不拿默认值顶替、全幅头部不重名与底部拇指热区对位）。
- **共享组件改动覆盖全部调用方。** 修改 `ChogumiUI` 共享原语或跨页排版组件时，提交前必须清点并验证每一类调用方（含列表、网格、详情、空态、深浅两色与大字号），确认签名与排版在全部调用点均成立。
- **零死代码、零告警与文本纪律。** 保持双平台 `treatAllWarnings(as: .error)` 与 Swift 6 严格并发零告警、零未引用死代码、零测试专用生产开关、测试内零 `Task.sleep`；代码、注释、commit 与文档严禁提及任何其他同类第三方客户端名称，严禁写入单号、PR 号或「以前……现在……」等过程文字（来历与复盘只记在 [LESSONS.md](../LESSONS.md)）。

## 一次改动里有什么

| 规则 | 审阅时看什么 |
|---|---|
| 只做目标需要的事。 | 每处行为变化都有理由；顺手的重构、额外的功能分开列，攒成一个 PR 时正文逐件写。 |
| 先找已有的实现，再动手写。 | 动手前在 `ChogumiModel` / `ChogumiData` / `ChogumiUI` 里找同一种能力，不新写一份。 |
| 先核准系统原生能力，不手搓底层黑科技。 | 用到 iOS 26+ 修饰器、栏位、模糊或刷新时，对照本机 Xcode `AdditionalDocumentation` 与 Apple 官方文档核实层级与约束，用纯正原生 API 实现。 |
| 注释、commit、文档只说现在是什么、为什么，不说来历。 | 没有「以前……现在……」，没有单号、PR 号这类过程说法；来历只记在 [LESSONS.md](../LESSONS.md)。 |
| 不提其他同类客户端项目的名字。 | PR 正文、commit、代码注释、文档都不提。 |

## 测试

`Packages/ChogumiKit` 已包含四个测试目标（`ChogumiModelTests`、`ChogumiNetworkTests`、`ChogumiDataTests`、`ChogumiUITests`），通过 `swift test --package-path Packages/ChogumiKit` 运行；App target 的 `Chogumi.xcscheme` `TestAction` 仍为空。新增或维护测试时：

- 测试放在该 target 对应的 `Tests/<TargetName>Tests/` 下（SPM 按约定自动发现），用 XCTest。
- 新回归测试要先在改动之前的代码上红一次，红的是它名字说的那个行为，PR 里贴那一行失败原文；恢复后绿。
- 等待条件要单调，不用 `sleep` 掩盖时序问题；假的网络响应要和真实接口的必填字段一致。
- 截图、录屏是给人看的，不算测试；默认不跑、不计数。

## 验收标准

合并前每一项都要有答案，写在 PR 正文「怎么验证」里；跑的写跑了什么、在哪个提交上，没跑的写「没跑」，不省略。

1. **回退测试。** 有测试目标的改动，新回归测试在改动之前的代码上红过，PR 引用那一行；恢复后绿。
2. **本地检查。** 在要合的那个提交上跑 `xcodebuild build` 与 `swift test --package-path Packages/ChogumiKit`（见 [流程](dev/workflow.md)「本地构建与测试」）；若涉及 App 测试目标则同时跑 `xcodebuild test`。PR 写明在哪个提交上跑的、结果如何。
3. **没跑的写没跑。** 模拟器上的人工检查、真机、真实接口请求，逐项写跑了还是没跑。
4. **合并的是审过的那个 head。** 审过之后又推了提交，重新审；合并时核对 head sha；squash，删分支。
