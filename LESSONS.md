# 教训（错题本）

Chogumi iOS 的代码由 agent 写、审、合。每批合入之后复盘一次（怎么做见 [docs/dev/workflow.md](docs/dev/workflow.md)「复盘」），
只找三种事：**返修的**（同一处第二次改）、**不该合的**、**验证太糙的**（没跑的写成跑了、红的那一行没贴、推断当成事实）。
每找到一件记一条：一句规则，为什么，然后是证据——出事的地方与后果、修好的地方；做对的例子标 Done right。
「Seen N×」数的是它在几个不同日子的复盘里出现过；到 3 次就搬进 [docs/code-standards.md](docs/code-standards.md) 或
[docs/dev/workflow.md](docs/dev/workflow.md)，这里只留一行指过去。改代码之前先读这里。

一条的样子：

> **一句话规则。** 一两句为什么。
> - 出事：#PR 或提交，后果
> - 修好：#PR
> - Done right：照这个来的例子
> - Seen N×（日期，日期）

## 在看的

> **底栏的紧凑宽度只作用于标签栏，内容宿主恢复窗口宽度。不要直接读取未设置的 UIKit 覆盖值。**
> - 出事：#20 首次启用 iPad 时，系统标签栏与页面分类挤在顶部。改用底栏后，冷启动时读取尚未写入的宽度覆盖值触发 UIKit 异常。
> - 修好：标签栏与内容分别设置宽度类别，不回读覆盖值。共享组件门禁检查两处写入并拦截直接读取。
> - Done right：横屏冷启动后打开条目与帖子，点击回复、退出登录页，再旋转并返回，核对底栏和右下角按钮。
> - Seen 1×（2027-01-02）

> **组件记录按组件编号去重，原站摘要只用来匹配未映射的副本。** 同一个人同秒连发两条相同内容时，连原站编号也可能相同。
> - 出事：#19 的同文回归中，记录 8 覆盖了记录 7，引用失效，第二条消息也无法确认。
> - 修好：分开索引原站副本和组件编号，摘要冲突时给列表键追加组件编号。独立保存原始摘要用于过滤原站回读。
> - Done right：验证正序、倒序、重放、同文回执、编辑及撤回后另一条记录的引用和列表键。
> - Seen 1×（2026-12-27）

> **发件箱在写请求发出前才进入回执跟踪，账号核验失败仍可重试。** 核验和提交都可能超时，单看错误类型无法区分消息是否已发出。
> - 出事：#19 先标记待确认再核验账号，核验超时后用户只能核对一条从未提交的消息。
> - 修好：将跟踪基线落盘放到网页提交的发送前回调中，使用当时的账号和最新草稿。提交超时保持只读核对。
> - Done right：同一条消息依次模拟核验超时、断连和提交超时，检查持久化后重试资格、新草稿与请求次数。
> - Seen 1×（2026-12-27）

> **同一草稿里的每个提及标记只对应一个账号。** 昵称不唯一，后选的同名用户不能接管先前的提及。
> - 出事：#19 以昵称覆盖 UID，同名用户依次选 7、8、7，三处提及都发给 7。
> - 修好：同名冲突时给新标记附加 UID，保存原昵称，发送时一次遍历草稿还原选定的账号和昵称。
> - Done right：验证旧草稿解码、同名交替插入、恢复后发送、删去首个标记和下一条草稿。
> - Seen 1×（2026-12-27）

> **公开聊天室按组件编号跟踪修改，原始摘要只从未编辑的记录取。** 原站会复用同秒编号。把改过的正文当作原文，回读时可能重新显示已撤回的内容，也可能覆盖另一条同文发言。
> - 出事：#19 接入编辑时，`testEditMatchingAnotherMessageInTheSameSecondKeepsBothTargetsDistinct` 只找到一条，`testRestoringOriginalTextKeepsUnrelatedSiteMessageInTheSameSecond` 丢失同秒的另一条原站消息。
> - 修好：已编辑版的摘要包含组件编号。原文未知时只按来源过滤未映射的原站副本。已知原文时保留首次摘要，随历史窗口淘汰。
> - Done right：覆盖首次加载已是编辑版、再次修改、改回原文、撤回及原站回读。另测组件首批消息挤出原站历史后仍可向前翻页。
> - Seen 1×（2026-12-26）。

> **聊天列表的滚动位置由视图独持，系统写回偏移不能再次触发贴底。** 输入栏伸缩交给尺寸锚点，只有内容边界变化后仍有空隙或遮挡，才在下一轮按实测位置补齐。
> - 出事：#19 的 0.2.8（15）发送长图时，附件收起和待发气泡插入同时发生。主线程在滚动请求与可观察的阅读位置回写之间循环，发送指示仍转动，表情和整页触摸停住。
> - 修好：列表独持滚动位置，阅读器单向下发定位。移除输入栏每帧强制滚到底部的指令，合并布局回调后再核对底边。
> - Done right：用复现时的视口数据覆盖附件收起、偏移回写、图片撑高和短列表。在离线聊天室分别暂停上传和发言回执，操作表情并核对连续两条的内容。
> - Seen 1×（2026-12-26）。

> **引用回位要在长列表上逐层核对屏内坐标。** 惰性列表重新估高会让同一条消息的内容坐标漂移，只验证能找到消息或最终回到底部都会漏掉中间层错位。
> - 出事：#19 的聊天室引用、时间和编辑栏各自排版，初次回跳也只记一条可见消息。接入时用 334 条消息放大两档复测，中间层一度偏移 333 点，末层却能正常贴底。
> - 修好：`2fa796d` 把引用、正文和时间放在同一气泡，编辑器共用引用摘要。以视口实测值逐层回位，首次贴底与输入栏伸缩分开处理。核对了共用气泡和输入行的私信页面，保留私信的正文布局和操作。
> - Done right：`DollarsChatTests` 覆盖邻行回退、到达新消息和连续回退。模拟器在默认与放大两档字号下核对首次贴底、两次回位和右滑回复。
> - Seen 1×（2026-12-24）。

> **编辑区只允许本次已保存的发送清理自己那一份。** 上传期间允许继续编辑，回执可能在下一条内容写好后才到。
> - 出事：#19 监听发送完成后清除附件，可能把新选的图片一起清除。
> - 修好：`2fa796d` 先写入待确认内容，按编辑版本清理草稿，按附件身份清理媒体。失败、迟到回执和旧消息重发不会清空下一条。
> - Done right：模拟器用延迟上传与回读，在提交前后连续更换附件并修改文字、引用。单测另覆盖写入失败和同文重发。
> - Seen 1×（2026-12-24）。

> **跨来源处理删除时，要把删除前后两种回读顺序都测到。** 删除通知没有正文，按完整正文去重会漏掉原站副本。
> - 出事：#19 先从原站读到的消息在组件删除后依然可见，先收到删除再回读原站也会使内容重新出现。
> - 修好：已映射的消息按删除前的摘要识别，未映射的副本按原站编号、作者和时间识别。删除记录在当前历史窗口内有效。
> - Done right：`DollarsTests` 同时覆盖重复删除、原站重叠回读、同秒同号的另一条发言和不同作者。
> - Seen 1×（2026-12-24）。

> **检查聊天摘要时要覆盖网站的真实标记、被遮住的正文和自己发出的消息。** 摘要和气泡走不同的显示路径。
> - 出事：Re:Dollars 的查找结果露出 `[user=…]`，自己的回应也排到了左侧。首次选择服务期间还可能先请求原站，遇到网页会话失效时中断后续同步。
> - 修好：`DollarsMessage.preview` 先隐藏剧透，再转换提及。回应滚动区按发言方向对齐。`DollarsScreen` 按前台状态和服务选择启动读取。用 `DollarsTests` 加模拟器的查找、引用和重启恢复检查。
> - Seen 1×（2026-12-24）

> **聊天窗口要用超过一屏的消息验证键盘避让。** 只设置初始位置和短内容对齐，不能保证底栏变高后末条消息仍可见。
> - 出事：Dollars 打开键盘时输入栏遮住末条消息，表情面板也能复现。
> - 修好：`DollarsStream` 只在贴底时将尺寸变化锚定到底部。检查末条消息与输入栏的间距，也检查上翻阅读时的可见行。
> - Seen 1×（2026-12-22）

> **从只给 UID 的消息打开主页，先核实资料接口接受的用户名。** 设置过自定义用户名的账号，用 UID 请求 v0 和 p1 用户资料会得到 404。
> - 出事：Dollars 头像能跳转，部分用户的主页显示「未找到内容」。
> - 修好：`UserRepository` 在共享的资料请求里经公开主页解析用户名并核对 UID。回归覆盖自定义用户名、数字用户名、缓存命中与错误跳转。
> - Seen 1×（2026-12-22）

> **测量富文本栏宽时，外框必须能收窄到父容器给出的宽度。** 图片占位和缓存图片都有固定尺寸，只设 `maxWidth: .infinity` 会让子图反过来决定栏宽。
> - 出事：好友动态正文只有 314pt，图片组却把 350pt 的初始宽度回传给正文，连同发布时间一起超出屏幕。
> - 修好：`BBCodeImageWidthMeasurementModifier` 对通栏图片组显式设置 `minWidth: 0`，私信气泡仍按内容取宽。回归测试用 `ImageRenderer.proposedSize` 检查占位、长图、引用和多图向父容器报告的宽度。
> - Seen 1×（2026-12-21）

> **全幅封面要分别核对下拉顶边、缩放源和快速返回路径。** 矩形封面无需裁切，不能因为圆角为零而跳过转场注册。根页重新接到点击时，旧详情的路径可能还没回写。
> - 出事：流幕验收时，下拉刷新露出整块底色，点封面变成侧推，连续打开作品后返回还会看到上一个详情。
> - 修好：流幕沿用详情页贴顶几何并还原静止顶栏偏移，全幅缩放源显式传 nil。探索根页发起的同栈跳转沿用裁切旧路径后重推的流程，详情内跳转保留原有层级。复查其余缩放卡和详情头图，未发现相同的零圆角或下拉偏移问题。
> - Seen 1×（2026-12-18）

> **先确认读取成功，再允许覆盖本地数据。**
> - 出事：7ec6b44 将草稿读取失败视为空稿，关闭编辑器时删除原稿。收藏和逐集分页缺字段时也会用空分区覆盖缓存。旧账号清理漏看最近同步与进度写入。
> - 修好：草稿恢复区分失败与成功无稿，分区替换前严格解码。账号活动随写入落盘，淘汰时在会话锁内复核。
> - Done right：草稿读故障后退出、损坏的分页响应、数据库重开与清理中换号测试。
> - Seen 1×（2026-12-19）

> **筛选恢复保留原始数据和游标，展示与已读事件按当前条件重新判断。**
> - 出事：7ec6b44 恢复旧展示结果导致已屏蔽用户重现，刷新中切换条件还会丢游标。同名私信在身份校验前就发出已读事件。
> - 修好：保留可编辑的完整分页快照，切回时重算展示。跳过身份不明的未读候选，确认匹配后再广播。
> - Seen 1×（2026-12-19）

> **取消须走提交收尾，只有发起者退出才允许共享请求的其他等待者接手。**
> - 出事：7ec6b44 收藏取消后未清理在途状态，相同操作无法重试。底层持续取消还会触发共享请求无限重发。
> - 修好：收藏在条目锁内回读，按序号撤下叠加。共享请求使用独立信号区分发起者退出与底层取消。
> - Seen 1×（2026-12-19）

> **补滚结束前核对实际落点，断行复用字素边界，短评展开态跟随内容，双卡轮播用拖动方向确定邻居。**
> - 出事：#13–#16 合后审阅发现补滚期间第二张图片增高会丢失校正，长段落逐行从头扫描，双卡反向拖动时目标移出画廊，短评重建继承旧展开态，列表与预览还会给同一作品生成不同的缺省标题。
> - 修好：高亮楼层上报可见性，末次校正留在同一代挂起期内。度量时一次记录字素边界。双卡按水平拖动确定顺序。收藏快照更新时清理失效的展开态，预览复用列表投影。
> - Done right：`ReaderFloorAnchorController`、`BBCodeInlineLineBreaker.TextBoundaries`、`ExplorePresentation.cinemaSlideDelta`、`UserCollectionCommentExpansion`、`UserCollectionListRowPresentation.project`。
> - Seen 1×（2026-12-18）

> **多声优聚合与领域函数改名必须同步清扫文档旧符号、保持缩放配对目标不变且禁止在 `for ... in` 头部内联尾随闭包；列表短评 3 行折叠严禁用固定每行字数估算，须按实测排版高度复用 `CollapsibleTextBlock.isTruncatable`；原生 `.contextMenu` 短评预览卡必须显式转发主题与媒体环境以兼容应用内深色覆写。** 在开启 `treatAllWarnings(as: .error)` 的 Swift 6 目标中，把尾随闭包直接写在 `for item in items.map { ... }` 语句头会触发编译告警直接导致测试构建失败；替换 `characterVoiceActor(_:)` 等共享领域函数而未同步排查 `docs/dev/guide.md` 与 `docs/design/ios-ui-system.md` 会立即造成文档符号漂移；路由层补充来源作品 `sourceSubjectId` 若混入 `ChogumiPushZoomTarget.mono(type:id:)` 会打断同栈卡片缩放配对；在列表行用固定每行字数（如 `ceil(60 / 24) == 3`）判定是否显示「展开」却无条件挂 `.lineLimit(3)`，在无障碍大字号或窄屏下会把超过 3 行的短评永久截断且无展开入口；而 `.contextMenu { ... } preview: { ... }` 的 UIKit 预览宿主不会自动继承应用内覆写的主题与图片环境，必须显式透传 `chogumiThemePalette` / `chogumiImageProvider` / `chogumiMediaURLResolver` 并以 100% 不透明 `ChogumiColors.elevated` 铺底，同时列表行内「展开 / 收起」须调用 `clearTouchDown()` 避免干扰卡片触点状态。
> - 出事：社区反馈角色多位声优仅展示首位且作品页无法展开全部 CV、收藏页缺少列表短评模式与网格短评预览；本轮实现验证阶段，`swift test` 在 `B32MonoPresentationTests.swift:1141` 检出 `for ... in` 语句头内联尾随闭包告警，审阅检出 `docs/dev/guide.md:33` 残留已退役函数名 `characterVoiceActor` 及 `docs/design/ios-ui-system.md` 待同步；PR #16 Codex 审查（P2）进一步检出 `UserCollectionListRowPresentation.needsCommentFold` 用固定每行 24 字估算折叠，导致大字号下 60 字中文短评被 `.lineLimit(3)` 截断却不显示「展开」按钮。
> - 修好：新增单一真源 `ChogumiModel.characterVoiceActors(_:preferredSubjectId:)`（排除 `.real` 真人演员、按来源作品置顶并保留 `cast.summary`）、单枚克制头图 CV 胶囊配 `[.medium, .large]` `MonoVoiceActorsSheet` 及 `SubjectPeopleScreen` 既有 `CV +N` 原生 `Menu`（保持 `ChogumiPushZoomTarget.mono(type:id:)` 不变）；提取 `B32MonoPresentationTests.swift` 中间绑定消除告警；新增共享 `AppPreferencesSnapshot.showListComments` 同步设置、进度与收藏三处入口，落地 `UserCollectionsScreen` `56×75pt` 紧凑无框编辑列表（移除固定字数 `needsCommentFold`，改为 `UserCollectionListCommentBlock` 双 `.onGeometryChange` 绑定 `(text, isExpanded, dynamicTypeSize, width, height)` 经 `UserCollectionListRowPresentation.showsCommentFoldToggle` 委托 `CollapsibleTextBlock.isTruncatable` 实测折叠、`clearTouchDown()` 行内展开、3 标签上限、零中点、零空占位）、`EditorialProgressCardView` 零位移底部 1 行短评摘录，以及 `SubjectPosterContextMenuModifier` 转发主题/图片环境的 100% 不透明 `SubjectCollectionCommentPreviewCard`；同步更新 `docs/code-standards.md`、`docs/dev/guide.md` 与 `docs/design/ios-ui-system.md`，并由 5 份静态门禁、全量单测及 `iOS 27.2` 浅色/深色/应用内深色覆写模拟器实测锁死。
> - Done right：`ChogumiModel.characterVoiceActors(_:preferredSubjectId:)`、`MonoHeroStageView` / `MonoVoiceActorsSheet`、`SubjectPeopleScreen`、`UserCollectionCommentMeasurement` + `UserCollectionListRowPresentation.showsCommentFoldToggle` + `UserCollectionListCommentBlock`、`SubjectPosterContextMenuModifier` + `SubjectCollectionCommentPreviewCard`、`EditorialProgressCardView`、`AppPreferencesSnapshot.showListComments`
> - Seen 1×（2026-12-13）

> **可触发游客登录的模态弹窗必须观察 `isLoginPresentationRequested` 并在请求时立即退场，严禁在 `!isAuthenticated` 分支内嵌套同步 `LoginGate.run`；楼层锚定首轮高度变化须传入 `previousHeight` 并在 `isScrollActionPending` 期间完成有界补滚与 50ms 回声吸收，同时覆盖全部兄弟留言列表的排序让权与定形行；透明外置标题作品卡的缩放锚点与上下文菜单必须严格限定在不透明海报按钮上。** `LaunchFlowCoordinatorView` 将 `LoginScreen` 渲染在根层 `ZStack`（低于 UIKit 模态 `.sheet`），若未在 `isLoginPresentationRequested` 为真时收起动态详情/发动态弹窗，游客点回复或贴贴后登录页会隐藏在弹窗背后；同步的 `LoginGate.run` 放进 `!isAuthenticated` 分支会让内部闭包成为永不可达死代码。`ReaderFloorAnchorState` 首轮丢弃 `oldHeight` 会把首次大幅图片增高（如 `+800pt`）误判为 `+4pt` 错过两阶段重锚、把首次负向回声（如 `-913pt`）误判为正向触发多余补滚；在清除 `isScrollActionPending` 之后才发补滚会让补滚自身的 `LazyVStack` 回声失去 50ms 吸收保护；`IndexScreen` 漏取消排序/筛选锚定、`MonoScreen` 与 `SubjectCommunitySectionView` 残留 `enumerated()` 变子数行或未缓存 `commentReading` 同样埋下回弹与跳楼隐患。将 `.chogumiCardZoomSource`、`ChogumiTactileKeyButtonStyle` 或 `.subjectCollectionContextMenu` 挂在包裹「不透明 `SubjectPoster` + 透明标题/页脚区」的外层容器上，会把透明像素送进 UIKit 长按浮起底板，引发阴影渗入文字、形变期虚幻圆角框与 0.75s 落位单帧跳变。
> - 出事：#11 合后审阅检出游客在 `TimelineDetailSheetView` 点击回复/贴贴时 `LoginScreen` 被弹窗遮挡且 `TimelineViewModel.selectFeedScope` / `selectDetailReplyTarget` 含两处不可达 `LoginGate.run` 闭包；#13 合后审阅检出 5 个阅读页漏传 `previousHeight`、`ReaderFloorAnchorController.execute` 在清空 `isScrollActionPending` 后才发补滚、`IndexScreen` 切排序/筛选未取消锚定，以及 `MonoScreen` / `SubjectCommunitySectionView` 兄弟遗漏；用户实机录屏（`UserCollectionsScreen` 3 列收藏网格长按「日常」）复现长按抬起时透明 2 行标题区被阴影穿透并在 ~0.75s 形变落位时发生单帧阴影裁切跳变，清查波及 8 个文件共 9 处透明标题作品卡。
> - 修好：`TimelineFeedView` 与 `UserTimelineScreen` 接入 `.onChange(of: container.isLoginPresentationRequested)` 收起详情与发动态弹窗，`TimelineViewModel` 改为无条件走 `makeLoginGate().run`；`ReaderFloorAnchorState` / `ReaderFloorAnchorController` 补齐 `previousHeight` 基线与 `consumePendingPositiveGrowth(generation:)`（在保持 `isScrollActionPending == true` 时完成有界单次补滚 + 50ms 回声吸收再调用 `markScrollActionCompleted`），全部 5 个阅读页透传 `previousHeight`，`IndexScreen` 切 `commentSort` / `commentCreatorOnly` 调用 `floorAnchorController.cancel()`，`MonoViewModel` 接入 `FloorReadingCache`、`MonoScreen` 补齐 `.ignoresSafeArea(.keyboard, edges: .bottom)` 且 `MonoSecondaryViewsAndSheets` / `SubjectCommunitySectionView` 改为定形单视图 `LazyVStack` 行；`UserCollectionsScreen` 与其余 7 个文件的全部 9 处透明标题作品卡统一将 `.chogumiCardZoomPosterAnchor` 与 `.subjectCollectionContextMenu` 限定于内层不透明海报 `.plain` 按钮（外层仅持 `.chogumiCardZoomTouchScope`、标题/页脚拆为兄弟 `.plain` 按钮），更新 `SubjectPoster.swift` 契约注释；全部由 `check_community_suite.py`、`check_reader_suite.py`、`check_transitions.py`（T5/T8）、`check_profile_suite.py`、`ReaderPresentationTests`（零 `Task.sleep` 虚拟时钟）及临时 `iOS 27.2` 模拟器实测（`ProgressPosterGridView` 与 `UserCollectionsScreen` 长按 `0.3s`/`0.7s`/`1.2s` 逐字节一致零跳变，游客动态详情触发登录直出前台）锁死。
> - Done right：`TimelineFeedView` / `UserTimelineScreen`（`isLoginPresentationRequested` 收起弹窗）、`ReaderFloorAnchorState.consumePendingPositiveGrowth` + `ReaderFloorAnchorController.execute`、`MonoViewModel`（`FloorReadingCache`）、`UserCollectionsScreen` / `ProgressPosterGridView` / `SubjectPosterBadgeCard`（海报按钮独立锚点与菜单 + 兄弟标题按钮 + 外层 `.chogumiCardZoomTouchScope`）
> - Seen 1×（2026-12-13）

> **含子按钮的横向轮播须用轴向锁定 UIKit 手势取代普通 `DragGesture`；内嵌人机验证 `WKWebView` 须预留对称呼吸边距并关闭自动安全区与基线行盒；无框列表行的缩放过渡源禁止施加圆角裁切；BBCode 表情混排必须对齐 `kCTTrackingAttributeName`、合并连续纯文本给 TextKit 2 自然断行并保持安全越界折行。** 在含子 `Button` 的轮播舞台上叠加普通 SwiftUI `.gesture(DragGesture)` 会把从中间海报起手的横滑吞进按钮竞争并与外层纵向 `ScrollView` 冲突；把 `300×65pt` Turnstile iframe 严丝合缝塞进 `300×65pt` `WKWebView` 且不设 `contentInsetAdjustmentBehavior = .never` 与 `display: block; line-height: 0; font-size: 0`，会因内联 iframe 行盒下沿与视口边距裁掉验证框外框边线；给零内边距的无框 `TimelineEntryBodyView` 挂 `cornerRadius: ChogumiRadius.md` 的 `.chogumiZoomSource` 会直接切掉齐边贴贴图标与海报角；而 `BBCodeInlineLineBreaker` 误用 `kCTKernAttributeName` 测量 SwiftUI `.tracking(...)`、按视觉行硬切混排后的连续纯文本段落并在有限宽下关闭 `BBCodeInlineFlowLayout` 折行，会同时引发含表情行右侧字形裁切与后续中文段落单字孤行重折。
> - 出事：社区用户在帖子 `477931`（`#9`、`#10`）实测反馈四项界面与交互故障——探索页顶部影院海报轮播从中间海报起手无法横向滑动；回复/发帖 Turnstile 人机验证弹窗四周外框边线被裁切；圈子动态列表行贴边左下角贴贴表情被圆角切角；含表情长段落（如 `477931` `#5-6`）第二行右侧被裁切且后续中文出现单字孤行（`楼`/`个`）异常折行。
> - 修好：`WheelPagerStage.swift` 新增共享跨平台 `ChogumiHorizontalPanPolicy`、`ChogumiHorizontalCarouselSwipeMath` 与 iOS `ChogumiAxisLockedHorizontalPanGesture`（`.chogumiHorizontalPanGesture(...)`，保留 `28pt` 左边缘避让并要求外层纵向 `UIScrollView` 等待失败），`ExploreCinemaHeroView` 移除普通 `DragGesture` 并接入该手势与减弱动态/取消归位处理；`CommunityPresentation.swift` 新增 `TurnstileChallengeMessage.widgetFrameWidth`（`304pt`）/ `widgetFrameHeight`（`73pt`）、将 HTML 视口改为 `width=device-width` 并补充 `line-height: 0; font-size: 0` 与 `#widget iframe { display: block; }`，`TurnstileChallengeSheet` 设置 `webView.scrollView.contentInsetAdjustmentBehavior = .never` 与 `304×73pt` 尺寸；`TimelineRowView` 无框 `TimelineEntryBodyView` 的 `.chogumiZoomSource` 显式传 `cornerRadius: nil`；`BBCodeView.swift` 切换度量属性为 `kCTTrackingAttributeName` 并补齐中英文混排与 Display 光学校准宽度余量、新增 `BBCodeInlineLineBreaker.layoutBlocks` 合并连续纯文本为原生 SwiftUI `Text` 块（保留显式换行、`[mask]` 几何恒等与折叠省略）、抽出 `BBCodeInlineFlowPlanner` 恢复混排行安全折行并清理未引用的旧 `layoutLines`/`truncatedLines`/`wrapLogicalLine` 死代码；全部由 `check_explore.py`、`check_community_suite.py`、`check_composer_and_typography.py`、`ExplorePresentationTests`、`CommunityAndTimelinePresentationTests`、`BBCodeViewTests` 及临时 `iOS 27.2` 模拟器与 WebKit `getBoundingClientRect()` 实测锁死。
> - Done right：`ChogumiHorizontalPanPolicy` / `ChogumiHorizontalCarouselSwipeMath` / `.chogumiHorizontalPanGesture`、`ExploreCinemaHeroView`、`TurnstileChallengeMessage.widgetFrameWidth`/`widgetFrameHeight` + `TurnstileWebWidgetView`、`TimelineEntryBodyView`（`cornerRadius: nil`）、`BBCodeInlineLineBreaker.layoutBlocks` / `BBCodeInlineFlowPlanner`
> - Seen 1×（2026-12-13）

> **阅读页楼层投影必须两级缓存、回复草稿观察严格隔离在滚动容器外侧弹窗叶子视图且底层滚动隔离键盘安全区；楼中楼深链锚定须两阶段定位并吸收自身滚动引起的 `LazyVStack` 回声高度变化，仅在正向大幅增高时重锚并在用户滚动瞬间让权。** 在长帖阅读页把草稿 `text` 放进父页值类型并在 `body` 计算属性里每次重跑 `resolveQuoteTargets` 与全页 BBCode 折叠重算，会导致每敲一字主线程卡顿；把 `.sheet` 挂在 `ScrollView.safeAreaInset` 内、在 `LazyVStack` 的 `ForEach` 里裸写 `if index > 0` 变子数分支、缺少 `.ignoresSafeArea(.keyboard, edges: .bottom)` 且取消按钮不注销 `focusedField`，会让关闭回复弹窗时随机跳楼；而仅在首帧单次 `scrollTo` 会被首楼远程图片异步回填增高冲走，若不区分自身两阶段滚动触发的 `LazyVStack` 负向高度回声与外部图片正向增高，还会产生 `#主楼 <-> #子回复` 的乒乓震荡。
> - 出事：社区用户实测 `v0.1.3` Pre-release 在多图长帖 `477931`（8 串 / 39 条回复 / 首楼 7 图约 1.2 万字）反馈三项并发故障：打开回复弹窗点 `×` 取消随机跳楼、长帖打字卡顿（短帖无法复现）、从通知进楼中楼 `#5-5` 落到无关楼层；临时 `iOS 27.2` 模拟器冷缓存首轮实测还额外检出两阶段滚动步二触发 `LazyVStack` 回收上方行（`9840 -> 8927` `-913pt` 负向回声）导致回弹主楼 `.top` 的震荡。
> - 修好：新增 `FloorReadingCache` 两级缓存楼层投影与 `resolveQuoteTargets` 引用反查；新增 `@Observable` `ReaderReplyComposerStore` 与外置 `.chogumiReplyComposerSheet` + 叶子视图 `ReplyDockComposerSheetContent` 彻底隔离草稿 `text`（底栏圆钮仅读 `hasUnsentDraft`）；`ChogumiComposerSheet` 取消/提交统一先 `teardownInputSession` 注销焦点；全部 5 个阅读页（`TopicScreen`、`BlogScreen`、`EpisodeDiscussionSheet`、`IndexScreen`、`TimelineDetailSheetView`）统一改为定形单视图 `LazyVStack` 行、施加 `.ignoresSafeArea(.keyboard, edges: .bottom)` 并移除 `.scrollDismissesKeyboard`；新增纯状态机 `ReaderFloorAnchorState` 与非可观测 `ReaderFloorAnchorController` 执行楼中楼两阶段定位、50ms 吸收自身滚动回声、仅对正向大幅增高（`>= 320pt`，受上限保护）升级两阶段重锚、1.2s 静默 / 5.0s 上限自动释放并在 `onScrollPhaseChange` 用户触摸帧即刻让权；由 `check_reader_suite.py`、`check_composer_and_typography.py`、`CommunityMonoIndexAndNoticeModelsTests`、`ReaderPresentationTests` 及冷缓存 `iOS 27.2` 模拟器原帖 `477931` 实测（6 张延迟 `.webp` 落地后 `#5-5` 稳停居中、点楼打开输入点 `×` 偏移 `0.0pt`）锁死。
> - Done right：`FloorReadingCache`、`ReaderReplyComposerStore`、`ReaderFloorAnchorState`、`ReaderFloorAnchorController`、`ChogumiReplyThumbDock` + `chogumiReplyComposerSheet`
> - Seen 1×（2026-12-11）

> **登录与网络代理表单的密文字段严禁启用 UIKit `UITextField.isSecureTextEntry = true`，必须保持 `isSecureTextEntry = false` + `.oneTimeCode` 并经 `ChogumiMaskedTextBuffer` 在应用内完成圆点视觉掩码与安全加固。** 仅给邮箱与密码框设置 `UITextContentType.oneTimeCode` 只能阻断非密文邮箱框的自动填充启发式与第三方密码管理器挂接；在 `iOS 27.3 RC` 真机上，只要密码框仍开启 `UITextField.isSecureTextEntry = true`，UIKit 仍会强制进入系统安全输入与密码自动填充路径导致主线程卡死，而同页已设为 `isSecureTextEntry = false` + `.oneTimeCode` 的邮箱框完全正常。
> - 出事：`v0.1.2` Pre-release（仅设 `.oneTimeCode` 仍保留 `isSecureTextEntry = true`）在社区真机对比实测中，`iOS 27.0.1` 解除卡死但发现密码框仍可拉起苹果自带密码管理器，`iOS 27.3 RC` 邮箱框完全解除卡死但点击密码框仍旧卡死；同面板内唯一残余差异变量即为 `isSecureTextEntry = true`。
> - 修好：在 `ChogumiFormFieldConfiguration` 将密文配置改为 `masksTextVisually`，新增纯跨平台 `ChogumiMaskedTextBuffer` 实现单 UTF-16 码元圆点（U+2022）映射、单/多选区编辑、换行清洗、含 Emoji/组合字符的明密文切换选区无损换算与第三方中文输入法 `setMarkedText`/`unmarkText` 落字归并；`ChogumiFormTextField` 永久锁死 `textField.isSecureTextEntry = false`，在 `ChogumiPassthroughTextField` 叠加密文态 `canPerformAction` 白名单（仅放行粘贴/选择/全选/删除，屏蔽拷贝/剪切/分享/查询/写作工具）、禁用拖拽与三指编辑手势、关闭数学补全与写作工具，并将 VoiceOver `accessibilityValue` 脱敏为「`N` 个字符」；覆盖 `LoginScreen`（密码、Access Token）与 `SettingsNetworkView`（代理密码），由 `check_auth_suite.py`（A9）、`ShellPrimitivesTests`（含 iOS 27.2 UIKit 行为单测）与临时 `iOS 27.2` 模拟器实机交互与系统日志验证锁死。
> - Done right：`ChogumiFormFieldConfiguration.masksTextVisually`、`ChogumiMaskedTextBuffer`、`ChogumiPassthroughTextField.applyVisualMasking`、`ChogumiFormTextField`
> - Seen 1×（2026-12-11）

> **动态列表与详情的文案来源、多目标集合与触控热区必须共享单一投影与最小热区边界，禁止在详情只读 `item.text` / `targets.first` 或把整行作品区包进跳作品按钮。** Bangumi 收藏与日志动态的正文实际落在 `target.description`（`item.text` 为空），且批量收藏与多好友动态包含多个 `targets`；若详情页仅渲染 `item.text` 并在首张跳转卡内用 2 行纯文本截断 `target.description`，会造成列表可见全文、点进详情反被截断且丢失后续目标；同时把整行作品（封面 + 标题 + 留白）全包进 `Button` 会把无评语或单行短评动态的绝大部分面积变成跳作品区，导致用户难以点开动态详情。
> - 出事：社区用户反馈 `v0.1.0` 动态页列表中可见完整内容，点进动态详情反而看不全，且单行短评/无评语动态点击后大概率误跳作品页而非动态详情。
> - 修好：抽离纯投影 `TimelineDetailContentPresentation.resolve(_:)` 统一提取完整 BBCode 正文（含 `target.description` 与日志摘要）和全量 `targets`，删除 `detailTargetJumpCard` 内 2 行 `Text(verbatim: target.description)` 截断；`TimelineRowView` 经 `subjectPosterJumpButton` 将跳目标热区严格收敛至左侧封面/头像/图标块，右侧标题、元信息、留白与短评均直开动态详情；并由 `check_community_suite.py`、`CommunityAndTimelinePresentationTests` 与临时 `iOS 27.2` 模拟器实机复验锁死。
> - Done right：`TimelineDetailContentPresentation`、`TimelineDetailSheetView`、`TimelineRowView.subjectPosterJumpButton`
> - Seen 1×（2026-12-11）

> **含 `isSecureTextEntry == true` 的凭据表单必须对密文框及其配对账号/邮箱框统一应用 `UITextContentType.oneTimeCode` 压制系统密码自动填充启发式；仅传 `nil`、`""`、`none` 或 `.URL` 均会被 iOS 27.2+ 启发式重新挂接 `Passwords`（`kb-autofill-key`）。** 在 iOS 27.2+ 上，UIKit 会根据同表单内是否存在密文框与占位符语义自动触发 `AuthenticationServices.AutoFill` 密码自动填充；在自签/侧载证书缺少对应 Associated Domains 或特定系统版本下，触发该自动填充流程可导致主线程直接卡死无法输入与取消，而同页不触发自动填充的验证码框与代理地址框完全正常。此外，新启动模拟器的首轮 `kbd` 冷启动日志偶尔也会打印单次 `Keyboard queue task timeout`，排查真机输入卡死时不可把冷启动模拟器日志直接等同于真机根因，必须以同页不同字段的对比复现矩阵收口。
> - 出事：社区用户在 `iOS 27.2.1`（`v0.1.0`）与 `iOS 27.3 RC`（`v0.1.0` 及移除 `textInputMode` 后的 `v0.1.1` Pre-release）上使用苹果自带键盘点击登录页「邮箱地址」或「密码」均直接卡死，而同一面板内的「验证码」框与网络设置的「代理地址」框完全正常；在 `iOS 27.2` 模拟器实测 10 组 `UITextContentType` 组合证实，仅当配对账号/邮箱框与密文框同时设为 `.oneTimeCode` 时才能彻底消除 `Passwords`（`kb-autofill-key`）挂接，只设密码框或传 `nil`/`""`/`none`/`.URL`/`.flightNumber`/`.dateTime` 均无效。
> - 修好：在共享原语 `ChogumiFormFieldConfiguration` 新增 `suppressesPasswordAutoFill` 并在 UIKit 侧经 `resolvedTextContentType(requested:)` 强制映射为 `.oneTimeCode`，一次性覆盖 `LoginScreen`（邮箱、明/密文密码、Access Token）与兄弟模块 `SettingsNetworkView`（代理用户名、代理明/密文密码）全部凭据入口，移除调用方 `.emailAddress`/`.username`/`.password` 透传；由 `ShellPrimitivesTests`（含 iOS UIKit 单测）、`check_auth_suite.py`（A9）静态门禁及临时 `iOS 27.2` 模拟器全入口实时界面树复验锁死。
> - Done right：`ChogumiFormFieldConfiguration.resolve(_:)`、`ChogumiFormFieldConfiguration.resolvedTextContentType(requested:)`、`LoginScreen`、`SettingsNetworkView`
> - Seen 1×（2026-12-11）

> **单实例原生 `UITextField` 严禁重写 `UIResponder.textInputMode` 或在 getter 内同步查询 `UITextInputMode.activeInputModes` 强切输入法，且单行 `sizeThatFits` 必须过滤竖直非有限提案、`reloadInputViews()` 须异步退栈执行。** `UIResponder.h` 要求 `textInputMode` 仅返回预先缓存的输入模式，在 UIKit `becomeFirstResponder` 内部实时反调 `activeInputModes` 并把中文/第三方输入法强切至首个 `en-*` 模式，不仅违反 API 契约并引入未声明隐私清单的 `ActiveKeyboards` 必填理由接口，还会重入 `UIKeyboardInputModeController` 并在中文/第三方输入法环境下触发与 `.asciiCapable` 同源的 `UIKeyboardTaskQueue` 跨进程超时死锁；同时 `sizeThatFits` 对 `ProposedViewSize.infinity` 原样回传无限高度或在 `updateUIView` 内同步调用 `reloadInputViews()` 也会带来布局探测与键盘队列重入隐患。
> - 出事：社区用户反馈 `v0.1.0` 在 `iOS 27.3 RC` 点击登录页「邮箱地址」栏直接卡死无法操作；本地在简体中文拼音 + 英文双键盘配置的 `iOS 27.2` 模拟器复现首击邮箱栏时，日志直接检出 `ChogumiPassthroughTextField.textInputMode` 强切输入法伴随 `[com.apple.UIKit:KeyboardTaskQueue] -[UIKeyboardTaskQueue _lockWhenReadyForMainThread] Keyboard queue task timeout detected` 故障，且清查发现 `SettingsNetworkView` 4 个代理输入框共用同一 `ChogumiFormTextField`。
> - 修好：从 `ChogumiFormTextField` 与 `ChogumiFormFieldConfiguration` 彻底移除 `prefersASCIIInputMode`、`override var textInputMode` 与 `UITextInputMode.activeInputModes`（依赖原生 `keyboardType: .emailAddress` / `.URL` / `.numberPad` 与 `isSecureTextEntry`），新增纯跨平台 `ChogumiFormTextFieldLayout.resolvedSize` 过滤竖直非有限提案、将 `reloadInputViews()` 收口到防卸载退栈异步 `scheduleDeferredInputViewReload(on:)`、为 `accessibilityLabel` 补判等，并在 `LoginScreen.enqueueKeyboardOverlap` 忽略折叠态杂散键盘通知；复测双键盘 `iOS 27.2` 模拟器登录三框来回切换零 `KeyboardTaskQueue` 故障，由 `ShellPrimitivesTests` 与 `check_auth_suite.py`（A9）门禁锁死。
> - Done right：`ChogumiFormTextField`、`ChogumiFormTextFieldLayout`、`LoginScreen.enqueueKeyboardOverlap`
> - Seen 1×（2026-12-10）

> **紧邻可交互眉栏的禁用输入框不得裸露成无热区死区；预览或提交冻结态必须挂载全行触控拦截层并显式分流行为。** SwiftUI 中整行 `.disabled(true)` 的 `TextField` 若无全行启用态覆盖层，整条区域会退化为非交互死区；真机手指点击时 UIKit 模糊命中会向上把事件吸附到紧邻的启用按钮（如 `targetGroupPickerRow`），引发跨行误触。
> - 出事：负责人真机验收 `v0.1.0` 草稿包时，在「发起新话题」开启「实时预览」后点击「标题（必填）」，直接弹出上方「选择发布小组」面板；关闭预览则正常。
> - 修好：`ChogumiComposerSheet.titleFieldRow` 经纯函数 `ChogumiComposerValidation.previewTitleTapAction(isPreviewing:isSending:)` 分流——正常编辑透传原生 `TextField`（`.contentShape(.rect)` 覆盖全行）；预览态挂载全行透明启用按钮，点击直接 `exitPreview(focus: .title)` 并在视图提交启用后安全拉起标题焦点；提交态保持全行吸点不漏事件，同时覆盖 `GroupTopicComposerSheet` 与 `PmConversationScreen` 两个带标题入口，由 `check_composer_and_typography` 门禁、`ReadingTypographyAndComposerTests` 单测及 iPhone 18 Pro Max 模拟器复验锁定。
> - Done right：`ChogumiComposerSheet.titleFieldRow`、`ChogumiComposerValidation.previewTitleTapAction`
> - Seen 1×（2026-12-10）

> **挂载于父级 SwiftUI `.onTapGesture` 内部的 UIKit `UIViewRepresentable` 触控子视图必须同时隔离手势共存、要求外层非滚动手势等待失败，并经楼层级触控门控拦截穿透与禁用态吸点。** `UIViewRepresentable` 不参与 SwiftUI 子优先点击仲裁；若其内部 `UITapGestureRecognizer` 复用父级长按的 `shouldRecognizeSimultaneously`（对非滚动识别器返回 `true`）或在禁用/请求中卸载手势层，点击子控件会同步穿透触发父级 `.onTapGesture`。
> - 出事：负责人真机验收 `v0.1.0` 草稿包时点击评论贴贴表情同时弹出回复框；清查兄弟入口发现贴贴投票选项（`ReactionPollOptionRow`）共用 `ChogumiReactionTouchOverlay` 存在同类穿透风险。
> - 修好：`ChogumiLongPressInterceptingTouchView` 改用专用 `shouldReactionTouchRecognizeSimultaneously`（短按严禁共存、长按仅与延迟触摸识别器共存）与 `shouldReactionTouchBeRequiredToFail`（仅要求非滚动祖先等待失败），保留 `absorbsTapWhenDisabled` 持续吸点，并接入每层独立的 `@Environment(\.chogumiFloorTouchGate)` 门控；贴贴芯片扩展 3pt 透明热区消除芯片间 6pt 死区，`ReactionPollOptionRow` 同步常驻触控层，由 `check_reader_suite` 门禁与 `B32CommentFloorTests`（含 iOS UIKit 实测与模拟器验证）锁定。
> - Done right：`ChogumiLongPressInterceptingTouchView`、`ChogumiFloorTouchGate`、`CommentFloorGestureModifier`、`ReactionPollOptionRow`
> - Seen 1×（2026-12-10）

> **正式归档隔离本机调试文件时，不得把官方发布的 OAuth 凭据一并清空；官方发版须经受控临时 `.xcconfig` 注入并校验归档结果。** Chogumi 的账号密码登录与浏览器授权都依赖 `Info.plist` 中的 bgm.tv OAuth 凭据与 `chogumi://oauth/callback` 回调配置；若正式打包脚本强制清空 `OAUTH_CLIENT_ID / OAUTH_CLIENT_SECRET` 且 CI 未接入仓库 Secrets，打出的公开包会退化为仅 Access Token 登录。
> - 出事：公开仓首个 `v0.1.0` Release IPA 因 `formal_release.py` 强制清空 OAuth 凭据且 `release.yml` 未接入 `CHOGUMI_OAUTH_CLIENT_ID / CHOGUMI_OAUTH_CLIENT_SECRET` Secrets，负责人真机安装验收时缺少账号密码与 OAuth 登录入口，被迫撤回重打。
> - 修好：`formal_release.py` 默认要求通过环境变量注入 OAuth 凭据，写入 `0600` 临时 `.xcconfig` 经 `-xcconfig` 传给 `xcodebuild`（不进命令行参数与日志、归档后即删，并核对主程序 `Info.plist` 与小组件隔离）；无凭据测试须显式 `--allow-empty-oauth`，`release.yml` 仅允许 `push` 标签事件创建草稿 Release 且强制走 Secrets 注入，由单测锁定。
> - Done right：`tools/release/formal_release.py`、`.github/workflows/release.yml`
> - Seen 1×（2026-12-09）

> **偏好回调里触发的自动补写必须独立单次封锁，禁止被落盘失败回滚循环重入。** `PreferencesMutationCoordinator` 写盘失败时会经 `onApplySnapshot` 回滚旧快照并再次回调 `applyPreferencesSnapshot`；若回调内根据旧字段值无条件重新入队写操作，磁盘满等持续失败会立刻演变为无限重试与连环报错横幅。
> - 出事：#90 初版 `AppContainer.evaluateInitialProductIntroIfNeeded` 将已登录用户的 `productIntroSeenVersion` 自动补写放在 `hasEvaluatedLaunchProductIntro` 之前且无独立单次门控，Codex 审查指出持续落盘失败会触发无限回滚重试循环。
> - 修好：抽离纯状态机 `ProductIntroLaunchGate` 独立门控自动补写与显式标记尝试，补齐回滚重入单测与 PI5 门禁校验。
> - Done right：`ProductIntroLaunchGate`、`AppContainer.evaluateInitialProductIntroIfNeeded`
> - Seen 1×（2026-12-09）

> **忽略安全区的全幅 `ZStack` 子视图禁止向父层汇报固定视口高度，须用 `GeometryReader` 自适应读取尺寸。** 在 `.ignoresSafeArea(.all)` 包装内部直接对根视图施加 `.frame(width: fullW, height: fullH)` 会把固定整屏高度向上回传，撑开外层安全区宿主 `ZStack`，导致兄弟安全区探针测得 `top == 0` / `bottom == 0`，顶栏与底栏贴边重叠状态栏与 Home 条。
> - 出事：首次打开产品介绍初版 `ProductIntroStage` 根部挂了 `.frame(width: containerSize.width, height: containerSize.height)`，在 iPhone 18 Pro Max 模拟器首帧验证时「跳过」与状态栏电池重合、「继续」贴底截断，落墙卸载 `ProductIntroStage` 后才恢复正常。
> - 修好：`ProductIntroStage` 改由 `GeometryReader` 包裹读取实时视口尺寸（与 `LoginCoverWallView` 一致），并在 `tools/guards/check_product_intro.py` PI5 锁定该约束，模拟器复验顶底安全区对齐 0 偏移。
> - Done right：`LoginCoverWallView`、`ProductIntroStage`
> - Seen 1×（2026-12-09）

> **账号 ID 决定页面是否保留，发起时的会话世代决定请求和写入能否提交。** 同账号重新认证时验证已经翻到的内容；直接切号时验证新账号首屏请求次数，并在新页加载后放行旧请求。
> - 出事：`96665c6` 的圈子按整份会话清页，同账号重新认证后第三页消失。重建主壳时，从二级页换号还会触发旧返回栈的圈子再上屏，旧、新模型各自发出了新账号的请求。
> - 兄弟入口：`161b1d4` 的收件箱与私信路由将世代写进视图 ID。同账号重认证后，铃铛入口会从已选的短信分段跳回通知。门禁原先只要求有作用域 ID，写回也只查是否出现 `expectedSession:`。
> - 修好：应用消费一份会话快照。圈子保留同账号已落定的页与游标，换号由新页面启动首屏，旧模型校验创建时的账号归属。`tools/entry-tests/circle.py` 从实际登录表单与原生标签重放，核对请求顺序与最终可见文字。
> - 出事：`86666b6` 在本机已经换到 B、界面还显示 A 时，从个人主页点关注会用 B 的凭据发请求。同账号重登后，仍打开的草稿拒绝发送，未读数也要等打开侧栏才刷新。偏好先读完时主壳过早挂载，游客打开圈子不发首屏请求，已登录冷启动会建两次原生标签栏。
> - 修好：主壳等待首次会话读取。写操作在人机验证前固定会话，草稿按原账号保存，同账号可用新会话再次提交。通知与短信未读随会话换代刷新。回归固定偏好与会话的送达顺序，核对旧页面发出的请求和草稿验证前后两次发送。
> - Seen 2×（2026-12-08，2026-12-09）


> **底部按钮触发的菜单在按钮行上方参与布局，展开后两个触控区域保持独立。** 菜单的宽度和内容范围可能超过触发按钮。同一玻璃容器里的实际重叠会连成一块，也会让上层菜单拦截下面的按钮。
> - 出事：登录页「其他方式」菜单展开后与主登录按钮共用一条底边，「收起」的可点范围盖住主登录按钮的一部分。
> - 修好：`ExpandingGlassActionCluster` 为菜单和按钮行分配各自的纵向空间，左圆钮原位展开或收起。渲染回归测量菜单打开后的布局高度，静态门禁检查两行的实际挂载。
> - Seen 1×（2026-12-08）


> **正式归档从指定 Git 提交导出，并核对产物内的渠道配置。** 工作区干净时，忽略的本机配置仍可能被 Xcode 读取。应用界面、SwiftPM 依赖及实际链接的二进制也必须来自同一渠道。
> - 出事：`e389076` 的合成 OAuth 配置进入正式归档，关闭直连的 App 宏也仍链接 Go 核心。
> - 修好：正式归档导出已记录提交，校验 `Info.plist`、Go 核心及分发文档。SwiftPM 同时决定核心依赖和编译能力。
> - Seen 1×（2026-12-08）

> **重认证先验证候选凭据，再按发起世代提交整份快照。** App、网页桥接及小组件同时读取会话结果，刷新撤回与读盘恢复同样需要让观察者收到更新。
> - 出事：`e389076` 的候选令牌返回 401 后清空原会话，已登录的浏览器授权被忽略，刷新撤回后界面仍显示已登录。
> - 修好：`AuthRepository` 在候选验证与 Cookie 准备完成后提交，使用绑定世代的一次性回调，并订阅 `TokenStore` 的会话变化。回归覆盖旧会话保留、迟到回调、存储恢复及刷新撤回。
> - Seen 1×（2026-12-08）

> **分页按稳定身份保序去重，续取由游标决定。** 列表可能有空页，也可能只收到重复条目。已过滤的条数决定显示什么，服务端游标决定能否继续。
> - 出事：`e389076` 的搜索空批次卡住，短信、目录及人物页可发布重复行身份。第一轮只补了搜索的续取按钮，圈子和个人归档仍会提前落入空态。他人收藏与生涯汇总在 `Pager` 接手前用重复作品 ID 构建字典，直接崩溃。
> - 修好：`Pager` 继续负责跨页身份，公开收藏在写公共摘要与统计前共用去重规则。共享页尾接入各生产列表。模拟器从圈子入口覆盖空页、下一页 503、重试同一游标及可见页尾自动续取，门禁逐个核对兄弟子视图的挂载。
> - 出事：`86666b6` 的短列表只显示一条，后续页全被去重时页尾持续可见，自动取到最后一页。
> - 修好：续页没有可见增量时暂停自动取页，保留游标供「继续加载」。入口验证先断言只请求两页，再点按钮检查下一页；仓库用例核对纯重复页推进游标。
> - Seen 2×（2026-12-08，2026-12-09）

> **换号时用会话世代作废列表与操作。** A 换到 B 时两边都已登录，上一账号的分区游标、屏蔽状态和操作回调必须一起失效。
> - 出事：圈子用登录布尔值记载已打开的频道，小组详情和设置又各自持有操作状态。在圈子停留时直接换号可滞留旧列表，异步置顶或屏蔽可能在新账号上起跑。
> - 修好：社区入口从 `AccountSession` 刷新账号相关数据，仓库校验操作发起时的会话，回写和重试校验使用同一世代。
> - Seen 1×（2026-12-08）

> **门禁应约束生产调用，自持有闭包应验证淘汰后的释放。** 编译和状态断言都能通过，废弃入口仍可能躲在门禁里，淘汰后的对象也可能继续被持有。
> - 出事：设置迁移后仍有 16 个无调用的 `update…` 包装，门禁还要求其中一部分存在。动态分页的回写闭包强持有拥有它的 `Feed`，旧会话退出后页面清空但对象仍在。
> - 修好：设置门禁检查实际生产调用的 `select…`，删除旧包装。动态分页回写弱持有 `Feed`，在原有会话切换回归上加临时析构探针确认释放。
> - Seen 1×（2026-12-08）

> **共享效果要检查兄弟入口的实际宿主和状态。** 探索、日历和搜索都用同一个横向舞台，只有实际纵向滚动节点接入共享滚动位置，远槽卸载后才会从原位回来。
> - 出事：`e389076` 的探索从动画跨两个分类回来回顶，生涯门禁还要求保留两条旧呈现路径，同一批角色收藏在两个入口维护两份 UI 和分页状态。
> - 修好：探索实际滚动节点接入位置仓，独立归档与收藏页共用角色人物模型、网格和反馈，生涯保留个人页锚定宿主并由路由器统一管理呈现状态。
> - Seen 1×（2026-12-08）

> **正在编辑的草稿归打开表单时的会话，失败由当前表单上的提示宿主显示。** 保存时读取刚切换的账号会让旧草稿落到新账号。根层提示可能被编辑面板覆盖。
> - 出事：`e389076` 的收藏编辑保存时重取当前账号，个人资料和收藏面板把保存错误发到根层。
> - 修好：收藏读写绑定打开时的 `AccountSession`，换会话关闭面板。收藏和资料编辑复用 `FailureNoticeHost` 在面板内显示写失败。
> - Seen 1×（2026-12-08）

> **开 PR 后必须等审查 bot 跑完并收口再合并。** 秒合会绕过自动审查，把本可在合前拦截的并发、边界与文档漂移带进 `main`。
> - 出事：#4、#5，开 PR 后未等 Codex bot 完成即 squash 合入，事后查出 8 条意见（6 条代码/边界问题 + 2 条文档不一致）需要返修
> - 修好：后续 PR 流程已写入 [docs/dev/workflow.md](docs/dev/workflow.md)「合并前」
> - Seen 1×（2026-11-24）

> **网页路径拼装归 `ChogumiNetwork`，绝不放进 `ChogumiModel`。** 领域模型不得携带任何接口路径或网页路由细节（红线一）。
> - 出事：#5，将 `BgmWeb` 放在 `ChogumiModel/BangumiSite.swift` 中，触发 P1 模块边界告警
> - 修好：迁至 `ChogumiNetwork/BgmWeb.swift`
> - Seen 1×（2026-11-24）

> **Swift `actor` 的 `await` 会重入，且自定义排队锁必须响应任务取消。** 跨 `await` 的状态检查或读改写事务（如 `WriteFence` 代际检查后异步 `publish`、`StatsLayoutRepository` 读库后写库）不能靠 actor 自身保证原子性；排队等锁的 continuation 若不接入 `withTaskCancellationHandler`，已取消的登录任务醒来后仍会执行并覆盖已登录会话。
> - 出事：#4 `WriteFence`、#5 `AsyncSerialLock`、#10 `StatsLayoutRepository.Store.edit`，均在审查中被指出跨 `await` 并发竞态或取消泄漏
> - 修好：`WriteFence` 与 `StatsLayoutRepository.edit` 均以 `AsyncSerialLock` 串行整段读改写与发布；`AsyncSerialLock` 接入 `withTaskCancellationHandler` 立即摘除取消等待者
> - Seen 2×（2026-11-24，2026-11-25）

> **写接口按条目类型裁剪字段前，本地缺元数据时必须先通过条目公开接口解析，不得默认丢弃也不得依赖可能 404 的收藏查询。** 否则在冷缓存下更新或新建未收藏书籍的进度会被静默剥离或提前 404 阻断。
> - 出事：#5 `CollectionStore.updateCollection`，`rawSubjectType == nil` 时默认 `countsInRecord = false` 丢弃书籍 `epStatus` / `volStatus`；初修时可选 `subjectAPI` 回退查收藏接口又会在未收藏新书上 404
> - 修好：支持显式传入 `subjectType` 并将 `subjectAPI` 设为必选，未知时统一查 `SubjectAPI` 解析条目类型并落库
> - Seen 1×（2026-11-24）

> **文档写下的契约与状态字段语义必须一一对应，禁止复写复用同一时间戳字段。** 文档写的路径、退避策略、单飞合并语义若与代码脱节，或拿快照刷新时间伪造失败退避，都会埋下故障期请求风暴与空库误判隐患。
> - 出事：#4，`docs/dev/guide.md` 写错 `/p1/channel/{type}/tags` 少 `s`、误述人物搜索过滤未披露职业，同时 `TagCatalogRepository` 漏写首次失败 5 分钟退避、`DefaultTokenRefresher` 未合并并发 401 失败
> - 修好：同步修正文档，拆出独立 `retry_after_ms` 字段并在每次失败后持续续期 5 分钟退避，补齐并发 401 失败单飞合并与回归测试
> - Seen 1×（2026-11-24）

> **降级或残缺的接口结果不得按完整缓存入库，也不得视作新鲜完整命中。** 组合接口（基础资料 + 增强资料 + 计数）在任一子源降级后若写为新鲜缓存，会把缺失字段固化并在窗口期内阻断补全。
> - 出事：#8，`UserRepository` 的 `users` 表只存基础字段导致热缓存丢失 p1 增强信息，且局部降级结果仍被当作新鲜完整资料返回
> - 修好：#8 按 `viewer_id` 持久化完整 `users` 字段并引入 `profile_complete` 完整度门控
> - Seen 1×（2026-11-24）

> **Swift 结构化并发 `withTaskGroup` 内不得用等待非结构化 `Task.value` 实现超时竞速。** `withTaskGroup` 即使调用 `cancelAll()` 仍会等所有子任务返回，而 `Task.value` 不响应取消，会把超时兜底拖成阻塞等待整次网络请求。
> - 出事：#8，`BlocklistRepository.firstOf` 在 `withTaskGroup` 中等待后台 `Task.value`，超时后无法立刻返回 `.none`
> - 修好：#8 改用 `Mutex` + `CheckedContinuation` + `withTaskCancellationHandler` 实现非阻塞超时竞速，后台读取照常完成后再经流补发
> - Seen 1×（2026-11-24）

> **Apple 平台禁止用 `JSONSerialization` 搭配 `NSNumber is Bool` 区分整数与布尔值，统一用 `JSONDecoder` 强类型解包。** ObjC 桥接下 `NSNumber` 对整数 `0` 与 `1` 执行 `is Bool` 恒为 `true`，会把正常零值/一值误判为布尔并抛坏响应。
> - 出事：#9，`PmPageParsers.unreadMessages` 用 `!(rawObject["pm_count"] is Bool)` 导致 `pm_count` 为 `0` 或 `1` 时全部抛 `Failure.badResponse`
> - 修好：#9 改为经 `JSONDecoder` 解包私有 `Decodable` 结构（依次尝试 `Int` 与数字 `String`），并覆盖 `0` / `1` / `"7"` / `true` / `1.5` 单元测试
> - Seen 1×（2026-11-24）

> **跨页翻页去重与多步写操作的频控配额守卫必须收口在数据层游标与仓库内。** 仅在单页归并内建临时去重集会在翻页途中顶帖时重复输出；把频控留给上层界面会导致多步写接口中途撞 429 留下无法靠同接口回滚干净的部分状态。
> - 出事：#9，`CommunityRepository` 未在 `GroupFeedCursor` 跨页保存 `seenKeys`，`IndexRepository.reorderEntries` 未在写入前校验单账号 5 分钟 15 次编辑配额
> - 修好：#9 在 `GroupFeedCursor` 跨页持久化 `seenKeys`，在 `IndexRepository` 按账号维护 5 分钟滑动窗口编辑台账并在重排前原子预留配额
> - Seen 1×（2026-11-24）

> **乐观写跨多张表或允许缺省行时，连点叠加、条件发布与失败回滚必须覆盖同一组表与状态源（含时间戳）且按条目串行。** 乐观写改了 `episode_watch_states`（含 `updated_at_ms`）与 `user_collections.ep_status` 两张表，回滚刷新若全表替换并提前释放 hold，既会遗漏收藏计数校正又会冲掉并发在途的特别篇切换；回滚若仅恢复状态而重写当前时间戳，会把历史观看记录漂移到今天并污染生涯统计；防抖窗口提交进入在途后，后续新窗口必须完整承接在途基线快照与双单位目标并跟踪已确认进度，未收藏条目建表后必须在同写锁下按逐集真源重算收藏计数。
> - 出事：#10，`EpTapCoordinator` 审查中依次暴露回滚漏同步 `user_collections.ep_status`、提前放锁冲掉特别篇、书籍与逐集窗口在途基线/双单位未承接、未收藏特别篇建表后计数滞留 0，以及回滚仅恢复状态而将历史 `updated_at_ms` 改写成当前时刻
> - 修好：#10 在 `EpTapCoordinator` 引入 `BookWindowState`、`inFlightBooks`/`confirmedBooks`、`inFlightEpisodeSnapshots`/`confirmedEpisodeStates`（携带 `EpisodeWatchEntry` 含时间戳）与 `SubjectLocalWriteGates`，正片与特别篇回滚均恢复原始观看时间戳并同步 `ep_status`，`WatchStateStore.resyncCollectionWatchedCount` 在未收藏条目建表发布锁内按逐集真源重算计数
> - Seen 1×（2026-11-25）

> **图片缓存必须区分不可变图床链接与可变别名端点（如 `api.bgm.tv` 头像跳转）并在两级缓存完整执行 `Cache-Control` 过期语义。** 若可变图片地址无限期写盘，或长 `max-age` 响应丢弃过期元数据，更换头像与有限期资源在重启后也会长期锁死旧图。
> - 出事：#11，`ImageCacheRepository` 初版对 `/v0/users/{username}/avatar` 未设过期或跳过写盘，初修又对 `max-age >= 24h` 的非 API 响应丢弃了过期时间
> - 修好：#11 对 `api.bgm.tv` 可变地址跳过磁盘并按 10 分钟内存 TTL 过期，对所有有限 `max-age` 在内存与磁盘 `.expires.json` 两级持久化过期时刻（跨重启生效），对 `no-store`/`no-cache`/`max-age=0` 跳过缓存
> - Seen 1×（2026-11-25）

> **浏览器 OAuth 授权取消、异常关闭或回调解析失败时必须以非取消清理作废本轮挂起的 `state`。** 当 App 同时经 `.onOpenURL` 承接外部 OAuth 回调时，未清理的取消轮次 `state` 仍可能被迟到的外部回调复用登录。
> - 出事：#11，`WebAuthenticationBroker.signIn` 在 `ASWebAuthenticationSession` 被关闭、任务取消或回调校验失败时未调用清理，导致 `TokenStore` 内挂起 `oauthState` 残留
> - 修好：#11 在 `TokenStore.clearOAuthState(expected:)` 与 `AuthRepository.invalidatePendingOAuthState(expectedState:)` 提供按轮次精准、取消安全的清理，并在 `WebAuthenticationBroker` 所有非成功退出路径调用
> - Seen 1×（2026-11-25）

> **宽度受限绘图（标尺、柱图）不得对单项宽度与间距分别设独立下限，须按总预算整体等比收敛；行内表情混排须按视觉行片段折行并与渲染共用同一 `Font.resolve(in:)` 字体真源，隐藏 `[mask]` 须保留原文字形几何并用原生 `TextRenderer` 遮盖，且 AST 缺省键须保留完整节点结构。** 独立下限在窄宽（如 140pt 画 100 根年番刻度）下会超出总宽导致尾部溢出或被裁切；把表情前后整段文字当单个不可拆子视图放进流式布局会留下整行空白或把末尾表情挤到新行；另维护一套手写字号近似（如 `.large` 近似 19pt 而渲染用 `.title3` 20pt）会让行片段折行后被渲染层再次折行；用等宽空白字符替换隐藏 `[mask]` 文本会改变比例拉丁字母与表情的字宽导致点击揭示时整段重新折行；按 `ast.plainText` 哈希缺省键会让 `[mask]A[/mask]B` 与 `A[mask]B[/mask]` 共享剧透状态。
> - 出事：#13，`EpisodeProgressGauge` 年番标尺在 140pt 下总宽达 170pt；`BBCodeParagraphView` 未按行片段拆分表情周边文本、`BBCodeView` 用 19pt 近似 `.title3` 度量折行，且隐藏 `[mask]` 用 `\u{2002}` / `\u{3000}` 替换原文字符；`BBCodeView(ast:)` 按 `ast.plainText` 生成缺省 `contentKey`
> - 修好：#13 抽出 `EpisodeProgressGauge.YearlyRulerLayout.resolve` 在窄宽下整体等比缩放刻度与间距；引入 `CoreText`（`CTTypesetter` + `CTRunDelegate`）`BBCodeInlineLineBreaker` 并经 `BBCodeTypography` + `@Environment(\.fontResolutionContext)` 让渲染与 `CoreText` 测量共用同一 `Font.resolve(in:)` 产出的 `CTFont` 与 `pointSize`；隐藏 `[mask]` 保留原文字形与字宽并经 SwiftUI `TextAttribute` + `TextRenderer` 绘制遮罩块；新增 `BBCodeContentDigest.sha256Hex(of ast:)` 规范序列化完整 AST 节点结构并补充先红后绿回归测试
> - Seen 1×（2026-11-25）

> **UI 层解码位图缓存只能作即时占位而不得绕过数据提供器的新鲜度校验，且多帧动图解码必须在分配像素前按聚合内存预算降采样或抽帧。** 解码缓存仅按 URL 与像素尺寸键控、无过期时间也不随仓库清缓存失效，若加载流程直接早退会把已过期的可变头像或 `no-cache` 图片长期锁死；不设解码前总内存预算且调用方不传 `maxPixelSize` 时，几百帧大图 GIF 在进入 LRU 上限检查前就能撑爆内存。
> - 出事：#13，`CachedAsyncImage.loadIfNeeded()` 命中 `DecodedImageMemoryCache` 直接返回绕过 `ImageCacheRepository` TTL / `Cache-Control` / 清缓存语义；`DecodedImage.decode` 无预算全量解码动图帧，且 `BBCodeImageBlockView` 未传 `maxPixelSize`
> - 修好：#13 抽出 `CachedImageLoadCoordinator` 与 `SourceDataFingerprint`，首帧仍用解码缓存作零闪烁占位但异步加载恒先核验 `imageProvider` 新鲜度（字节未变零重解码复用、`no-cache`/`no-store` 不落全局解码缓存、失败清理失效占位）；在 `DecodedImage` 引入 `AnimatedDecodePlan`（16 MB 默认聚合预算 + 运行期硬上限 + 抽帧合并时长），并在 `BBCodeImageBlockView` 传入 `maxPixelSize: 1600`
> - Seen 1×（2026-11-25）

> **账号密码登录在拿到网页 Cookie 后仍依赖 OAuth 应用凭据完成授权换码，未配置 OAuth 凭据的构建须同时门控浏览器 OAuth 与账号密码登录并直接引导至 Access Token。** 仅门控浏览器 OAuth 却把账号密码登录宣传为可用替代，会让用户在默认空凭据构建下填完邮箱、密码与验证码后才失败。
> - 出事：#14，`AuthFlowModel.signInWithBrowserOAuth` 在 `!container.isOAuthConfigured` 时提示改用账号密码或 Access Token，且密码登录与验证码加载未校验 `isOAuthConfigured`
> - 修好：#14 统一以 `container.isOAuthConfigured` 门控账号密码登录、验证码加载与浏览器 OAuth；未配置 OAuth 凭据时主登录面板直接切入 Access Token 模式并给出明确说明，提示文案仅引导改用 Access Token
> - Seen 1×（2026-11-25）

> **`ChogumiUI` 严禁持有应用级导航栈、启动编排与功能门控（`AppRouter` 必须留在 App 壳层），且全应用任意作品封面（含登录封面墙）均须复用唯一 `SubjectPoster` 原语。** 为了顺手挂进 `ChogumiUITests` 把 `AppRouter` 放进共享组件包会打破 `ChogumiUI.swift` 与红线一边界；在业务页用 `CachedAsyncImage` 自建封面卡片既违反唯一原语规则也会丢失 `SubjectPoster` 的缩略图占位回退链。
> - 出事：#14，初版将 `AppRouter` 放进 `Packages/ChogumiKit/Sources/ChogumiUI/`，且 `LoginCoverWallView` 用 `CoverWallTileView` + `CachedAsyncImage` 另起一套作品封面绘制
> - 修好：#14 将 `AppRouter.swift` 迁入 `Chogumi/Navigation/AppRouter.swift`（`ChogumiUI` 仅保留纯回调协议 `InAppRouteHandler`），扩展 `SubjectPoster` 支持可选 `placeholderColor` 并让 `LoginCoverWallView` / `CoverWallDataSource` 直接复用 `SubjectPoster`
> - Seen 1×（2026-11-25）

> **冷启动持久化偏好（主题与专注模式）在首帧读盘完成前必须保持 `Load.pending`，严禁以默认快照抢先渲染壳层；分区初始加载失败必须展示内联 `Failure.userMessage` 与重试。** 拿默认 `AppPreferencesSnapshot()` 顶替会让深色模式或专注模式用户在冷启动首帧闪出浅色主题与社区标签；把资料首载 `.failed` 画成 `EmptyView()` 会让用户无错误说明也无法重试。
> - 出事：#14，`AppContainer.preferences` 初版以 `AppPreferencesSnapshot()` 初始化驱动首帧外观与底栏；`PersonalSidebarView.profileStatsRow` 在 `.failed` 分支返回 `EmptyView()`
> - 修好：#14 将 `AppContainer.preferencesState` 改为 `Load<AppPreferencesSnapshot> = .pending`，`RootView` 在 `.pending` 显示中性画布、`.failed` 显示 `SectionFailureView` 重试、`.ready` 后才挂载主壳；`PersonalSidebarView` 分离头像按钮与状态区并在 `.failed` 渲染内联失败文案与 `refreshCurrentUser()` 重试按钮
> - Seen 1×（2026-11-25）

> **减弱动态效果不得仅靠缩短时长继续播放大幅位移动画，自定义双层侧栏与浮层必须同步无障碍可见性与 VoiceOver 焦点转移；任何站点网页路径（含占位回退链接）都必须集中构造于 `ChogumiNetwork.BgmWeb`。** 把 280–340pt 侧滑位移与圆角形变缩到 150ms 仍是更快的空间平移而非淡变；仅切换 `isUserInteractionEnabled` 却保留底层 `alpha = 0.55` 且不更新 `accessibilityElementsHidden` 与焦点通知，会让 VoiceOver 扫到不可见侧栏或卡在被推走的主界面上；在 App 层直接对 `BangumiSite.webBaseURL` 调用 `.appending(path:)` 会绕开 `BgmWeb` 唯一 URL 构造边界。
> - 出事：#14，`SidebarContainerViewController.animateToProgress` 在 `reduceMotion` 分支仍动画 `applyVisualProgress(target)`，且未同步 `accessibilityElementsHidden`、`accessibilityViewIsModal` 与开关焦点转移；`MainShellView` 展开搜索浮层时未隐藏底层主壳无障碍树；`FeaturePlaceholderView` 对 `group/all`、`calendar`、`notify` 与首页直接拼装 `BangumiSite.webBaseURL`
> - 修好：#14 在 `SidebarContainerViewController` 拆分几何与透明度应用（减弱动态以 `UIView.performWithoutAnimation` 立即落定几何并仅 150ms 淡变透明度），同步双层 `accessibilityElementsHidden` / `accessibilityViewIsModal`、支持 `accessibilityPerformEscape()` 并记录开闭前后触发元素经 `.screenChanged` 转移与还原 VoiceOver 焦点；`MainShellView` 与 `SearchOverlayShellView` 同步隐藏底壳无障碍树并转移焦点；在 `BgmWeb` 集中新增 `homeURL` / `allGroupsURL` / `calendarURL` / `notificationsURL`（含单测）并令 `FeaturePlaceholderView` 统一复用
> - Seen 1×（2026-11-25）

> **会话初始化失败（`.initializationError`）必须与已确认游客态严格区分并提供直连 `ensureInitialized()` 的内联重试；任何异步加载小节（含登录图片验证码）都必须收口为单一 `Load<T>`，且认证与表单错误全程保持强类型（仅在渲染边界转文案）。** 把 `.initializationError` 合并进 `.unauthenticated` 会把瞬时存储读取故障伪装成未登录且阻断用户不重登直接恢复会话；把验证码拆成平行字段在刷新失败后会残留过期图与旧上下文；把 `Failure` 与表单校验压成同一个 `String?` 并按文案相等性分支会破坏强类型错误通道约束。
> - 出事：#14，`PersonalSidebarView`、`AppDestinationRegistry`、`SettingsSheetView` 与 `AppRouter` 将 `.initializationError` 合并至 `.unauthenticated` 分支；`AuthFlowModel` 初版以平行字段管理验证码加载态，并将 `Failure` / 校验 / 验证码准备态混存于 `authErrorMessage: String?`
> - 修好：#14 在 `AppContainer` 新增 `retrySessionInitialization()` 并在侧栏、今日/进度根页、设置页与 `AppRouter` 独立呈现 `.initializationError` 内联报错与重试；`AuthFlowModel` 改为单一 `captchaState: Load<PasswordCaptcha>`、`authFailure: Failure?` 与 `validationIssue: AuthValidationIssue?`，仅在 `LoginScreen` 渲染边界派生展示文案
> - Seen 1×（2026-11-25）

> **嵌入 `.ignoresSafeArea()` 容器内的全屏 UIKit 桥接（如 `NativeTabBarControllerRepresentable`）自身也必须声明 `.ignoresSafeArea()` 并按模拟器像素实测底栏底距，同时一并清查全部全屏与浮层兄弟桥接。** 仅在外层容器忽略安全区时，内层 `UIViewControllerRepresentable` 会在父安全区之上再次叠加系统底部安全区，导致 iOS 26 浮动 `UITabBar` 离底约 55pt 而非标准约 21pt，且易与底部失败提示条重叠。
> - 出事：#14，`MainShellView` 仅对外层 `NativeSidebarContainer` 声明 `.ignoresSafeArea()`，内层 `NativeTabBarControllerRepresentable` 缺失导致浮动底栏出现双倍底部安全区偏高
> - 修好：为 `NativeTabBarControllerRepresentable` 补齐 `.ignoresSafeArea()`，逐一清查 `SearchOverlayShellView`、`LoginCoverWallView`、`SidebarContainerController` 与 `FailureNoticeHost`（引入 `chogumiNoticeBottomInset(_:)` 避让浮动底栏/搜索坞），并在模拟器按像素复验底栏位置
> - Seen 1×（2026-11-25）

> **8 级字阶、三级按钮/控件度量与整页状态机（含安全视口垂直居中）必须统一收口在共享 `ChogumiUI` 令牌与组件中，严禁兄弟页面各自手写字号、按钮尺寸、输入框高度或状态页顶部留白；居中滚动舞台必须以视口高度为最小底高而非固定上限。** 各页分散手写 `padding(.top, 24)`、按钮高度与字阶会让顶层标签页、侧栏、登录页、搜索浮层与占位页视觉基准严重漂移，且缺失统一的离线/服务端异常呈现；在 `ScrollView` 内容上直接叠加 `.containerRelativeFrame(.vertical)` 会把可滚高度锁死为视口高度，在弹出键盘、横屏或高内容场景下导致挤压或无法滚全，仅靠无障碍大字号特判无法覆盖常规字号下的矮视口。
> - 出事：#14，`Today` / `Explore` / `Progress` / `Circle`、`RootView`、`FeaturePlaceholderView`、`PersonalSidebarView`、`LoginScreen` 与 `SearchOverlayShellView` 各自手写字阶、按钮尺寸与顶部留白，状态页未在导航栏与底栏之间垂直居中；#15 审查指出 `PageStateScrollStage` 直接对内容套用 `.containerRelativeFrame(.vertical)` 会在键盘弹起或横屏矮视口下锁死可滚高度
> - 修好：在 `ChogumiUI` 固化 8 级 `ChogumiTypography`、`ChogumiControlMetrics`、`ChogumiPrimaryButton` / `ChogumiSecondaryButton` 与 `PageState` / `PageStateScrollStage`（`ZStack` 内以零宽 `.containerRelativeFrame(.vertical)` 撑杆作为最小居中高度，内容自然撑开可滚）/ `PageStatusView`，统一对齐全部兄弟页面并补齐矮视口与大字号布局回归测试
> - Seen 1×（2026-11-25）

> **iOS 26 导航栏存在自定义 `ToolbarItem(placement: .principal)`（如 `WheelCapsulePicker`）时严禁叠加 `.toolbar(removing: .title)`，且自定义居中胶囊须带 `.fixedSize(horizontal: true, vertical: false)`。** `.toolbar(removing: .title)` 会连带移除整个标题居中槽位，导致 `.principal` 控件在模拟器与真机上完全不可见；仅在无居中自定义视图且需消除静态标题占位（如 `TodayScreen`）时才使用 `.toolbar(removing: .title)`。
> - 出事：B3.1 集成验收时 `ProgressScreen` 同时声明 `.toolbar(removing: .title)` 与 `ToolbarItem(placement: .principal) { WheelCapsulePicker(...) }`，模拟器截屏发现顶栏居中五态滚轮完全消失
> - 修好：移除 `ProgressScreen` 的 `.toolbar(removing: .title)`，为 `WheelCapsulePicker` 补充 `.fixedSize(horizontal: true, vertical: false)`，排查全仓其余 `.toolbar(removing:)` 调用方并经模拟器像素复验通过
> - Seen 1×（2026-11-25）

> **定宽或紧凑胶囊内的进度条、`Color` 与 `TimelineView` 装饰层必须经主体视图的 `.overlay` / `.background` 绑定尺寸，严禁作为无水平约束的同级子视图放进外层 `ZStack`；三列网格超窄胶囊（`42×24pt`）不得塞入多位数等待天数文案。** `Color` 与含 `Color.clear` 的 `TimelineView` 默认在水平方向接受父容器全宽提议，作为 `ZStack` 同级节点会把恒定尺寸胶囊拉宽至整张卡片（如 `360pt`）并遮挡封面与计数；`42×24pt` 胶囊无法容纳 `"1129天"` 等长数字文案，必然截断。
> - 出事：B3.1 经 Xcode MCP `RenderPreview` 验收 `ProgressScreen` 列表与三列网格时，`PendingCommitDrainBar` 置于 `ZStack` 导致 `pending != nil` 胶囊横向撑满整行，且网格 `.waiting` 截断为 `"112..."`
> - 修好：将 `PendingCommitDrainBar` 改为定宽胶囊主体的 `.overlay(alignment: .bottom)`，网格 `.waiting` 无待提交时隐藏、待提交倒计时期间仅渲染 `"clock"` 图标与 `+N` 角标，并补充 `360pt` 容器下的 `ImageRenderer` 实际渲染宽度回归测试
> - Seen 1×（2026-11-25）

> **收藏编辑面板必须等收藏与条目基线双双就绪后才开放表单编辑与保存，且收藏字段与正片逐集进度必须分设独立脏标记与就绪基线。** 若传入 `fallbackSubject` 时不阻塞 `.pending` / `.failed` 的 `collectionLoad`，未加载出既有收藏时保存会把服务端原收藏当作未收藏覆盖为默认「在看」；若把评分/吐槽与 `episodeIndex` 共用单个 `hasUserEdited` 标记或把空本地表误判为已加载逐集基线，用户在逐集状态回包前改分保存就会把 `episodeIndex = 0` 与新到的 `initialEpisodeIndex > 0` 比对成 `.empty`，清空全部已看正片。
> - 出事：#16 审查指出 `CollectionEditSheet` 在 `fallbackSubject != nil` 时隐藏 `collectionLoad` 失败且未门控保存按钮，同时共用单一 `hasUserEdited` 导致编辑评分后阻断正片进度回填并在保存时误传 `.empty`
> - 修好：#16 抽出 `CollectionEditDraftState`，要求 `hasCollectionBaseline && hasSubjectBaseline` 成立才展示编辑表单与启用保存（失败统一渲染 `PageStatusView` 重试），拆分 `hasEditedCollectionFields` 与 `hasEditedEpisodeProgress`，并仅在账本一致的本地缓存或服务端逐集刷新落定后才置位 `hasLoadedEpisodeBaseline`
> - Seen 1×（2026-11-25）

> **「今日」本地快照重算必须覆盖全五类「在看」收藏并为既有首页条目同步合并本地刷新的章节，且跨页面的本地逐集跳过与后台回填必须同时做到「校验新鲜度/完整度」与「单轮尝试有界不死循环」。** `/p1/home` 缓存期长达 10 分钟，若 `readLocalSnapshot` 只查上次快照里的 `progressIds` 与游戏/音乐分区、或不为既有首页条目读取其他页面刚刷新的 `episodes` 表，新标「在看」的条目或连载新增集数在手动刷新前都不会体现在「今日」；反过来，`WatchHistoryLedger.current` 仅校验「有章节且已看数等于 `epStatus`」，跳过重拉必须联动校验 `forceRefresh`、`CacheTTL.episodesMillis` 与 `subject.eps`，而对服务端实际录入集数本就少于 `subject.eps` 的未完结/未开播条目，后台补拉一旦成功返回就必须记入本轮已完成集合，否则重算后仍因 `count < eps` 反复触发无限请求循环。
> - 出事：#16 审查依次指出 `TodayViewModel.readLocalSnapshot` 忽略新标 `.doing` 条目与既有首页条目的本地新章节、`SearchViewModel.hydrateDoingEpisodesIfNeeded` 仅按 `ledger.current` 过滤待水合条目，以及 `TodayViewModel.scheduleMissingBackfill` 对回填成功但集数仍少于 `subject.eps` 的条目在重算后无限重拉
> - 修好：#16 令 `TodayViewModel` 合并全五类 `.doing` 收藏与全部追踪条目的本地章节/观看状态；在 `ProgressPresentation.canReuseCachedEpisodeHistory` 统一校验 `forceRefresh`、账本一致、非空、章节 TTL 与 `expectedMainEpisodes`；在 `pendingBackfillSubjectIds` 与 `TodayViewModel` / `SearchViewModel` / `ProgressViewModel` 统一记录本轮已完成回填 ID，限制每轮加载最多自动回填一次
> - Seen 1×（2026-11-25）

> **命令行验收构建与测试时，凡经管道截断输出（如 `xcodebuild ... | tail`）必须前置 `set -o pipefail` 或改用无管道 `xcodebuild -quiet` 直接消费原始退出码；凡调用 `#if DEBUG` 预览夹具构造器的 `#Preview` 块自身也必须包裹在 `#if DEBUG` 内。** zsh / bash 默认管道退出码取最右侧命令，未开 `pipefail` 时上游 `xcodebuild` 返回 `65`（`BUILD FAILED`）仍会让整条 `&&` 链继续执行；而 Swift `#Preview` 宏在 Release 配置下仍参与类型检查，若未加 `#if DEBUG` 门控就会在 Release 编译时报缺少预览构造器。
> - 出事：#16 返修验证命令写成 `xcodebuild ... | tail -n 15 && ...`，掩盖了 `CollectionEditSheet.swift` 的 `Task<()?, Never>` 推断错误及未包裹 `#if DEBUG` 的 `#Preview` 在 Release 下的编译失败
> - 修好：#16 显式标注 `Task<Void, Never>` 并为 `#Preview` 补齐 `#if DEBUG`，验收脚本统一使用 `set -euo pipefail` + 无管道 `xcodebuild -quiet` 强校验 Debug 与 Release 退出码
> - Seen 1×（2026-11-25）

> **Swift 编译器合成的 `Decodable` 不读取 `init` 默认参数且绝不自动将 JSON 数字强转为 `String`，所有网络层 Wire DTO 必须以显式 `init(from decoder:)` + `decodeIfPresent` 对齐服务端缺省、`null` 与数字/字符串混用字段，且网页确认表单解析须支持纯查询串相对 `action` 并仅提交首个非禁用 `submit`。** 安卓端 `kotlinx.serialization` 开启了 `isLenient = true` 与 `coerceInputValues = true`，会把 `/oauth/access_token` 换码返回的整型 `user_id`（及刷新令牌省略 `user_id`）、Wiki `infobox` 数值型 `v`、`null` 字段自动兼容为默认字符串；照搬字段类型依赖合成 `Decodable` 会在真实线上登录与资料拉取时直接抛出 `DecodingError.typeMismatch` / `keyNotFound`（映射为「服务器返回了无法识别的数据格式」）。
> - 出事：实测配置真实 OAuth 凭据进行账号密码登录时，`TokenResponseDTO.userId: String` 因服务端返回数字 `user_id` 抛 `DecodingError.typeMismatch` 导致全部 OAuth 登录与刷新失败；连带排查出 `P1PagedDTO`、`P1SubjectImagesDTO`、`P1InfoboxValueDTO` 等多处合成 `Decodable` DTO 未容忍缺省/`null`/数值字段，且 `WebHTMLParser.parseConfirmationPostForm` 未放行 `?client_id=...` 相对 `action` 并误把多个 `submit` 按钮一并提交
> - 修好：#17 为 `TokenResponseDTO` 及全量 `ChogumiNetwork` 兄弟 Wire DTO 补齐显式 `init(from decoder:)`（`userId` 兼容 `String` / `Int64` / 缺省，Infobox 兼容数值与 `null`，其余字段以 `decodeIfPresent ?? default` 兜底），修正 `parseConfirmationPostForm` 支持 `?` 前缀相对 `action` 且仅保留首个未禁用 `submit` 控件，并补充先红后绿回归单测
> - Seen 1×（2026-11-25）

> **横向滚轮胶囊（`WheelCapsulePicker`）必须用定宽三槽 `Animatable` 连续滚筒轨道驱动各项水平滑动而非原地替换邻项按钮文字，外框须经自定义 `Layout` 在保留理想宽度的同时支持窄容器按最小三槽宽度收敛（禁止无条件 `.fixedSize(horizontal: true)` 撑破同行控制栏），且全屏侧栏容器关闭时必须将 `UIPanGestureRecognizer` 严格限制在左边缘（`<= 28pt`）以让位子页主体横向手势。** 在 `HStack` 内直接改写左右无身份按钮标题或随首尾边界增删槽位，会导致点击邻项时文字原地瞬切跳变且导航栏居中槽宽度跳动；对三槽滚轮硬锁 `.fixedSize(horizontal: true)` 会在同行并排多枚按钮（如搜索顶栏单标签浏览「标注数」+ 范围菜单 + 固定与筛选双圆钮）时超出窄屏宽度引发截断；在根容器 `view` 上挂全宽右滑打开侧栏手势，会在屏幕中部拦截子页面自身的左右滑动切换（如「进度」页全屏横向跟手切五态滚轮）。
> - 出事：实测「进度」页时，点击顶栏 `WheelCapsulePicker` 邻项无水平滑动过渡，且从屏幕中部向右滑动直接拉开了个人面板而非切换收藏状态滚轮；#18 审查指出滚轮硬锁 `.fixedSize(horizontal: true)` 在搜索顶栏单标签浏览（含 3 字「标注数」与双 44pt 按钮）下超出窄屏可用宽度
> - 修好：#18 将 `WheelCapsulePicker` 重构为三槽 `WheelDrumTrack`（`Animatable` 连续槽位偏移、缩放与渐隐，经 `WheelCapsuleSizingLayout` 在 `[minimumWidth, preferredWidth]` 区间响应窄容器且跨选项保持恒定宽度，支持外部 `externalStepProgress` 1:1 跟手注入与减弱动态零位移回落），令 `SearchTopControlBar` 以 `ViewThatFits` 在窄宽下将范围菜单自适应收拢为 44pt 图标圆钮，抽离 `ChogumiControlMetrics.screenEdgeSwipeWidth` / `ChogumiEdgeSwipePolicy` 令 `SidebarContainerViewController` 关闭静止态仅在 `<= 28pt` 接收右滑触点（同步统一 `SearchOverlayShellView` 左边缘阈值），并在 `ProgressScreen` 接入 `UIGestureRecognizerRepresentable` 主体横向跟手切换五态滚轮
> - Seen 1×（2026-11-25）

> **深色模式严禁使用深色夜蓝灰或冷蓝偏色画布，全应用须统一采用纯黑 `#000000` 主画布 + 顶部灵动岛中性环境微光（上半屏 1/3–1/2 顺滑过渡至纯黑）+ 中性炭黑抬升表面与 `1px` 白色高光描边，并同步覆盖 UIKit 宿主容器与占位兜底色阶。** 在令牌层、封面墙、角色纹章或 UIKit 侧滑容器硬编码带蓝偏的暗色值（如 `rgb(15,19,26)`、`rgb(22,28,38)`）会让 OLED 深色界面发灰泛蓝、破坏纯净黑场对比；而把 `UIColor(ChogumiColors.canvas)` 在 `viewDidLoad` 静态求值或漏挂 `ChogumiCanvasBackdrop` 会导致切换深浅外观或不同页面之间底色与顶部微光割裂。
> - 出事：实测深色外观时主画布与卡片呈现深蓝灰偏色，且封面墙占位、海报兜底与 UIKit 侧滑/底栏容器残留冷蓝灰字面量
> - 修好：#18 将 `ChogumiColors` 深色画布改为纯黑 `#000000`、抬升/次级表面改为中性炭黑（`#141416` / `#1C1C1E` / `#2A2A2E`）与白色 `0.10` 结构描边，新增动态 `uiCanvas` 与 `ChogumiCanvasBackdrop`（叠加灵动岛顶部中性微光并接入 `PageStateScrollStage` 及全部业务/壳层页面），一并清除 `CoverWallLayoutEngine`、`SubjectPoster` / `CharacterPortraitCrest` 与 `SidebarContainerViewController` 中的全部深蓝灰残余
> - Seen 1×（2026-11-25）

> **等分弹性行（`.frame(maxWidth: .infinity)`）内的进度刻度严禁在单格上额外叠加 `.padding(.trailing)`，且进度标尺与卡片「已播未看」计数须兼容无逐集 `airdate` 的已开播剧集并与打卡按钮口径对齐。** 在 `HStack` 弹性子项外侧给特定集追加尾部内边距会直接吞噬该格自身宽度并制造突兀宽缝；bgm.tv 上大量整季上线的三次元剧集、网络剧与归档作品仅有条目级 `subject.date` 而逐集 `airdate` 为空（`AirState.unknown`），若打卡按钮按 `!= .unaired` 显示「+ 第 9 集」而进度标尺与眉栏仅按 `== .aired` 统计，就会出现按钮提示可看下一集但剩余集数却全灰显示为「未播」的自相矛盾。
> - 出事：实测验收「进度」与「今日」页时，`EpisodeProgressGauge` 在第 6 / 12 / 10 集处出现窄格与分节宽缝，且 2017 年完结三次元剧集（全 10 集 `airdate` 为空、已看 8 集）右侧显示「+ 第 9 集」但第 9、10 集刻度呈未播灰色、眉栏未显示「已播未看 2」
> - 修好：#19 移除 `EpisodeProgressGauge` 全分档的分节外边距与 `YearlyRulerLayout` 组间宽缝使全部刻度严格等宽等距，为已播未看区段补齐纵向琥珀高光渐变与柔和环境泛光；在 `EpisodeTracking` 新增单一真源 `gaugeAiredCount` / `gaugeAiredUnwatchedCount`（保留首页「待看」8 槽的保守 `airedUnwatchedCount` 不被旧剧挤占，同时对已过开播日或早已过收官周数的空白单集推断已播），统一接入 `ProgressPresentation` 与 `TodaySectionPresentation` 并补齐先红后绿像素几何与领域单测
> - Seen 1×（2026-11-26）

> **跨页面复用组件与映射表须严格单一真源（贴贴表情归 `SmileyCatalog`、正圆角色纹章归 `MonoCircularAvatarView`），首帧未就绪状态（绝交名单 `blockedUsers == nil`、偏好快照 `features == nil`）必须保守留空或关闭而非回退放行，且读取可空缓存严禁用 `try?` 扁平吞掉已删除的 `nil`。** 在业务页另写表情映射表或手写 `Color(red:green:blue:)` 头像纹章既触犯红线一也会引入错误编号映射（如把反应值 `0` 误映为 `bgm24` 而非 `bgm67`）；`blockedUsers` 默认为 `.none` 或 `features` 默认为 `.full` 会在首帧异步读盘前闪现绝交用户与专注模式禁看的评分/社区；Swift 的 `try?` 会将 `throws -> T?` 扁平化为单层 `T?`，用 `if let x = try? await cachedCollection(...)` 接收时无法区分抛错与「成功读出已删除的 `nil`」，导致删除收藏后界面残留旧状态；此外，交互磁贴内严禁 `Button` 套 `Button`，`.refreshable` 必须 `await` 实际加载任务与 `Pager.waitForIdle()`。
> - 出事：B3.2 集成审计发现 `SubjectCommunitySectionView` 重复实现错误 `smileyCode(for:)`、`SubjectCharacterCircleAvatar` 重复 `MonoCircularAvatarView` 并含裸 RGB、`resolvedSubjectFeatures` 与 `blockedUsers` 首帧放行、海报菜单漏算 4 秒 `PendingMark`、光感章节砖嵌套双 `Button`、`SubjectEpisodesScreen` 重复挂载监听且用 `try?` 忽略删除后的 `nil` 收藏，以及多页 `.refreshable` 未等待异步流落定
> - 修好：切换至 `SmileyCatalog.code(ofReaction:)` 与 `MonoCircularAvatarView` 并删除 7 处死代码；`resolvedSubjectFeatures` 冷启动保守回退零社区零公共评分，`blockedUsers` 保持 `nil` 直至首包到达（楼层与分页列表同步骨架门控）；海报统一合并 `marks.pending` 并补撤销菜单；拆平章节砖同级 `Button`、分离常驻监听与可等待刷新任务、改用 `do/catch` 精确承接 `nil` 收藏，并在单集半屏内就地承接跨 `>15` 集确认弹窗
> - Seen 1×（2026-11-26）

> **仅靠 `deinit` 取消的 `AsyncStream` 观察任务严禁在 `for await` 循环外提前将 `[weak self]` 强引用升级为 `let self`；逐集进度写操作必须等待权威收藏流（`getCollection`）落定为 `.ready` 后才可放行（严禁把冷缓存或换号后的 `cachedCollection == nil` 当作未收藏传给 `EpTapCoordinator`），且必须同时订阅 `observeActive()`；凡接入 `DraftRepository` 的回复输入器须在发送前经 `checkCurrent` 校验归属、锁定发送期输入、并为异步草稿回填与写操作防重入维护编辑代数与同步前门锁。** 在无限 `for await` 循环外提前 `guard let self` 会导致页面出栈后模型无法释放；冷缓存或换号后仅读本地 `cachedCollection` 得到 `nil`（或他条目触发 `observeLocalChanges` 时把 `.pending` 覆写为 `.ready(nil)`）会让 `ProgressSubject.hasCollection` 误判为 `false`，触发 `CollectionModify(type: .startedByProgress)` 覆盖用户服务端既有收藏状态；草稿异步读库回填若不校验编辑代数会冲掉用户挂起期间新敲的文字，在配额 `await` 后才置位忙碌标志则会引发双击重复创建。
> - 出事：#20 审查依次指出详情/二级模型流任务在 `for await` 外强持有 `self`、`SubjectEpisodesScreen` 换号/冷缓存下把 `cachedCollection == nil` 当作未收藏且漏订阅 `observeActive()`、`EpisodeDiscussionModel` 发送前未调 `checkCurrent` 且草稿异步回填覆盖在途输入，以及 `IndexCollectSheetModel` 在 `await` 之后才置位忙碌标志
> - 修好：#20 全部流任务改为每次迭代内解包 `[weak self]`；`SubjectEpisodesScreen` 与 `SubjectStatsScreen` 接入权威 `getCollection` 流与 `refreshEpisodeWatchStates`（避免二级页冷缓存或换号仅读空本地库），与 `SubjectDetailViewModel` 统一以 `ensureCollectionBaselineReady()` 及 `ensureWatchStatesBaselineReady()`（基于 `Load<[Int: EpisodeStatus]>` + `watchHistoryLedger` 校验就绪并提供失败重试）双重门控全部章节进度变更且避免无关本地通知将 `.pending` 冲成就绪态，补齐 `observeActive()`，并令初始章节百集分段与光感横轨锚点在观看状态真正就绪后才锁定（保留用户显式手选分段）；`MonoPresentation.projectWorks` 与推荐/单行本全部海报角标统一同时校验 `publicRatings && coverScores`（保留评分排序与统计不受影响），章节砖/曲目讨论入口及单集讨论双宿主全链路联动 `AppFeatures.community` 动态门控，`MonoRepository` 广播 `MonoCollectionChange` 且 `MonoScreen` 重返页面静默对齐，人物配音角色与作品社区分页在过滤后出现空页但仍有 `hasMore` 时自动继续翻页直至确认为空，作品吐槽与单集贴表情按评论 ID 串行防重入、绑定代数防旧回滚并在评论流刷新回包时按写世代合并在途/刚完成的反应结果，单集深链 `focusPostId` 命中折叠楼中楼时自动展开并滚至目标子回复，`CalendarViewModel` 直读本地在追快照合并前同步执行 `NsfwControlling` 可见性过滤与 `watchHistoryCurrent` 校验并在未就绪时由 `CalendarPresentation` 回退至收藏 `epStatus` 计数；`EpisodeDiscussionModel` 与 `MonoReplyComposerSheet` 补齐 `sessionState` 重绑、`checkCurrent` 守卫、发送锁及 `composerEditGeneration` 防回填覆盖；`IndexCollectSheetModel` 改为在启动 `Task` 前同步置位忙碌标志、在创建期间禁用表单并按快照守卫清理字段、以及以写世代守卫防止在途归属刷新覆盖已完成写入
> - Seen 1×（2026-11-26）

> **液态玻璃容器（`GlassEffectContainer`）内严禁包裹弹性 `Spacer` 且含空格的复合胶囊徽章须显式声明 `.lineLimit(1)` 与 `.fixedSize(horizontal: true, vertical: false)`；`ImmersiveHeroScrollView` 海报可读性暗角须置于 `HeroBottomDissolveMask` 遮罩之内而非不透明盖死底边。** 将 `Spacer(minLength: 0)` 放进 `GlassEffectContainer` 并在未锁死水平尺寸的胶囊内渲染含半角空格的 `"★ 9"`，会让 `HStack` 协商宽度时优先在空格处将星级徽章拆成上下双行；而在 `HeroBottomDissolveMask` 外侧另叠加一层在 `y = heroHeight` 处达 `100%` 画布色的遮罩，会截断底层 `ImmersiveHeroBackdrop` 向下延伸 `420pt` 的氛围余晖，在头图与正文简介交界处切出突兀的水平色阶断层。
> - 出事：B3.2 合入后经 Xcode MCP `RenderPreview` 深浅双色像素复验 `SubjectDetailScreen` 时，发现底部拇指坞 `✓ 在看` 内的 `"★ 9"` 折为上下两行，且海报溶底与简介首行之间存在一道水平背景断层线
> - 修好：将 `Spacer` 移出 `GlassEffectContainer` 并为 `SubjectBottomThumbDockView` / `SubjectThumbDockRatingBadge` 补齐单行定宽约束与 `ImageRenderer` 挤压回归单测；将 `heroReadabilityScrim` 收归 `HeroBottomDissolveMask` 内部随海报一同羽化归零，使底层氛围余晖无断层自然过渡至纯黑/暖白画布
> - Seen 1×（2026-11-26）

> **全幅沉浸头图与单肖像径向背板的下拉拉伸必须读取 `.global` 坐标系 `minY` 将顶边物理锁死在 `y = 0`，且 `CoverAmbientPalette` 氛围尾高须克制收敛（`<= 140pt`）并随画布无缝归零。** 在带顶部安全区内边距的 `ScrollView` 内，若按已含安全区增量的局部视口坐标计算下拉量，`.refreshable` 悬停与下拉期间顶边仍会下移露底；而把 `ImmersiveHeroBackdrop` 向下拖出 `420pt` 高饱和色块会让头图下方横陈整块有色底板、割裂纯黑/暖白画布。
> - 出事：真机级模拟器复验 `SubjectDetailScreen` 与 `MonoScreen` 时，下拉刷新顶边脱离物理 `y = 0`，且详情页头图下方拖出大面积高饱和色块
> - 修好：在 `HeroLayoutMetrics.physicalPullDownScale` 与 `MonoPresentation.backdropStretchScale` 统一以 `proxy.frame(in: .global).minY` 计算底锚点纵向拉伸比例，收敛 `CoverAmbientPalette` 明度饱和度并将 `ImmersiveHeroBackdrop` 余晖尾高压缩至 `140pt` 在简介区前平滑归零
> - Seen 1×（2026-11-26）

> **全应用评论、单集讨论与角色/人物留言必须严格复用唯一 `ChogumiCommentFloorView` 原语（红线一），贴贴交互唯一采用长按弹出的两行可视化 Bangumi 表情 `.popover`（`ReactionGridLayout`），`ScrollView` 内楼层长按须挂载 `.simultaneousGesture(LongPressGesture(..., maximumDistance: 10))` 而严禁裸用 `.onLongPressGesture`，提取的引用摘要须经 `excerptOf` 脱敏剧透且外发回复引用生成（`quoteExcerptOf`）须保留闭合 `[mask]...[/mask]` 剧透标签，引用跳转/深链命中折叠子回复前须显式覆盖展开态为 `true`。** 在作品详情、单集讨论与角色/人物页各自维护独立楼层组件会导致头像尺寸、状态胶囊位置（须紧随昵称右侧）、日期位置（须位于昵称正下方）、右上角 `★ N` 评分徽标与楼中楼折叠交互彼此漂移；用纯文字 `Menu` 罗列「贴贴 bgm67」或每层常驻灰底笑脸按钮既违背图形表情直觉也制造满屏胶囊噪音；在 `ScrollView` 全宽行上裸挂排他长按会拦截纵向滚动；将 `splitLeadingQuote` 提取的 `quote.excerpt` 直接传给 `Text(verbatim:)` 或在生成外发 `[quote]` 时用 `stripMarkupOnly` 剥掉 `[mask]` 标签，会把剧透作为裸明文展示或公开发布；用户曾手动收起回复串后 `replyThreadOverrides[anchorId] == false` 会压过自动高亮展开，导致点击引用无法滚至第 3 条之后的子回复。
> - 出事：B3.2 初版在作品吐槽、单集讨论与角色/人物留言分别编写三套楼层行视图且使用文字菜单选表情并常驻默认贴贴按钮；统一楼层初版 `CommentFloorGestureModifier` 挂排他长按手势抢占纵向滚动；#22 审查指出 `CommentFloorQuoteStripView` 直接渲染 `quote.excerpt` 泄露 `[mask]` 剧透、`quoteOf` / `quoteExcerptOf` 生成外发子回复引用时剥掉 `[mask]` 发布裸剧透，且 `EpisodeThreadContentView.jumpToPost` 在回复串被手动收起后未将展开覆盖置回 `true`
> - 修好：抽出 `CommentFloorPresentation`（含 `ReactionGridLayout` `4×2` / `6×2` 网格几何、`CommentFloorHeaderPresentation`、`CommentFloorQuotePresentation` 剧透脱敏与 `CommentFloorExpansionStore.expandRepliesIfNeededForTarget`）及全应用唯一 `ChogumiCommentFloorView`，令 `ChogumiModel.quoteExcerptOf` 保留闭合 `[mask]...[/mask]` 标签（80 字截断落于剧透内时自动闭合且兼容 `resolveQuoteTargets` 前缀反查），统一以 `.simultaneousGesture(LongPressGesture)` 长按弹出可视化两行 Bangumi 原版表情 `.popover`，在引用跳转与深链滚动前强制展开目标回复串，迁移三处调用方并彻底删除旧平行楼层与死代码
> - Seen 1×（2026-11-26）

> **`SubjectDetailModels.relationTableOf` 严禁将 Bangumi 兜底「其他」关系 ID（`99` / `1099` / `3099` / `4099`）划入 `.adaptation` 区间，且关联作品须按重要性与同序高分降序排列，并将核心剧情与书/影/动画主媒介改编置于联动游戏/音乐之前。** Bangumi 各媒介关系的末尾兜底编号恰落在千位区间尾端（如 `1000...1099` 中的 `1099`），若笼统按闭区间归为「不同演绎」，会把大量联动杂项抬进主线权重并挤出真正的续集与原作；同 `order` 下不按评分降序则会让低分衍生排在代表作前面。
> - 出事：实测热门动画详情页「关联作品」横轨时，编号 `1099` 等兜底「其他」条目与联动游戏排在首屏前排，直接续集与原作书籍被挤出预览窗口
> - 修好：从 `relationTableOf` 的 `.adaptation` 区间剔除 `99` / `1099` / `3099` / `4099` 保持 `.other`，同关系组同 `order` 按 `score` 降序决胜，并在 `overviewRelationCards` / `relationWeightSections` 将核心剧情及书籍/动画/三次元改编排在游戏/音乐改编之前
> - Seen 1×（2026-11-26）

> **本地模拟器安装验收前必须先核对当前 Booted 设备 UDID 并在 `simctl install` 后校验应用容器内二进制文件的修改时间（`mtime`）。** 本机同时存在多台模拟器或不同 DerivedData 产物路径时，未指定 Booted UDID 或未核验容器内二进制时间戳就汇报「已更新到模拟器」，会让负责人看到的仍是旧包。
> - 出事：本地构建后未切换至负责人当前打开的模拟器目标且未校验已安装 `.app` 二进制 `mtime`，导致屏幕上运行的仍是旧构建
> - 修好：构建与安装统一显式绑定当前 Booted 模拟器 UDID，安装启动后经 `xcrun simctl get_app_container` 核验应用包内可执行文件 `mtime` 与本次编译产物一致
> - Seen 1×（2026-11-26）

> **消费 `cachedNetworkStream(refresh: true)` 的视图模型必须对每一条 `Load` 子流统一先经 `Load.hiddenFailure(of:)` 转发被遮盖的刷新错误，再经 `Load.advance(to:)` 推进状态，严禁只手写 `if case .failed` 分支把 `.ready` 覆写回 `.pending` 或只转发主条目流却吞掉子模块刷新失败。** `cachedNetworkStream(refresh: true)` 在发起网络请求前会先发出一帧 `.pending`，若直接赋值 `load = next` 会把已就绪内容卸载成骨架屏闪烁；而对子模块（评分分布、章节、关联、推荐、收藏动态、角色/人物）仅调用 `advance(to:)` 却漏调 `hiddenFailure(of:)`，会在主条目成功而子模块刷新失败时静默保留陈旧图表/轨道且零失败提示。
> - 出事：实测作品详情及二级页下拉刷新时，`subjectLoad` 与子模块被首帧 `.pending` 覆盖导致整张 `ScrollView` 闪烁重绘；#23 审查指出 `SubjectStatsScreenModel` 等子模块流仅调用 `advance(to:)` 而未将 `hiddenFailure(of:)` 转发至 `FailureNoticeHost`
> - 修好：在作品详情、全量章节、关联、角色制作与统计透视全部 `Load` 订阅流统一封装先调 `hiddenFailure(of:)` 上报 `FailureNoticeHost`（过滤 `.sessionChanged` / `.notLoggedIn`）再调 `advance(to:)` 保持既有 `.ready` 内容零闪烁原地更新
> - Seen 1×（2026-11-26）

> **iOS 26 `.safeAreaBar(edge: .bottom)` 仅用于通栏输入坞，右对齐局部悬浮拇指坞须改用 `.safeAreaInset(edge: .bottom, spacing: 0)` 配 `.scrollEdgeEffectHidden(true, for: .bottom)`，且跨出胶囊边界的角标（`+N`）必须置于 `GlassEffectContainer` 外层 `ZStack` 之上。** `.safeAreaBar(edge: .bottom)` 会自动铺开横跨全屏宽度的底部滚动边缘模糊帘幕，遮挡角色页留言与详情页底部内容；而把向右上溢出的 `+1` 角标放在 `GlassEffectContainer` 内部子胶囊上，会被相邻液态玻璃容器合批渲染层压在下方截断。
> - 出事：实测作品详情与角色/人物页时底部出现全宽模糊遮罩条，且连点快速推进胶囊时右上角 `+1` 角标被右侧收藏玻璃胶囊遮挡
> - 修好：将作品详情与角色/人物页底部悬浮拇指坞切换为 `.safeAreaInset(edge: .bottom, spacing: 0)` + `.scrollEdgeEffectHidden(true, for: .bottom)`；在 `SubjectBottomThumbDockView` 外层 `ZStack` 以镜像锚点层（零 `GeometryReader`，配 `1.5pt` 画布色光圈描边）将 `+N` 角标置于 `GlassEffectContainer` 上方，并补齐 `ImageRenderer` 像素可见性单测
> - Seen 1×（2026-11-26）

> **非实景海报的顶部径向氛围背板（`MonoAmbientStageBackdrop`）须挂载于 `ScrollView` 外层并声明 `.ignoresSafeArea(edges: .top)` 由 `scrolledY` 驱动高度与位移；实景全幅海报（`ImmersiveHeroScrollView`）的有色氛围余晖必须严格约束在随内容滚动的 `ImmersiveHeroBackdrop` 过渡区内，深色模式固定视口底层必须复用唯一 `ChogumiDarkAmbientHaloOverlay` 维持中性顶光 + 下半屏纯黑 `#000000`；新增分段轨道、微雕键帽的全部尺寸、线宽、阴影、动效与字阶须统一经 `SubjectDetailMetrics`、`ChogumiControlMetrics`、`ChogumiMotion` 与 `ChogumiTypography` 收口，严禁手写内联几何字面量或绕过 `ChogumiTypography` 直调 `.font(.system(...))` / `.caption2`。** 将纯渐变背板放在 `ScrollView` 内靠局部缩放补偿下拉时，`UIRefreshControl` 顶内边距会在物理顶边切出空白缝；在 `ScrollView` 之外铺设直达底边（`location: 1.00`）的有色 `afterglow` 渐变会让深色模式滚过头图后下半屏永久残留蓝黑等封面色偏，违背纯黑画布规范；在视图或样式层散落 `spacing: 2`、`lineWidth: 1`、`offset(y: 1)` 或 `.font(.system(.caption2, ...))` 则会脱离统一尺度与 8 级字阶表。
> - 出事：角色/人物页下拉刷新悬停时顶部氛围背板与屏幕顶边脱开露白，作品详情头图下半过早发雾；#23 审查依次指出 `ImmersiveHeroScrollView.ambientBaseCanvas` 在深色视口底部保留有色 `afterglow` 导致滚过头图后下半屏无法回到纯黑 `#000000`、`EpisodeRangeSlidingTrack` / `EpisodeKeycapSurface` / `ChogumiTactileKeyButtonStyle` 存在内联几何魔数，以及章节网格与讨论触发标签绕过 `ChogumiTypography` 直调 `.font(.system(...))`
> - 修好：将 `MonoAmbientStageBackdrop` 移至 `ScrollView` 外层 `ZStack(alignment: .top)` 贴死物理 `y = 0` 并经 `MonoPresentation.backdropLayout` 同步下拉延展与上滑跟随；将有色余晖限制在随内容滚动的 `560pt` `ImmersiveHeroBackdrop` 内，抽出 `ChogumiDarkAmbientHaloOverlay` 由 `ChogumiCanvasBackdrop` 与 `ImmersiveHeroScrollView.ambientBaseCanvas` 共用使深色下半屏完全归零至纯黑 `#000000`（补充 `ImageRenderer` 像素级黑场单测），同时将分段轨道、微雕键帽斜边线宽、按压缩放/位移、色板阴影及全部章节文字字阶统一收口至 `SubjectDetailMetrics`、`ChogumiMotion.keycapPress` 与 `ChogumiTypography`
> - Seen 1×（2026-11-26）

> **`EpPendingVisual` 必须以 `showsIncrementBadge` 严格区分「逐集快速推进（`.advance`）」与「直接点按章节砖跳转/回退（`.watchUpTo`）」。** 用户在章节横轨或全量网格直接点选某一集（尤其是回退已看进度）时虽共用 1.5 秒合并窗口，但并非增量 `+1` 操作，若混用同一计数展示会在底部快速推进胶囊与进度页胶囊上冒出误导性的 `+1` 角标。
> - 出事：在作品详情直接点按章节卡片回退进度后，底部快速推进胶囊在 1.5 秒防抖期内错误弹出 `+1` 角标
> - 修好：在 `EpPendingVisual` 与 `EpTapCoordinator` 新增 `showsIncrementBadge`（`.watchUpTo` 置 `false`、后续 `.advance` 置 `true` 并从 `+1` 重新计起），统一接入 `SubjectThumbDockPresentation`、`SubjectThumbDockQuickPill` 与 `ProgressActionPill`
> - Seen 1×（2026-11-26）

> **实景全幅封面海报（`ImmersiveHeroScrollView`）必须拆分为 `ScrollView` 外层贴顶的 `HeroPinnedBackdropHost`（声明 `.ignoresSafeArea(edges: [.top, .bottom])`）与 `ScrollView` 内前景槽，并由独立隔离的 `@Observable` 滚动偏移模型驱动 `frame(height: heroHeight + pullDown)`，严禁将封面留在 `ScrollView` 内依赖 `.visualEffect` 局部缩放。** 在 `ScrollView` 内容树内用 `.visualEffect` + `.scaleEffect(anchor: .bottom)` 补偿下拉时，大跨度下拉与 `UIRefreshControl` 偏移仍会把海报从物理顶边 `y = 0` 拉开切边；而若把高频 `scrolledY` 存为父容器 `@State`，120Hz 滚动会在滚过头图后每帧重算整个详情正文 `bodyContent()`。
> - 出事：真机级模拟器大跨度下拉作品详情页时，全幅封面仍被从屏幕顶边拉下露出断边
> - 修好：新增 `HeroLayoutMetrics.pinnedArtworkLayout`（任意下拉幅度 `offsetY == 0`、`effectiveHeight = heroHeight + pullDown` 无上限贴合，上滑 `-scrollUp` 1:1 跟随）与隔离的 `@Observable HeroScrollOffsetModel`，将 `ImmersiveHeroBackdrop` 与 `SubjectHeroArtworkBackdropView` 移至 `ScrollView` 外层 `HeroPinnedBackdropHost` 物理锁死顶边 `y = 0`（滚出过渡区后钳制偏移零正文重绘），同时保留深色下半屏纯黑 `#000000` 画布
> - Seen 1×（2026-11-26）

> **异步 `watchStates` 驱动的章节键帽状态切换必须挂载统一的 `.episodeKeycapStateFeedback` 原语，保持静息与脉冲期恒定视图层数，并配套邻项涟漪错峰、交互后横轨平滑居中与计数 `.contentTransition(.numericText())`。** 点击章节或快速推进胶囊时状态经异步流写回，若不为键值变化绑定显式材质过渡、可打断微弹光晕、以点击项为中心的向外错峰以及首次锚定后的横轨平滑居中滑动，色彩与焦点会在无动画帧突兀硬切，且在脉冲中条件增删视图分支会破坏恒定层数纪律。
> - 出事：实测作品详情章节横轨与全部章节 5 列网格时，仅按下瞬间有微弱缩放，异步状态落定、批量标记「看到此处」与下一话焦点推进均呈生硬跳变
> - 修好：抽出 `EpisodeVisualCategory`、`EpisodeFeedbackTransition`（`resolvePulse` / `waveDelay`）与恒定层数的 `.episodeKeycapStateFeedback`（可打断代数守卫微弹、翠绿/钴蓝描边光晕、沉静撤回回落及 `accessibilityReduceMotion` 150ms 淡变零错峰），令 `EpisodeKeycapSurface` 斜边改用透明度过渡保持层数恒定，在首屏横轨与全量网格统一接入向外涟漪错峰、交互后 `ChogumiMotion.wheelSlide` 居中滑动及计数/快捷胶囊 `.contentTransition(.numericText())`
> - Seen 1×（2026-11-26）

> **`.blur(..., opaque: true)` 在浅色外观下作用到含透明通道的占位视图时会按透明黑底合成出深灰横带；凡采用不透明高斯模糊延展头图，必须在 `.blur(..., opaque: true)` 之前垫入实色封面氛围底色并向双层 `SubjectPoster` 同步透传不透明 `placeholderColor`。** `SubjectPoster` 浅色默认占位色 `Color.primary.opacity(0.08)` 含 92% 透明通道，直接传入 `opaque: true` 高斯模糊会与 `(0, 0, 0, 0)` 预乘并强制不透明化，在浅色画布中央拉出明显灰黑带。
> - 出事：#25 经 Xcode MCP `RenderPreview` 验收浅色 `SubjectDetailScreen` 时，头图模糊延展区出现大面积深灰带
> - 修好：#25 在 `HeroProgressiveBlurArtworkBackdrop` 模糊前垫入实色 `ambientPalette.crestColor(for: colorScheme)` 并为头图双层 `SubjectPoster` 传入相同 `placeholderColor`，浅色模式恢复清透平滑过渡
> - Seen 1×（2026-11-27）

> **窄海报顶行双角标在 `HStack` 内与 `Spacer` 共处时，严禁只给右侧角标加 `.layoutPriority(1)` 而让左侧角标与 `Spacer` 共享默认优先级 `0`；应使用 `spacing: 0` + 左徽标 `.layoutPriority(1)` + `Spacer(minLength:)`（默认 `0`）+ 右固定宽徽标 `.layoutPriority(2)`。** 若仅右侧提升优先级，SwiftUI 会将剩余宽度平分给左侧角标与 `Spacer`，即使总宽充裕也会把左侧 2 字短徽标压成 `"..."`；而 `HStack(spacing:)` 再加 `Spacer(minLength:)` 还会三倍叠加最小间隙。
> - 出事：#25 经 Xcode MCP `RenderPreview` 验收 `MonoScreen` `112pt` 作品卡时，初版未锁定右侧优先级使 `"✓ 在看"` 截成 `"✓ ..."`；仅给右侧加 `.layoutPriority(1)` 后又导致左侧 `"配角"` 被 `Spacer` 挤成 `"..."`
> - 修好：#25 将 `SubjectPosterBadgeCard` 顶行改为 `HStack(spacing: 0)`、左徽标 `.layoutPriority(1)`、中 `Spacer(minLength: ChogumiSpacing.xxs)`、右收藏徽标 `.fixedSize(horizontal: true, vertical: false).layoutPriority(2)`，像素复验双角标均完整无截断
> - Seen 1×（2026-11-27）

> **多键调色板缓存的二级索引（如 `subjectId -> palette`）必须绑定规范主键（`canonicalKey`）并在命中前校验一致性；并行加载的社区摘要等子分区必须各持独立 `Load<T>` 经 `outcomeOf` 与 `advanceAndReport` 呈现内联失败重试，严禁以 `try?` 吞错后渲染确认空态。** 仅凭 `subjectId` 回退命中旧调色板并回写新 `canonicalKey`，会在条目更换封面后永久复用并污染新键色彩；把并行的长评/讨论版/目录预览用 `try?` 静默归空，会在网络波动时向用户误报「暂无长评/讨论/目录」且无重试入口。
> - 出事：#25 审查指出 `CoverAmbientPaletteCache.resolveImmediate` 在条目换图后复用并写脏新 `canonicalKey`，且 `SubjectDetailViewModel.loadCommunitySummary` 用 `try?` 吞掉三栏预览错误并误展示空态
> - 修好：#25 将 `bySubjectId` 改为保存 `SubjectEntry(palette:canonicalKey:)` 仅在同键时复用（补先红后绿回归单测），将社区摘要拆为 `reviewsPreviewLoad` / `topicsPreviewLoad` / `indexesPreviewLoad` 三条独立 `Load<[Item]>`，经 `outcomeOf` + `advanceAndReport` 推进并在失败时渲染内联 `SectionFailureView` 与 `retryCommunitySummary()`
> - Seen 1×（2026-11-27）

> **纵向滚动页的顶/底留白必须通过 `.contentMargins(.top/.bottom, ..., for: .scrollContent)` 声明而非在 `ScrollView` 内对 `VStack` 加 `.padding(.top)` 后再 `ScrollViewReader.scrollTo(内部 0pt 锚点, anchor: .top)`。** 置于 `.padding(.top)` 内部的 `0pt` 锚点坐标位于上内边距之下，切页调用 `scrollTo(..., anchor: .top)` 会直接跳过上边距并把首排卡片顶进 `.scrollEdgeEffectStyle(.soft, for: .top)` 顶部虚化区，需要用户手动下拉回弹才复位。
> - 出事：实测「进度」页切换收藏状态时，第一排作品封面整体向上抬升并被顶部软边缘虚化截断
> - 修好：#26 移除 `ScrollViewReader` 与内嵌 `scrollTopAnchorId`，改为每状态页独立 `ScrollView` + `.contentMargins(.top/.bottom, ..., for: .scrollContent)` + `ScrollPosition(edge: .top)`（仅筛选/排序变更时复位，切页保持顶边距绝对稳定）
> - Seen 1×（2026-11-27）

> **严禁在 `navigationDestination` 目标视图外层挂载无条件覆写 `transaction.animation` 的 `.transaction` 修饰符，且带 `@ScaledMetric` 定宽多列的列表元信息行（如 `ChogumiTabularMetaRow`）必须具备零 `GeometryReader` 的窄宽/无障碍大字号堆叠回落（禁止无界横向 `.fixedSize` 撑破卡片）。** 对压栈目标根视图全局写 `transaction.animation` 既无法接管 `NavigationStack` 原生推入/返回，又会强行给子页内 `withTransaction(Transaction(animation: nil))` 与 `allowCrossFade: false` 注入 150ms 动画；而单行三列若对随 Dynamic Type 放大的最小列宽叠加强制横向 `fixedSize`，在 `AX1–AX5` 无障碍大字号下会挤没作者列并溢出卡片边界。
> - 出事：#26 内部审查指出 `DestinationTransitionPolicyModifier` 在减弱动态下全局覆写压栈目标 `transaction.animation`，Codex 审查指出 `ChogumiTabularMetaRow` 在无障碍大字号下 `72pt + 80pt` 缩放列会挤压作者名并溢出卡片
> - 修好：#26 移除压栈目标的全局 `.transaction` 覆写并令 `ChogumiTransitionPolicy` 将原生导航栈推入/返回保持 `.systemDefault`；为 `ChogumiTabularMetaRow` 引入自定义 `TabularMetaRowLayout`（常规宽单行 `.firstTextBaseline` 定宽右齐、窄宽或 `dynamicTypeSize.isAccessibilitySize` 自动降级纵向堆叠且移除横向 `.fixedSize`），补充先红后绿回归单测覆盖
> - Seen 1×（2026-11-27）

> **跨 `UIHostingController` 边界的失败横幅底部避让不得仅靠 SwiftUI `PreferenceKey` 传递，必须同步向 `@Observable FailureNoticeCenter` 按视图作用域注册并在离屏注销。** 当全局 `FailureNoticeHost` 挂在顶层根壳而推入子页位于独立 `UIHostingController<TabStackHostView>` 内时，子页上报的 `PreferenceKey` 无法穿透 UIKit 容器边界，导致失败提示横幅回落到默认底边距并压在作品详情或角色页的底部悬浮拇指坞上。
> - 出事：作品详情页在接口超时弹失败横幅时，`FailureNoticeBanner` 压在右下角「✓ 在看」悬浮拇指坞上方
> - 修好：在 `FailureNoticeCenter` 增加按 `UUID` 隔离的 `registerBottomInset(_:id:)` / `unregisterBottomInset(id:)` 与 `registeredBottomInset`，`FailureNoticeHost` 取 `max(preferenceInset, registeredInset)` 并下发 `.environment(\.chogumiFailureNotices, center)`，`chogumiNoticeBottomInset(_:)` 同步写偏好键与作用域注册并在 `onDisappear` 自动注销，覆盖 `SubjectDetailScreen`、`EpisodeDiscussionScreen` 与 `MonoScreen`
> - Seen 1×（2026-11-27）

> **实现任何交互状态机、排序锚定、级联节奏或共享社交布局前，必须先核对并直接复用成熟安卓端（`../Chogumi`）的交互逻辑而非另起简化版；进度列表与个人收藏搜索一旦展示非空内容即锁定 `stableOrder` 锚定（后台同步期间绝不解锁），仅在显式刷新、切筛选/排序或切账号时立刻重排并重新锁定。** 自行加上的 `statusIsLoading ? nil : anchoredIdsByStatus[status]` 绕过守卫会在冷启动或慢网后台同步期间失效，使点击中间作品 `+1` 后条目立即跳回首位——这是安卓端早已修好并写明注释的成熟逻辑，重写偏离反而引入返修。
> - 出事：实测进度页网格点击中间作品 `+1` 时条目跳回首位（慢网或同步在途期间 `loadingStatuses` 绕过了 `anchoredIdsByStatus`），同时清查出兄弟模块个人收藏搜索 `SearchViewModel` 亦缺少 `stableOrder` 锚定
> - 修好：对齐安卓 `ProgressViewModel.kt` + `StableOrder.kt`，移除 `ProgressViewModel.reprojectStatus` 的 `statusIsLoading` 绕过并在 `startCollectionSync(resetOrder: true)` 立刻重排锁定，同时为 `CollectionSearchMatcher.filterAndSort` 与 `SearchViewModel` 补齐 `stableOrder` 原位锚定与回归单测
> - Seen 1×（2026-11-27）

> **详情页章节横轨不得靠动态滑动窗口裁切前缀节点，章节键帽推进与回退必须采用四层静态渐变透明度溶合与两套独立色彩物理（前进翡翠左→右微弹左移 vs 后退暖琥珀右→左无弹跳微沉右移归中融蓝），且全部过渡与扫光层须常驻挂载并经 `.keyframeAnimator` 驱动、全部几何与端点参数收口至共享度量常量。** 超过 36 集时按 `anchorIdx - 12 ..< anchorIdx + 24` 裁切前缀会在每次点击时从 `HStack` 头部删除/插入 164pt 卡片，触发视觉篡位与重叠；单渐变色标改值在 SwiftUI 中会硬切而非插值；用 `if opacity > 0.001` 条件挂载叠层并在同一事务内把 `sweepOpacity` 先置正再立刻设动画终点为 `0`，会被 SwiftUI 合并为终值 `0` 直接吞掉整个扫光动画并破坏恒定层数纪律；而将扫光高度倍率与起止偏移写死在视图层会违背集中度量规范。
> - 出事：实测长篇作品详情章节横轨点按打卡后卡片瞬间篡位、色彩硬跳，且全量章节页回退集数缺乏独立倒带反馈；#27 Codex 审查指出 `EpisodeKeycapStateFeedbackModifier` 对过渡与扫光层使用 `if opacity > 0.001` 条件挂载并同步归零 `sweepOpacity` 导致扫光被吞，且扫光几何倍率与起止点散落内联字面量
> - 修好：#27 移除 36 集前缀裁切，横轨改用 `LazyHStack` + iOS 26 `ScrollPosition` 保留全量正片；将 `EpisodeKeycapSurface` 改为四层静态渐变透明度 120Hz 交叉溶合，抽出 `ChogumiEpisodeFeedbackColors`、`EpisodeCascadePlan` 与 `EpisodeCascadeCoordinator` 供横轨与 5 列网格共享；将 `advanceWash`、`retractWash` 与 `sweep` 全部改为常驻挂载并以原生 `.keyframeAnimator`（`MoveKeyframe` + `CubicKeyframe` + `LinearKeyframe`）驱动扫光，全部倍率、起止偏移与抖动系数统一收口至 `SubjectDetailMetrics`
> - Seen 1×（2026-11-27）

> **凡承载阴影或外发光的横向 `ScrollView(.horizontal)` 必须声明 `.scrollClipDisabled()`，避免滚动视口底边把卡片投影切成平直伪影带。** `ScrollView` 默认按自身 bounds 裁切子视图绘制，当内部键帽投影半径加偏移超出竖向内边距（如 `shadowRadius: 9, y: 4` 配 `padding(.vertical, 8)`）时，投影下缘会在整排卡片正下方被横刀截断；开启 `.scrollClipDisabled()` 后阴影可自然溶入画布，外层纵向 `ScrollView` 仍保持屏幕左右边界裁切。
> - 出事：实测作品详情页「章节进度」横轨下方出现一道平直灰影伪影带，同类的全量章节分段滑轨（`EpisodeRangeSlidingTrack`）亦存在同类裁切隐患
> - 修好：为 `SubjectLuminousEpisodesRailView` 与 `EpisodeRangeSlidingTrack` 的横向 `ScrollView` 补齐 `.scrollClipDisabled()` 并经预览像素复验确认阴影平滑消散
> - Seen 1×（2026-11-27）

> **在 `HStack` 内用无定宽约束的 `Color.clear.frame(height: 1)` 配合 `.frame(minWidth:)` 做缺省列占位会贪婪吞掉一半行宽并把相邻列推偏；社区与目录类列表行统一采用 2×2 四角锚定原语 `ChogumiEditorialCornerRow`（左列标题/作者、右列右上计数或 `+N` 微囊叠右下补零日期）。** `Color.clear` 无固定宽度时会向 `HStack` 提出无限宽需求，当 `replyCount == 0` 触发空分支时直接与左侧 `VStack` 平分行宽，将讨论版 0 回复行的日期推到行中偏左；而把 `共 N 项` 单独悬在目录卡底行中段也会制造孤列与失衡重心。
> - 出事：实测讨论版首行 0 回复话题日期被推至卡片左半区，关联目录 `共 XXX 项` 悬浮于底行中段破坏视觉重心
> - 修好：在 `ChogumiUI/TabularMetaRow.swift` 抽出 `ChogumiEditorialCornerRow` 与 `ChogumiReplyCountPill`，移除 `Color.clear` 占位，统一收口关联目录、讨论版、长评列表、社区滑轨摘要与角色/人物收录目录全部调用方，并补齐 `ImageRenderer` 像素对齐与无障碍大字号堆叠回归单测
> - Seen 1×（2026-11-27）

> **作品详情全幅头图前景必须请求 Bangumi 未压缩原图（`/pic/cover/l/...`，`maxPixelSize: nil`）并跨像素档复用列表已解码缩略图作零闪烁垫图，绝不得对竖版全幅封面传 `kCGImageSourceThumbnailMaxPixelSize = 1200`。** ImageIO 的 `kCGImageSourceThumbnailMaxPixelSize` 限制的是最长边（竖版封面的高度），`1200` 会把常见 `0.7:1` 竖版封面宽度压至约 `800–850px`，在 `3x` 高分屏全幅头图上明显发糊；同时 `BgmWeb.coverURL(..., quality: .original)` 若不剥离 `/r/{N}`、`/r/{w}x{h}` 缩放前缀并升级旧段 `/pic/cover/{c|m|s|g}/` 为 `/pic/cover/l/`，也会在冷缓存来自旧路径时停留在低清图。
> - 出事：实测作品详情页顶部沉浸式封面画质偏软，`SubjectHeroArtworkBackdropView` 受 `heroPosterMaxPixelSize = 1200` 降采样且 `BgmWeb` `.original` 档未规范化缩放前缀与旧尺寸段
> - 修好：升级 `BgmWeb.coverURL` / `thumbnailURLs` / `canonicalCoverKey` 统一规范化原图路径，移除 `heroPosterMaxPixelSize` 令头图前景以 `.original` + `maxPixelSize: nil` 解码、模糊背景图层降为轻量 `200px`，并令 `DecodedImageMemoryCache.firstImage` 支持跨 `maxPixelSize` 命中已解码缩略图零闪烁垫图，补齐先红后绿回归单测
> - Seen 1×（2026-11-27）

> **本地逐集观看状态必须通过 `WatchStateStore.observeLocalChanges()` 独立响应式流即时通知全部观察页（对齐安卓端 Room 响应式 DAO），严禁借用去重后的 `EpTapCoordinator.observeActive()` 充当数据变更通知，且特别篇失败后的服务端回查与回滚必须位于串行提交锁外。** 特别篇不走正片防抖窗口（不发 `observePending()`），先前 `insertActive` 还排在本地写库之前触发竞态，且连点第 2–5 个特别篇时 `activeSubjects` 已包含该条目被集合去重静默吞掉，导致界面全程零反馈直到全部网络请求完成并 `settle()` 才集体变绿；同时把失败回滚 `GET` 串进 `lastSpecialTask` 会令一次超时或 500 拖死后续特别篇提交。
> - 出事：实测剧集特别篇连点后界面毫无反应、等待全部网络响应后突然集体变绿
> - 修好：为 `WatchStateStore` 增加 `observeLocalChanges() -> AsyncStream<Set<Int>>` 并在全部 7 个观察页接入订阅；在 `EpTapCoordinator` 中将 `insertActive` 移至本地乐观写成功后，拆分 `lastSpecialSubmitTask` 仅串行网络提交、把失败回查与单集回滚移出提交锁并接入取消透传，同时在全部章节页补齐特别篇即刻双色动效反馈与零 `sleep` 并发回滚回归单测
> - Seen 1×（2026-11-27）

> **进度页与全站搜索结果页必须共用同一套原生 `NavigationStack` + `.toolbar` + 共享 `ChogumiWheelPagerStage` 1:1 滚轮翻页框架，进度页搜索须原地弹出并与全站搜索彻底解耦；同一页面严禁出现两套重复交互控件或重复状态横幅，工具栏交互优先语义图标而非文字；按排序分槽复用的 `Pager` 仅允许在排序切换导航（`.sortChanged`）时跳过已就绪/在途同条件槽位，显式重提交（再次按搜索、点历史记录）必须清空兄弟排序槽并保留当前 `Pager` 让 `Pager.show(sameKey)` 走绕过本地首屏缓存的网络 `refresh`。** 另起 `SearchTopControlBar` 与无手势单滚动页不仅让全站搜索丢掉左右跟手滑切排序能力，还在同屏堆叠了顶栏分割线、文字胶囊范围切换、重复的「全部筛选条件 ›」、已选筛选横幅及海报下方年份/排行；同时进度页另开独立搜索页与「全站/进度」切换胶囊造成交互耦合；此外按基准条件盲目复用排序槽会把用户的显式重提交（含空结果重试）误判为排序切回而跳过 `Pager.show`，若在显式重提交时销毁重建当前 `Pager` 又会令首屏误走 `reuseFirstPage: true` 命回本地旧缓存。
> - 出事：实测进度列表卡片眉栏冗余（类型/年份/已播未看），进度页点搜索跳转独立页且底栏残留「全站 ⌄」，全站搜索页出现顶部分割线、文字范围胶囊、与右上角筛选圆钮重复的「全部筛选条件 ›」和「1 项筛选」横幅、海报下年份/排行，且无法像进度页一样左右跟手滑切排序；#30 审查指出 `SearchViewModel.submit` 仅靠基准条件相等判定排序切回，导致相同条件显式重提交被误跳过刷新
> - 修好：抽出共享 `ChogumiWheelPagerStage` / `ChogumiWheelSwipeController`（`ChogumiUI`）与 `ChogumiSearchThumbDock` 供进度页与全站搜索共用，移除进度列表眉栏、独立 `CollectionSearchStageView` 与 `SearchTopControlBar`，改由 `AppRouter.isProgressSearchActive` 驱动进度页原地弹出底部搜索框，全站搜索迁移至原生 `NavigationStack` + `.toolbar`（圆形纯图标范围 `Menu`、无分割线、无重复筛选入口/横幅、语义 `trash` 图标、海报下仅保留标题）；抽出纯裁决函数 `SearchPresentation.resolveSubjectSortSlotAction` 严格区分 `.sortChanged` 缓存复用与显式重提交原地 `refresh`（清空兄弟槽位），并补齐回归单测
> - Seen 1×（2026-11-27）

> **凡负责人拍板定案的视觉、交互或架构规则，必须在同一 PR 内同步补齐 `tools/guards/` 静态门禁（含 Python 单测）与 Swift 回归测试，禁止只靠文档或记忆防止平行实现与退化；静态门禁扫描器解析 Swift `#if` / `#elseif` / `#else` 预处理块时必须按条件语义区分 `DEBUG`、`!DEBUG` 与无关平台条件（如 `#if os(iOS)`），严禁在 `#else` 无条件取反布尔栈。** 仅把设计定案写进文档仍挡不住后续页面另起第二套布局、重新引入已删除的冗余控件或漏掉 `#if DEBUG` / `.scrollClipDisabled()` / `.toolbar(removing: .title)` 等已踩过的坑；而用单个布尔栈在 `#else` 无条件翻转会误把 `#if os(iOS) ... #else`（macOS 生产分支）当作 `DEBUG` 代码剥除或放行裸 `#Preview`。
> - 出事：前几轮拍板定案后的同类页面（如进度页与全站搜索页）演化出两套视图框架与重复控件，`PageStateViews.swift` / `WheelCapsulePicker.swift` 遗留 4 处裸 `#Preview` 未包裹 `#if DEBUG`；#30 审查指出 `tools/guards/sources.py` 的 `strip_debug_blocks` 在非 `DEBUG` 条件 `#else` 无条件取反（连带清查出 `check_data_and_concurrency.py` 的 `check_preview_in_debug` 存在同类问题）
> - 修好：建立 `tools/guards/`（`sources.py` 共享 `iter_lines_with_debug_state` 严格区分 `debug` / `not_debug` / `other` 条件，连带收口 `strip_debug_blocks` 与 `check_preview_in_debug`，配套 `check_ui_tokens.py` / `check_shared_primitives.py` / `check_progress_and_search.py` / `check_data_and_concurrency.py` 及 20 项单测）与 `./tools/ci/check.sh`，在主干 `main` 验证红出 49 项进度/搜索契约违例与 4 项裸 `#Preview` 后于本分支全绿通过，并写入 `AGENTS.md`、`docs/code-standards.md` 与 `docs/dev/workflow.md`
> - Seen 1×（2026-11-27）

> **外层 1:1 横向翻页舞台（`ChogumiWheelPagerStage`）必须同时向嵌套水平 `UIScrollView` 与声明 `.chogumiWheelSwipeExcluded()` 的自定义水平交互区让渡触点，并在列表整理态（挂载 `.swipeActions`）停用外层翻页；原生 `List` 零按钮重排须组合 `.environment(\.editMode, .constant(.active))` + `.deleteDisabled(true)` + `.onMove` + `.swipeActions`；泛型 SwiftUI 视图禁止声明 `static let` 存储属性；探索页布局必须以 `Load<ExploreTypeLayout>.pending` 等待持久化布局落定后再渲染与发起请求，且会话/NSFW 重置须通过 `contentResetGeneration` 重触发已挂载方块与年代刻度尺的 `.task(id:)`。** 直接在外层捕获全部水平拖移会与影院画廊、3D 封面流、物理卡堆、精密年代刻度尺及整理行左滑删除冲突；若未加 `.deleteDisabled(true)`，SwiftUI `List` 编辑态会自动在每行左侧塞出红圆减号按钮；在 `ExploreViewModel.init` 预填 `defaultShelfLayout` 会在持久化配置返回前闪现被隐藏模块并发出无效请求；而会话切换清空 `tileWorks` 与 `shownTilesByType` 却不变更 `.task(id:)` 键会让已挂载方块与年代刻度尺永久停留在空/加载态。
> - 出事：探索页原型 v1 照搬安卓每行 `↑ ↓ ×` 按钮与厚重四宫格入口被负责人否决；泛化 `SearchFilterSheetView` 时 `static let monthColumns` 触发编译报错；`SearchScreen.swift:254` 遗留用户可见文案「固定到探索页货架」；#31 Codex 审查指出 `ExploreViewModel.init` 预填 `defaultShelfLayout` 抢跑渲染/拉取，且 `handleSessionOrNsfwChanged` 清空 `shownTilesByType` 后已挂载方块与年代刻度尺无法重触发加载
> - 修好：按批准的 v2 方案落地全幅影院头图、单排 46pt 融合玻璃控制台、8 种作品样式与 5 种方块画法；在 `WheelPagerStage.swift` 补齐嵌套水平滚动检测与 `.chogumiWheelSwipeExcluded()` 窗口弱表包围盒避让，在 `ExploreArrangeViews.swift` 用 `.deleteDisabled(true)` + `.onMove` + `.swipeActions` 实现零行内按钮整理并经 `SearchFilterSheetController` 复用唯一 `SearchFilterSheetView`（改计算属性 `static var`）；将 `ExploreViewModel` 改为 `layoutLoadByType: [SubjectType: Load<ExploreTypeLayout>]`（未读完前渲染同框架骨架且不发起拉取）并引入 `contentResetGeneration` 接入 `ExploreTilesShelfView` 与 `ExploreDecadeDialRulerView` 的 `.task(id:)`，同步在 `tools/guards/check_explore.py` 与 `ExplorePresentationTests.swift` 锁死全部契约
> - Seen 1×（2026-11-27）

> **循环滚轮胶囊（`WheelCapsulePicker`）在 2 项列表下必须保持左右双侧循环回绕与滑切方向解歧；纵向 `ScrollView` 内超宽自定义刻度尺须承载于 `Color.clear.frame(maxWidth: .infinity)` 的 `.overlay(alignment: .topLeading)` 上并左顶格对齐；制作公司标志须经去白边裁切承托于纯白底板并持久化人物图缓存（缺图回退中性图片图标而非两字母截断色块）；探索页模块仅在已确认空结果（`.ready([])`）时隐藏，冷缓存 `.failed` 必须保留排位并渲染内联重试，且单模块内联重试必须按 `type + shelfId` 独立追踪生命周期而严禁覆盖整页 `pageRound`。** 对 `items.count == 2` 特判掏空左侧槽位会在年代/区间等双排序搜索页（`[排名, 收藏]`）出现左侧断层空白，且半周期平局若不继承拖拽方向会反向回弹；把 `8 × 92pt = 736pt` 的刻度尺 `HStack` 直接放进 `ZStack` 会把外层纵向 `ScrollView` 的 `VStack` 撑宽至 `736pt` 裁掉屏幕两侧，而居中起算又会让首格 `20s` 左侧留出半屏空白；动画/游戏公司标志并无随包本地文件而由 Bangumi `personId` 动态拉取，不做白边裁切与白底承托或未写 SQLite 缓存、拿两字母前缀色块兜底会破坏标志质感；把 `.failed` 在 `shouldShowShelf` 中判为隐藏会在上游服务异常时让无本地缓存的十余个已启用模块集体消失；而在 `retryShelf` / `retryTrending` 中改写整页 `activeFetchRound` 会作废仍在途加载的无关模块与其他并行内联重试，使冷缓存模块永久卡在骨架态。
> - 出事：实测年代搜索页顶栏双项滚轮左侧断层无法循环，探索页「按年代浏览」左侧留出半屏空白（初修放进 `ZStack` 又被 `RenderPreview` 捕获撑宽父级 `VStack` 裁切两侧），「按动画公司浏览」在服务端故障期回退生硬两字母截断色块且人物图未落 SQLite，整理态已启用的 16 个模块在浏览态因冷缓存 `.failed` 被静默隐藏仅剩少量已缓存模块；#32 Codex 审查指出 `ExploreViewModel.retryShelf` / `retryTrending` 覆写整页 `activeFetchRound` 会作废其他在途模块与并行重试
> - 修好：移除 `WheelCapsulePicker` 对 `count == 2` 的左侧槽位特判并补齐 `preferredDirection` 滑切方向解歧；将 `ExploreDecadeDialRulerView` 改为首格与 `16pt` 左缘对齐（`decadeRulerTrackOffset` + `Color.clear` 弹性宿主 `.overlay(alignment: .topLeading)` + 标题栏右侧年代入口）；移植安卓 `LogoTrim` 为 `ExploreLogoTrimmer` + 纯白底板 `ExploreCompanyLogoPlateView`（中性图片占位）并为 `MonoRepository.getPersonImage` 补齐 SQLite `search_meta` 持久化；令 `ExplorePresentation.shouldShowShelf(.failed)` 返回 `true` 并在作品模块与年代刻度尺渲染单行 `ExploreInlineShelfFailureView` 就地重试，抽出 `ExploreFetchLifetimeTracker` + `shelfRetryTasks` 独立隔离整页轮次与并行单模块重试（含令牌守卫清理），同步写入 `tools/guards/` 静态门禁与先红后绿回归单测
> - Seen 1×（2026-11-27）

> **横向切换焦点条目的轮播舞台（探索页影院头图 `ExploreCinemaHeroView`、3D 封面流 `ExploreCoverFlowShelfView` 与物理卡堆 `ExploreDeckShelfView`）其字幕区各子行（眉标、压平单行标题、元信息行、分页指示点）必须以恒定参考字形标尺（`Ag国` + 对应语义字体 `.overlay`）预留行高且不得硬设最大高度钳制，严禁用裸 `if !metaParts.isEmpty` 条件移除子行。** 在 `.bottom` 对齐的头图容器或纵向流式列表内，条件移除 `MetaText` 会让字幕块在缺省年份/集数时瞬时塌缩约 `17–26pt` 拖着海报上下跳动；而若对 `@ScaledMetric` 行高加固定 `min(..., 32)` 上限钳制，又会在 `AX1–AX5` 无障碍大字号下被继续放大的 `.title2` / `.footnote` 文本撑出槽位造成纵向裁切或重叠。
> - 出事：实测探索页顶部「近期热门」左右滑切时，无年份/话数的长名新番（`metaParts` 为空）相比带 `2026 11 话` 的条目发生明显上下漂移，连带清查出 `ExploreCoverFlowShelfView` 与 `ExploreDeckShelfView` 存在同类隐患；#33 Codex 审查指出初修对字幕槽位加 `min(..., 32)` 高度上限会在无障碍大字号下裁切/重叠文本
> - 修好：在 `ChogumiUI/ExplorePresentation.swift` 新增 `ExplorePresentation.singleLineTitle`、`ExploreHeroCaptionView` 与 `ExploreCoverFlowCaptionView`（采用恒定参考字形标尺度量并在 `ExploreScreen` 随字号同步扩展头图舞台高度，兼顾同字号跨条目逐像素等高与 `AX1–AX5` 自然生长），统一接入头图、封面流与卡堆，补齐 `tools/guards/check_explore.py` 门禁与覆盖常规及 `accessibility4` 字号的 `ImageRenderer` 像素等高回归单测
> - Seen 1×（2026-11-27）

> **多目标回复草稿切换必须经 `ReaderDraftPersistenceGate` 门控落盘并串行隔离写盘与读盘任务，按需全量拉页重试必须先显式调用 `Pager.loadMore()` 清除上一页错误再恢复循环，同一页面的全量加载与局部评论刷新必须共享单一 `commentsLoadGeneration` 世代守卫，目录详情刷新后须用 `reconciledCategory` 收口已删空的当前分类，且所有带异步保存的半屏表单都须绑定打开世代并启用 `.interactiveDismissDisabled(...)`。** 在前一个楼层草稿尚未异步恢复完成前快速切换目标，若直接把切换期空白占位写回原键会经 `DraftRepository` 删除磁盘上已有草稿，而把旧目标写盘放进可被下次切换取消的读盘任务或提交子楼层后不重置守卫也会丢失旧草稿或覆盖主回复草稿；`Pager` 翻页失败后保留 `loadMoreError != nil`，重试入口若只重入 `while loadMoreError == nil` 循环会立即空转退出；全量拉取与发帖后局部评论刷新若不共享评论世代号，较晚返回的全量请求会用旧评论列表覆盖刚发出的新回复；双分类目录删空当前分类后若分类栏收起却未把 `selectedCategory` 切回剩余非空分类，页面会陷入无法切换的空列表；仅禁用取消按钮而不阻止下滑关闭或校验表单世代，慢网重开表单后会被早先保存回调误关并丢弃未保存编辑。
> - 出事：#34 两轮审查依次指出 `EpisodeDiscussionModel` / `TopicViewModel` / `BlogViewModel` / `IndexViewModel` 快速切回复目标时会用空白占位删除未恢复草稿、`IndexViewModel.retryLoadAllEntries` 因 `loadMoreError != nil` 未实际重试、`BlogViewModel.loadAll` 与 `refreshCommentsOnly` 缺共享世代守卫，以及 `IndexViewModel` 删空当前分类后未自动回切、`IndexEditorSheet`（及同类保存弹窗）慢网重开会被旧保存回调误关；#41 审查在 `TimelineViewModel` 再次指出同类三项问题：`loadMoreActive()` 扫描循环首轮在 `loadMoreError != nil` 时直接返回导致「继续加载」重试失效、提交楼层定向回复后未重置 `replyDraftGate` 并恢复主回复草稿（关闭面板会空覆盖删除 `timelineId:0`）、慢网提交回复完成时未校验 `detailSessionGeneration` 导致覆盖新开动态详情且未对详情弹窗加 `.interactiveDismissDisabled`
> - 修好：#34 在 `ChogumiUI/ReaderPresentation.swift` 抽出 `ReaderDraftPersistenceGate` 与 `IndexDetailsPresentation.reconciledCategory`，四处评论模型接入落盘门控与独立串行 `draftPersistTask`；`IndexViewModel` 引入 `scheduleLoadAllEntries(retryFailedPage: true)`、在 `refreshAll` / `refreshDetailsPreservingCollect` 自动收口空分类并重拉条目、为编辑/评语/链接弹窗补齐世代隔离与 `.interactiveDismissDisabled(...)`（连带收口 `TopicViewModel.editPostGeneration` 与 `TopicEditPostSheet`）；`BlogViewModel` 共享 `commentsLoadGeneration`；#41 在 `TimelineScanBudget` 抽出 `shouldInvokeLoadMore(hasNextOffset:hasLoadMoreError:retryFailedPage:)` 允许显式重试穿透、在 `TimelineViewModel` 补齐 `detailSessionGeneration` / `statusComposerGeneration`（连带收口 `GroupViewModel.composerGeneration`）、提交定向回复后重置 `replyDraftGate` 并串行恢复主草稿、在 `TimelineDetailSheetView` 加 `.interactiveDismissDisabled(model.detailReplyComposer.isSending)`，同步写入 `tools/guards/check_community_suite.py` 与回归单测
> - Seen 1×（2026-11-28，#34、#41）

> **所有挂载于 `NavigationStack` 内的根滚动视图（`ScrollView` 与 `List`）必须显式声明 `.scrollEdgeEffectStyle(.soft, for: .top)`，自定义顶栏居中标题与跳转胶囊文字统一采用 `ChogumiTypography.navigationTitle`，且阅读页正文字号归位 `⋯` 菜单、关联条目采用无框细发丝社论行、单集讨论一律推入独立二级页。** iOS 26 滚动顶边默认走 `.automatic`，当顶栏存在裸文字标题或较多操作控件时会自动切回带平直切边线的 `.hard` 硬边磨砂玻璃条而非渐进羽化出血；而在 `ToolbarItem(placement: .principal)` 临时套用 `badge` 小字阶（`12pt`）或给自带水平内边距的 `ChogumiCommentFloorDivider` 再次叠加外层水平内边距，都会造成顶栏文字偏小与细发丝线双倍缩进。
> - 出事：#34 合入后实测日志、话题、目录与单集讨论顶栏均出现硬边磨砂切线（漏写 `.scrollEdgeEffectStyle(.soft, for: .top)`），话题顶栏所属作品跳转文字使用 `badge` 过小，日志顶栏外置 `Aa` 挤宽右侧胶囊且正文上方关联作品采用白底小卡片显突兀，单集讨论仍以半屏抽屉弹出
> - 修好：为全量阅读页与作品详情二级纵深页补齐 `.scrollEdgeEffectStyle(.soft, for: .top)`；在 `ChogumiTypography` 新增 `navigationTitle` 唯一顶栏字阶常数并统一收口 `TopicScreen` / `IndexScreen` / `SubjectDetailScreen` / `MonoScreen`；日志页移除外置 `Aa`、将 `正文字号` 子菜单收进 `⋯` 并将关联作品改为上下细发丝分隔的无框社论行；作品详情与全量章节长按单集改为直推 `EpisodeDiscussionScreen` 并移除 `EpisodeDiscussionSheet`；同步在 `tools/guards/check_reader_suite.py` 与 `ReaderPresentationTests.swift` 锁死上述契约
> - 复发：Dollars 的主消息列表漏掉顶部软边，实机与模拟器均能看到标题下的横向切线。补齐与短信会话相同的 `.soft`，在消息门禁覆盖缺失、硬边和错误方向。
> - Seen 2×（2026-11-28，2026-12-22）

> **收藏五态状态机语义图标与色彩必须从具体展示组件（如 `ChogumiCoverCollectionOrb`）中解耦为独立共享原语（`ChogumiCollectionStatusSymbol` / `ChogumiCollectionStatusIcon`），供封面圆标、详情页底部拇指坞与收藏编辑弹窗状态选择器统一复用，严禁各组件硬编码单态 `"checkmark"` 或退回纯文字分段。** 把五态符号映射绑死在 `22pt` 海报圆标里会让后续业务控件各自硬编码固定勾号或省去图标，割裂用户对 `想看 / 在看 / 看过 / 搁置 / 抛弃` 五态状态机的跨页面视觉一致性；同时分段滑块使用 `.matchedGeometryEffect` 时必须对 `accessibilityReduceMotion` 显式分支以防缩时位移动画。
> - 出事：实测作品详情页底部收藏胶囊对所有已收藏状态（含「在看」）一律渲染绿色 `"checkmark"`，展开后的 `CollectionEditSheet` 顶部五态选择条仅有纯文字未展示对应状态机图标
> - 修好：新增独立解耦文件 `ChogumiUI/CollectionStatusIcon.swift`（`ChogumiCollectionStatusSymbol` + `ChogumiCollectionStatusIcon`），令 `ChogumiCoverCollectionOrb`、`SubjectThumbDockPresentation` / `SubjectBottomThumbDockView` 与 `CollectionEditSheet.collectionStateSection` 统一复用同一五态图标与语义色真源（含减弱动态下跳过 `.matchedGeometryEffect` 位移），并清查全部兄弟页面的五态引用；同步在 `tools/guards/check_shared_primitives.py`、`B32SubjectDetailPresentationTests` 与 `B33FoundationPrimitivesTests` 补齐门禁与回归单测
> - Seen 1×（2026-11-28）

> **套在纵向 `ScrollView(.vertical)` 内的横向多列容器（`ScrollView(.horizontal)`）必须对其自身声明 `.fixedSize(horizontal: false, vertical: true)` 且每张纵列卡片锁定显式高度（列内用 `VStack`、横向用 `HStack`），严禁仅给宽度或嵌套 `LazyVStack`；跨页复用的暗幕叠字海报卡与七日克制色谱须独立收口在 `ChogumiUI`（`ChogumiScrimPosterTile`、`ChogumiCalendarColors`）并统一通过 `ChogumiCoverScoreBadge.resolvedBadge` 门控评分；`ChogumiWheelPagerStage` 仅常驻当前与紧邻 `-1 / +1` 三槽，各槽独立纵向滚动位置必须提升至翻页容器与模式切换分支之外（共享 `ChogumiWheelPagerScrollStore` + `.chogumiWheelPagerScrollPosition`）并显式记录真实滚动偏移，严禁留在瞬态槽位 `@State` 内。** 嵌套在纵向 `ScrollView` 里的横向 `ScrollView` 会把视口高度当作有限纵高提案下传：`LazyVStack` 会在底端直接裁断长列，而普通 `VStack` 内仅设宽度的 `.aspectRatio(.fit)` 海报会被压缩成极小条状；只有显式锁定卡片宽高并对横向 `ScrollView` 施加 `.fixedSize(horizontal: false, vertical: true)` 才能同时获得完整纵向滚动与零变形多列横滑。此外，将 `@State private var scrollPosition = ScrollPosition(edge: .top)` 放在 `ChogumiWheelPagerStage` 子槽内，一旦跨过两页（离开 `-1 / 0 / +1` 滑窗）或切换展示模式（如每日放送切七日多列表），槽位销毁重挂即回顶，且裸 `ScrollPosition(edge: .top)` 在用户滚动后不会写入 `y` 偏移，必须配合离屏卸载前固化已记录的 `scrolledY` 偏移才能真正恢复。
> - 出事：每日放送初版照搬安卓单列时刻轴；重做 v2 后经 `RenderPreview` 实测发现七日多列表纵列在 `LazyVStack` 下底端被裁断、改普通 `VStack` 未锁高时周四 9 张海报被压扁成细条，且单排「我在追」迷你卡因 `"看过 9/24"` 前缀在 `208pt` 宽下截断成 `"看过..."`；#37 Codex 审查指出 `CalendarDayPagerSlotView` 将 `scrollPosition` 置于瞬态翻页槽内，跨多日切换或切七日多列表再返回后会重置回顶部（连带清查出 `ProgressScreen` 与 `SearchGlobalResultsStageView` 存在同类问题）
> - 修好：解耦抽出 `ChogumiScrimPosterTile`、`ChogumiCalendarColors` 与 `ChogumiWheelPagerScrollStore` / `.chogumiWheelPagerScrollPosition` 并统一接入每日放送、进度页与全站搜索三处翻页舞台（含世代令牌防快速切页竞态与下拉回弹/顶缘归一化）；七日多列表改 `HStack` + `VStack` + 显式 `frame(width:height:)` + `.fixedSize(horizontal: false, vertical: true)` 经 `RenderPreview` 复验满屏饱满零裁切，新增 `CalendarPresentation.compactFollowingProgressText` 剥离冗余动词前缀消除截断，并在 `tools/guards/check_shared_primitives.py`、`check_progress_and_search.py` 与 `B32CalendarPresentationTests` 补齐 S7 门禁与单测
> - Seen 1×（2026-11-28）

> **多槽并行挂载的 `ScrollView`（如 `ChogumiWheelPagerStage` 的 `-1 / 0 / +1` 三槽）严禁将 `.scrollPosition(...)` 绑定到同一个 `@Observable` 对象上的字典下标（`$bindableStore[positionFor: item]`）；每槽必须独持本地 `@State private var scrollPosition: ScrollPosition`（由父级 `@ObservationIgnored` 偏移表初始化），显式回顶/复位只能通过单向代数信号（`resetAllGeneration` / `scrollToTopRequest`）下发。** 当两个及以上已挂载的 `ScrollView` 通过 `@Bindable` 字典下标共享同一个 `@Observable` 属性 `positions: [Item: ScrollPosition]` 时，`resetAll()` 触发的 `ScrollToScrollStateRequest.update()` 在一个槽位回写 `positions[item]` 会立即触发 `ObservationRegistrar.willSet(\.positions)` 并失效全部兄弟槽位的 `body`，导致重新构造下标键路径 `Binding` / `LocationBox` 并再次派发 `ScrollToScrollStateRequest`，在单次 `UpdateGroup.dispatchActions()` 内形成主线程 100% CPU 无限死循环，整机完全卡死且 RunLoop 永不返回。
> - 出事：#37 合入后在 `iPhone 18 Pro Max` 模拟器「进度」页切换作品类型菜单（「音乐」）触发 `scrollResetEpoch` -> `scrollStore.resetAll()`，进程（PID `84937`）主线程在 `ScrollToScrollStateRequest.update()` ↔ `ChogumiWheelPagerScrollStore.positions.modify` ↔ `ObservationCenter.invalidate` ↔ `ScrollActionDispatcher.updateValue()` 之间 98.6% CPU 死循环卡死
> - 修好：重构 `ChogumiWheelPagerScrollStore` 移除 `@Observable positions` 字典与下标绑定，全部 `savedOffsetsY` / 槽位世代令牌保持 `@ObservationIgnored`，每槽 `ChogumiWheelPagerScrollModifier` 独持本地 `@State private var scrollPosition` 由 `store.initialScrollPosition(for:)` 初化，仅以单向 `resetAllGeneration` / `scrollToTopRequest` 驱动回顶；同步在 `tools/guards/check_shared_primitives.py` 禁止在 `WheelPagerStage.swift` 引入 `.scrollPosition($bindable` / `subscript(positionFor:` 并在 `B32CalendarPresentationTests` 增加 `withObservationTracking` 零失效回归单测
> - Seen 1×（2026-11-28）

> **三槽循环翻页舞台（`ChogumiWheelPagerStage`）必须将「每槽静态拓扑排位（`slotBaseOffsetX = slotIndex * pageWidth`）」与「整条三槽刚性轨道位移（`trackOffsetX = dragOffsetX`）」物理拆离——前者必须收进无动画作用域 `.transaction { $0.animation = nil; $0.disablesAnimations = true } body: { $0.offset(x:) }` 并为单槽施加水平边界裁切，后者仅挂于外层 `ZStack`；同时外围切换控件（`CalendarDayStripView`、`WheelCapsulePicker`）只能驱动自身指示条/滚筒动画，严禁将外部选定回调（`onSelectWeekday` / `selection = next`）包进 `withAnimation(...)` 向外泄漏事务动画。** 把 `dragOffsetX + CGFloat(slot.slotIndex) * pageWidth` 混进单个槽位 `.offset(x:)` 时，一旦任意上游在 `withAnimation` 内跨两步切页（如每日放送由周日 `7` 点选周五 `5`，原 `-1` 槽周六 `6` 重排为 `+1` 槽）或在 2/3 项循环滚轮上点按切页（如搜索 3 项排序第 3 项从 `-1` 跳至 `+1`），保留在 `ForEach(..., id: \.item)` 内的离屏槽会沿 `ChogumiMotion.indicator` / `wheelSlide` 曲线从 `-W` 直线飞越视口中央至 `+W`，透过透明滚动层与底缘缝隙造成异日海报从当前页面背后与底部滑出穿帮。
> - 出事：#37 合入后实测每日放送页在周日点选顶部七日条「五 27」时，由于 `CalendarDayStripView` 将 `onSelectWeekday` 包在 `withAnimation(ChogumiMotion.indicator)` 内且 `ChogumiWheelPagerStage` 未隔离槽位静态排位偏移，星期六（24 部）从 `-W` 穿越屏幕中央飞向 `+W`，海报从星期五（14 部）缝隙与底部滑出；连带清查出 `WheelCapsulePicker.step(by:)` 在 2/3 项搜索排序滚轮上亦存在同类动画泄漏
> - 修好：在 `ChogumiWheelSwipeMath` 拆出 `slotBaseOffsetX` 与 `trackOffsetX`，令 `ChogumiWheelPagerStage` 每槽先经 `ChogumiHorizontalBoundsClipShape()` 水平裁切再通过作用域 `.transaction(_:body:)` 永久禁止 `slotBaseOffsetX` 参与任何动画（保留槽内子视图全部动效），将刚性 `trackOffsetX` 提升至外层 `ZStack` 并对 `handlePageWidthChanged` 禁用动画；令 `CalendarDayStripView` 改为本地 `.animation(..., value: selectedWeekday)`、`WheelCapsulePicker.step(by:)` 将 `selection = next` 移出 `withAnimation`，同步在 `tools/guards/check_shared_primitives.py` 与 `B31SharedPrimitivesTests` 补齐静态门禁与跨两步重排单测
> - Seen 1×（2026-11-28）

> **跨 `UIHostingController` 嵌套原生 `UITabBarController` 时，严禁在 `updateUIViewController` 同一渲染周期内同步调用 `controller.setTabBarHidden(_:animated: true)`，也严禁在每次父视图重绘无条件覆写各标签 `host.rootView`；同时纵向骨架页内的定宽横向占位排必须包进 `.scrollDisabled(true)` 的 `ScrollView(.horizontal)`，且带顶条且内部切换滚动容器的页面（如 `CalendarScreen`）须以稳定外层 `VStack(spacing: 0)` 托管顶条而非 `.safeAreaBar(edge: .top)`。** 压入一级子页同时翻转 `router.hasPushedSubpage` 时，父级 `NativeTabBarControllerRepresentable.updateUIViewController` 早于子级 `NavigationStack` 刷新；若当帧同步触发 `setTabBarHidden(true, animated: true)`，iOS 26+ `UITabBarController` 会在内部 `UIView` 动画块中触发布局刷新，把同帧刚创建的二级页 `UIHostingController` 从初始 `.zero` 高度卷入动画，导致全应用所有一级压栈（每日放送、作品详情等）整页高度自上方跌落并令顶部组件划过灵动岛与标题栏；无条件覆写 `host.rootView` 会在转场中途重置导航栏造成顶栏空白玻璃胶囊闪烁；裸定宽 `HStack` 骨架（如 `CalendarSkeletonView` `3 × 150pt = 498pt`）会反向撑宽父 `VStack` 超出屏幕宽度，迫使 `CalendarDayStripView` 在加载态被拉宽裁切、数据到位后骤然回弹抽搐。
> - 出事：#39 合入后从「今日」右上角日历按钮（及内联「每日放送 ›」与作品卡片）推入二级页时，逐帧录屏证实一级压栈目标高度由 `0 -> 956pt` 跌落、`CalendarDayStripView` 穿越「每日放送」标题栏、顶栏闪现空白胶囊，且 `CalendarSkeletonView`（`498pt`）与兄弟骨架 `TodaySkeletonView`（`470pt`）、`SubjectDetailSkeletonView` 裸 `HStack` 溢出视口拉宽顶条
> - 修好：在 `NativeTabBarController` 中为 `host.rootView` 刷新引入 `RootDependencyKey`（搭配 `AppDestinationRegistry.customIdentity`），并将动画 `setTabBarHidden` 经带 `tabBarHiddenGeneration` 与 `isolated deinit` 取消守卫的 `pendingTabBarHiddenTask` 延后至下一 MainActor 轮次待 `NavigationStack` 初始布局提交后再执行；将 `CalendarScreen` 改为统一画布外层 `VStack(spacing: 0)` 稳定承载 `CalendarDayStripView`，并将 `CalendarSkeletonView`、`TodaySkeletonView`、`SubjectDetailSkeletonView` 的横向占位排统一收进 `ScrollView(.horizontal)` + `.scrollIndicators(.hidden)` + `.scrollDisabled(true)`，同步在 `tools/guards/check_shared_primitives.py` 与单元测试补齐门禁，并经 24fps 模拟器推入/返回逐帧实测零偏移、零闪烁通过
> - Seen 1×（2026-11-28）

> **紧贴导航栏下方的横向 `ScrollView(.horizontal)` 分类条（如 `ChogumiUnderlineTabStrip`）与顶置横滑轨必须显式声明 `.scrollEdgeEffectHidden(true, for: .all)`，且社区混排帖子行（`CommunityTopicRowView`）的左列配图须按「有发帖人取发帖人头像，无发帖人按 `topic.source` 取作品封面或角色/人物肖像」而非仅按列表分类 `kind` 分支。** 在 iOS 26 上，任何紧邻导航栏安全区顶缘的 `ScrollView` 都会默认向上扩展安全区并把自动滚动边缘效果注入 `UINavigationBar`；当该横向 `ScrollView` 与右侧尾随控件（如动态筛选 `Menu`）并排时，导航栏背后只会在横向 `ScrollView` 占据的宽度范围内绘出截断的半透明亮白矩形块（全宽分类条则在整条导航栏背后绘出硬边白块）。同时，超展开「全部」混排中单集与角色讨论没有 `author`，若只按列表 `kind == .posts` 分支取 `author?.avatarURL` 会把全部单集封面与角色肖像错落为纯文字圆徽。
> - 出事：B3.4 圈子套件首次上机实测 `iPhone 18 Pro Max` 模拟器时，「动态」顶栏左侧 `0..340pt` 与「超展开」「我的帖子」整条导航栏背后均出现突兀亮白模糊块；「超展开 / 全部」混排中 `ep.57` 单集讨论与角色讨论左列显示纯色首字圆徽而非作品封面与角色头像；`CircleViewModel.groupScope` 误标 `@ObservationIgnored` 导致首屏加载期间小节标题短暂闪显「全站小组新帖」
> - 修好：为 `ChogumiUnderlineTabStrip`（`#if os(iOS)`）与 `CircleScreen` 我加入的小组横轨补齐 `.scrollEdgeEffectHidden(true, for: .all)`；重写 `CommunityTopicRowView.leadingMedia` 与安卓对齐按 `topic.author` -> `topic.source` 解析左列配图；移除 `CircleViewModel.groupScope` 的 `@ObservationIgnored` 并完善首屏标题回退；同步写入 `tools/guards/check_community_suite.py` 门禁与单测并经真机模拟器明暗双色复验零白块
> - Seen 1×（2026-11-28）

> **个人主页与归档套件的数据映射、跨会话隔离与写入口门控必须四端闭环：`V0UserCollectionDTO.toDomain(subjectBo:)` 不得漏传条目摘要，本人全量生涯须以 `syncAllUserCollections` + `hasCompletedFullSync()` 门控并在同步期隔离局部重算，归档页与跨 `await` 资料/举报写操作须在账号切换时立即清空重建并校验 `expectedSession`，且服务端枚举与业务分类推导（如 `UserReportReason`、`CareerPersonaTrait` / `CareerPortrait`）必须收口在 `ChogumiModel`、全部社交写入口对游客保持可见并统一走 `LoginGate`。** 漏传 `subjectBo` 会令他人收藏与生涯背板封面拼图、题材偏好与评分差值全部静默落空；未确认全量同步就计算本地统计会把仅含 `.doing` 的片段当完整生涯，而在全量同步回调中响应 `observeLocalChanges()` 又会反向取消正在运行的同步任务；`AppRouter` 换号保留导航栈时，归档页不监听 `sessionState` / `userKey`（且 `.userArchives` 不绑定 `.id`）会让私有目录与旧 `@State` 模型泄漏到登出态或新账号；资料编辑未绑定 `expectedSession` 会在多步循环里把旧账号草稿写到新账号；以 `isAuthenticated` 隐藏他人主页好友/绝交/私信按钮违背 `LoginGate` 契约；把服务端枚举值或生涯称号分类阈值放进 `ChogumiUI` 会违反红线一并迫使仓储层退化为无校验 `Int`。
> - 出事：#44 实现与多轮 Codex 审查中依次暴露 `OtherUserCollectionsCache` / `CollectionStore.getUserCollectionsPage` 漏传 `subjectBo`、归档页自建翻页未走共享 `Pager`、空态与首载失败以固定顶距置于普通 `ScrollView` 而未接入 `PageStateScrollStage`、收藏网格刷新直接覆写 `Load` 丢失已加载内容与刷新后漏刷计数、本人主页磁贴计数写后未对账、本人全量生涯未门控 `hasCompletedFullSync()` 且 `applySnapshot` 反向打断同步、头像选图未用 `.task(id:)` 与加载未完即可保存、他人主页显式刷新未透传 `OtherUserCollectionsCache` `refresh: true`、换号未作废资料编辑草稿与未重置归档页状态、他人主页社交按钮未走 `LoginGate` 以及 `UserReportReason` / `CareerPersonaTrait` 误放 `ChogumiUI`
> - 修好：#44 提取 `V0SlimSubjectDTO.toSubjectBo()` 补齐所有公开收藏映射；为 `CollectionStore` 新增 `cachedUserCollections` / `syncAllUserCollections(force:)` / `hasCompletedFullSync()`，为 `OtherUserCollectionsCache` 透传 `refresh: Bool`，为 `TokenStore.authenticatedOutcome` 与 `UserRepository` 编辑/举报写操作加入 `expectedSession: AccountSession?`；全部归档页统一改用共享 `Pager` 与 `PageStateScrollStage` 并补齐 `handleSessionChange(userKey:)` 与 `.userArchives` `.id(...)` 身份重置；本人收藏页与主页接入 `observeLocalChanges()`、`observeCollectionChanges()`、`Load.advance(to:)` 与 `ProfileShortcutKind.resolvedCount` 对账；`UserProfileViewModel` 隔离 `careerRecomputeTask`、`editOpeningGeneration` / `editInitiatingSession`、全量社交动作经 `LoginGate` 门控并补齐 `UserProfileEditSheet` 选图加载门控；将 `UserReportReason` 与 `CareerPersonaTrait` / `TasteLean` / `CareerPortrait` 迁入 `ChogumiModel` 并强类型化 `UserModeration.report`，全部固化进 `tools/guards/check_profile_suite.py` 与单元测试
> - Seen 1×（2026-11-29）

> **整屏硬件背板布局（如个人主页）不得在捷径磁贴行与底部同心生涯背板之间额外叠放社交按钮行，也不得在头像环境光晕之上放置高饱和实底药丸主按钮；他人主页的高频社交操作须收口进右上角原生 iOS 26 液态玻璃双胶囊工具栏，未激活态统一跟随主墨色 `ChogumiColors.inkPrimary`。** 中段插入两枚大圆角药丸既在圆角矩形磁贴与同心生涯背板之间制造三种容器形态混战、又白白吃掉锁屏背板约 52pt 纵深，且高饱和蓝色实底按钮与导航栏默认蓝字 `ellipsis` 都会破坏头像环境光晕的沉浸感。
> - 出事：#44 合入后真机模拟器验收指出他人主页中段 `otherSocialActionsStrip`（实心蓝「加为好友」+ 玻璃「短消息」大胶囊）违和且挤占生涯背板；同步清查兄弟页面确认 `GroupDetailScreen` 成员按钮已在顶栏纯语义图标、`SubjectDetailScreen` / `MonoDetailScreen` 收藏操作位于右下角拇指坞，仅本人主页顶栏 `pencil` / `ellipsis` 仍继承默认强调蓝需一并收敛主墨色
> - 修好：#45 移除 `otherSocialActionsStrip`，改用 `ToolbarItemGroup(placement: .topBarTrailing)` + `ToolbarSpacer(.fixed, placement: .topBarTrailing)` 将 `[ 加好友 | 短消息 ]` 与 `( 更多 )` 分为原生双液态玻璃胶囊，未加好友/短消息/编辑/更多统一主墨色 `ChogumiColors.inkPrimary`、已是好友切实心语义勾标 `person.fill.checkmark` 配 `ChogumiColors.positive`，绝交态仅在 `@username ⓘ` 下方按需显示紧凑 `blockedStatusPill`；同步在 `tools/guards/check_profile_suite.py` 与 `docs/design/ios-ui-system.md` 锁死该契约并经模拟器深浅双色复验
> - Seen 1×（2026-11-29）

> **所有带异步草稿恢复与发送态的编辑器（如 `PmConversationViewModel`）必须同时锁住三道底线：① 发送中禁编辑与切目标，发送成功仅在草稿键与编辑世代未变时才清空并删草稿；② 异步 `loadPostDraft` 恢复须校验 `composerEditGeneration` 与 `hasUserEditedCurrentTarget`，且草稿暂存（`stageCurrentDraftIfPossible`）必须以 `hasUserEditedCurrentTarget` 门控，防止读盘未完成时离开或切线用空白覆盖已保存草稿；③ 在「新主题」模式下重选当前同一主题线时只能收起标题而不清空正文，而无论主动切换主题还是因删信/刷新导致当前主题线消失，都必须走同一套「先按原键保留旧线草稿，再清表切键并加载新线草稿」过渡，绝不把旧线编辑内容串写覆盖到新线草稿键；同时 `.principal` 原生分段器在右侧图标数随分页变化时必须核实最大宽度不触发导航栏左推偏移。** 慢发送期间若仍允许输入或切换主题、成功后却无条件清空当前草稿并调用 `discardPostDraft`，会把未发出的后续修改一并抹掉；进入对话或切换主题后异步 `loadPostDraft` 若缺少用户编辑世代守卫会覆盖刚输入的新字，而在读盘结束前就允许 `stageCurrentDraftIfPossible` 写盘又会在快退或快切时用空白清空磁盘草稿；同线重选若复用跨线分支清空正文且不重读同键草稿，会直接丢失正在编辑的正文；删信或刷新导致主题线切换若沿用旧 `hasUserEditedCurrentTarget` 直接重绑 `activeDraftKey`，会把旧线草稿覆盖写到新线草稿键下；导航栏右侧按钮从 1 枚切到 2 枚时，`184pt` 的居中分段器会被 UIKit 挤左 52pt 造成切页视觉跳动。
> - 出事：#46 初版 `InboxScreen`（`184pt` 分段器切至「短信」双按钮时左移 52pt）经模拟器实测发现；#46 三轮 Codex 审查依次指出 `PmConversationViewModel` 发送中未禁用编辑/切线且发送成功无条件清草稿、`hydrateDraftForActiveTarget` 异步回包可能覆写新输入、新主题模式重选当前线误清正文且不重读同键草稿、`loadPostDraft` 挂起期间离开或切线会经 `stageCurrentDraftIfPossible` 用空白覆盖磁盘草稿，以及当前主题线消失后 `reconcileSelectedThread` 保留旧线已编辑草稿并直接写覆盖新线草稿键
> - 修好：#46 将 `InboxLayoutMetrics.navSegmentedWidth` 收敛至 `152pt` 实测双分页居中坐标零偏移；在 `PmConversationViewModel` 引入 `composerEditGeneration` 与 `hasUserEditedCurrentTarget`，抽出统一 `transitionToSelectedThread(_:includeTitle:)` 供主动切线与 `reconcileSelectedThread` 删线/刷新重对账共用（仅用户编辑过的目标允许 `stageCurrentDraftIfPossible` 暂存与切线冲刷；同线重选仅退出新主题并清标题而保留正文；跨线切换与主题消失均按原键保存旧草稿再重置 `activeDraftKey` 并恢复目标线草稿；发送中在 `PmConversationScreen` 禁用输入与切线控件，发送成功仅在草稿键、编辑世代与内容快照一致时才清空与删草稿），并同步锁定进 `tools/guards/check_messages_and_sidebar_suite.py`
> - Seen 1×（2026-11-29）

> **订阅 `TokenStore.sessions()` 的状态机在存储读取失败后绝不能留下不可恢复的 `hasStarted = true` 死锁，且执行服务端列表移出写操作（如取消绝交）成功后必须立即递增世代并取消在途列表刷新；同时 SwiftUI `List` 行尾胶囊按钮不得嵌套 `SwiftUI.Label` 以免劫持 `.listRowSeparatorLeading` 分隔线对齐与撑宽内部间距。** 当 `tokenStore.sessions()` 首次因存储故障抛出异常并提前退出任务时，若只依赖 `hasStarted` 门控且重试方法在会话为 `nil` 时直接返回，用户点重试或后续恢复会话都无法重新挂接观察流；若取消绝交在一次下拉刷新已拉取旧名单、尚未解析完资料期间成功返回，旧刷新回包会按未变的 `loadGeneration` 把已移出用户重新覆写回列表；而在 `List` 行右侧放 `SwiftUI.Label` 会让系统把整行分隔线起点对齐到行尾按钮文字处，造成左侧悬空断线。
> - 出事：#47 模拟器深浅色实测发现 `BlockedUsersSettingsView` 列表分隔线仅缩在行尾「取消绝交」胶囊下方且图标文字间距被撑宽；Codex 审查指出 `BlockedUsersViewModel.unblock` 成功未作废在途 `loadTask`，且 `ContentSettingsViewModel`、`BlockedUsersViewModel`、`MutedGroupsViewModel` 在 `tokenStore.sessions()` 初始化失败后无法通过重试或后续会话恢复重启观察
> - 修好：#47 将 `BlockedUsersSettingsView` 与 `MutedGroupsSettingsView` 行尾胶囊改为紧凑 `HStack` 并在标题列声明 `.alignmentGuide(.listRowSeparatorLeading)`；在 `BlockedUsersViewModel` 取消绝交成功后调用 `invalidateInFlightLoad()` 递增 `loadGeneration` 并取消 `loadTask`；三个设置状态机均拆出带 `observerGeneration` 的 `startSessionObserver()` 与 `ensureSessionObserver()`，在重试与 `container.sessionState` 变化时均可自动重连会话流，并全部写入 `tools/guards/check_settings_suite.py` 与单元测试
> - Seen 1×（2026-11-29）

> **App 壳层中新增的状态迁移与导航契约严禁只靠静态门禁匹配局部变量名过关，必须把纯状态转换抽入 `ChogumiKit` 并在同一 PR 内补齐 Swift 行为回归单测（由静态门禁锁定 App 壳层实际调用该共享策略）。** 仅在 Python 守卫里检查某个局部变量名存在无法验证路由栈去重、已有回退栈拼接或旧链截断等真实行为，一旦逻辑写错或后续改坏，静态守卫仍会全绿放行。
> - 出事：#48 初版将设置改为独立全屏路由时，在 `AppRouter` 内联实现了防重复压栈与专注模式设置子栈迁移，仅用 `check_settings_suite.py` 检查变量名 `preservedSettingsTail` 而漏写 Swift 行为单测，被 Codex 审查拦下（P1）
> - 修好：#48 抽出纯泛型策略 `SettingsNavigationStackPolicy`（`pushingSettingsRoot` / `migratingSettingsSubstackOnCommunityDisabled`）至 `ChogumiUI/SettingsPresentation.swift`，令 `AppRouter.openSettings()` 与 `AppRouter.applyFeatures(_:)` 直接调用并在 `SettingsPresentationTests.swift` 补齐 3 条行为回归单测覆盖防重复入栈、空栈/已有非社区栈/含旧设置链回退栈迁移及设置后社区路由剔除，同时把静态守卫升级为校验对共享策略函数的实际调用
> - Seen 1×（2026-11-29）

> **将原本行内展开的输入区升级为模态编辑器 `.sheet`（如 `ChogumiReplyThumbDock`）时，凡提交阶段触发的二次弹窗（如 `TurnstileChallengeSheet`）必须挂在编辑器 `.sheet` 内部而非留在底下的父视图上；同时编辑态拆分可交互 BBCode 块（`BBCodeParser.interactiveLists`）必须严格要求处于纯顶层（`open.isEmpty`），绝不能只排除 `quote` 与 `list`。** 在 SwiftUI / UIKit 下，父视图已有打开的模态编辑器 sheet 时再往父视图本身置位第二个 `.sheet` 会被系统静默丢弃，导致动态回复的人机验证永不弹出、发送流永久挂起；而只排除 `quote` / `list` 会把包在 `[mask]`、`[center]`、`[b]` 等容器里的投票块硬扯出来追加到正文末尾，导致打开旧贴编辑时静默剥离剧透遮罩或容器标签。
> - 出事：#49 初版将 `ChogumiReplyThumbDock` 改为弹出 `ChogumiComposerSheet` 时，`TimelineDetailSheetView` 的 `.sheet(isPresented: $model.isDetailReplyTurnstilePresented)` 仍留在父 `NavigationStack` 上（P1）；`BBCodeParser.interactiveLists` 仅排除 `quote` / `list` 而未校验 `open.isEmpty`，导致 `[mask][list]...[/list][/mask]` 被 `ReactionPollDraft.split` 拆出（P2），两项均被 Codex 审查拦下
> - 修好：#49 为 `ChogumiReplyThumbDock` 增加内置 `ReplyDockTurnstileModifier` 将 `TurnstileChallengeSheet` 直接挂在 `ChogumiComposerSheet` 内部（并在编辑器收起时自动取消挂起验证），同时清查确认全部兄弟调用方无同类嵌套弹窗；将 `BBCodeParser.interactiveLists` 收紧为 `childResult.closed && open.isEmpty`，补齐 `[mask]` / `[center]` / `[b]` 回归单测与 `check_composer_and_typography.py` 静态门禁
> - Done right：`GroupTopicComposerSheet` 与 `TimelineStatusComposerSheet` 均直接将 `TurnstileChallengeSheet` 挂在 `ChogumiComposerSheet` 上
> - Seen 1×（2026-11-29）

> **媒体库式多海报卡片（如探索页 7 + 5 模板）必须坚持四项约束：① 以 3:4 竖版封面为构图基元而非套用横版剧照比例，单卡/双卡叠层按实有张数动态居中；② 所有盖在封面上的评分徽章与行内排名须与 `ChogumiCoverScoreBadge` 保持一致（封面徽章同时受 `publicRatings && coverScores` 门控，独立排名列受 `publicRatings` 门控）；③ 含错位溢出裁切的海报拼贴必须在内部铺满舞台声明 `.allowsHitTesting(false)` 并由外层单按钮搭配 `.contentShape(cardShape)` 收口命中区，禁止让被 `clipShape` 裁掉的越界子按钮偷吃边距外点击；④ 少样本循环错行排布（如 `collageRows`）必须追踪已用行首与前一行首，不能只靠简单取模偏移（4 项下 `(6 + 2) % 4 == 0` 会与首行撞图）。**
> - 出事：#50 首版原型仍偏横版与传统模块风格被负责人否决；自审与 `RenderPreview` 逐模板核验中依次发现 `ExploreFeaturePosterShelfView` 封面评分未校验 `coverScores`、`ExploreLaureateCardShelfView` 行内排名未门控 `publicRatings` 且缺长按收藏菜单、`ExplorePosterCollageShelfView` 溢出舞台存在裁剪外命中隐患、`ExploreStackedTilesRow` 单卡偏移未视觉居中、以及 `collageRows` 在 4 项输入时第 3 行首图与第 1 行撞车
> - 修好：#50 全面重制为 3:4 竖版媒体库 7 + 5 模板与方案 A 影院浮雕轮播；在 `ExploreWorksShelfViews` 统一补齐 `showCoverScores` / `showPublicRatings` 门控、长按收藏菜单与单按钮 `.allowsHitTesting(false)` + `.contentShape(cardShape)` 命中隔离；在 `ExploreTilesShelfViews` 增加 `stackedLayerOffsetX(depth:count:)` 视觉居中与弹性最小高度；在 `ExplorePresentation.collageRows` 改用 `usedStarts` 与 `previousStart` 错行去重并在 `ExplorePresentationTests` 补齐 2/4/6/20 项先红后绿回归测试
> - Seen 1×（2026-11-30）

> **评分透视等数据可视化页面必须守住五条工程底线：① 首屏宏大评分数字与右侧排名人数/个人差值须经 `HStack(alignment: .lastTextBaseline)` 锁死同一底基线，且偏好 `container.features` 未落定时须保持加载态绝不误闪隐藏态；② 全部图表内联几何度量（徽标宽高、表盘半径与线宽、标尺点径与胶囊、生命线区段比例、折线与散点半径、横条/热格/色带/环形参数）须统一收口至页面级 `*Metrics` 常量，深色模式下高亮色块上的文字一律使用 `ChogumiColors.onAccent` 严禁硬编码 `.white`；③ 所有可交互统计图（柱图、横条、百点矩阵、光谱、阵营比例条、山脊、表盘、标尺、差值横条、桑基流向、收藏分段条、环形占比、生命线、分集热格、分集柱图、面积折线、三段分布与阅片色带）须无一例外经唯一 `TapChartView` 绘制与命中（多点或宽弧同组用 `ChartMark.groupKey` 共享选中与按组合并无障碍节点，外部图例联动经 `selection: Binding<ID?>` 单源同步），严禁在图表内另建独立 `Button` 列表或裸 `Canvas` 旁路横滑擦选；分段比例条与密集 X 轴刻度复用 `ProportionalStripLayout` 与 `CountBarLayout.axisLabelIndices`，双行标尺标签采用双向居中回退排布防止靠右聚簇丢字，零分条目对照回退计数均分避免 `mean - 0` 虚高差值；④ 持久化布局编辑（拖拽重排、隐藏、撤销、改名、防重添加）须经 FIFO 串行编辑队列执行，`StatsModuleEditorSheet` 在持久化成功前锁定手势关闭且仅成功后收起；⑤ `NumberFormatter` 使用 `en_US_POSIX` 格式化千分位整数时必须显式打开 `usesGroupingSeparator = true` 并指定 `groupingSeparator = ","`。**
> - 出事：#51 初版原型被负责人指出首屏大字评分下缘高于右列评分人数与个人差值；`RenderPreview` 实测冷启动 `container.features == nil` 时误闪「评分透视已隐藏」；单测捕出 `en_US_POSIX` 默认关闭分组分隔符导致 `28410` 缺逗号；冷眼自审发现布局写入并发无序、编辑器未等写成功即收起、深色热度格硬编码 `.white` 在高对比主题下几乎不可见、比例条最小宽溢出与 `StatsLineChartView` 刻度撞车；Codex 四轮审查依次指出内联几何字面量未集中收口至 `SubjectStatsMetrics`、`StatsRatingDotsView` 旁路 `TapChartView` 丢失横滑擦选、`SubjectStatsScoreRulerLayout.placeBelowLabels` 右缘聚簇静默丢标签、`StatsControversyCampsView` / `StatsCollectionBarView` 分段条仍用独立 `Button` 旁路 `TapChartView`（同步清查出 `StatsCollectionRingView`、`StatsRatingRowsView`、`StatsDivergingRowsView`、`StatsEpisodeGridView`、`StatsCollectStripView` 同类旁路），以及 `StatsStatusRulerView` 同均值重叠分组仅注册同位圆点导致前序分组不可被单独点选
> - 修好：#51 锁死 `HStack(alignment: .lastTextBaseline)` 与 `resolvedEffectiveFeatures` 加载门控，显式配置千分位格式并补齐 `SubjectStatsPresentation.referenceScore` 与 `-0.00` 归一；在 `SubjectStatsViewModel` 引入 `enqueueLayoutEdit` FIFO 串行队列、会话世代与弱引用跨 `await`，升级 `StatsModuleEditorSheet` 为异步提交防误关；为 `TapChart` 新增 `ChartMark.groupKey` 与可选 `selection: Binding<ID?>` 外部单源绑定，新增 `SubjectStatsRingLayout` 弧段采样与 `SubjectStatsScoreRulerLayout.PlacedLabel.drawnRect` 将标尺下方分置标签纳入共享 `ChartMark`（同组圆点与标签共享 `groupKey` 且选中点前置重绘，确保同均值重叠组均可单独点选），将全 18 个交互式统计图结构体（覆盖全部 22 种统计画法）100% 收口至共享 `TapChartView`，将标尺双行避让升级为双向居中回退排布，全部图表改用 `ChogumiColors.onAccent`、`ProportionalStripLayout`、`CountBarLayout.axisLabelIndices` 与集中化 `SubjectStatsMetrics`，同步固化进 `tools/guards/check_subject_stats.py`、`TapChartTests` 与 `SubjectStatsPresentationTests`
> - Seen 1×（2026-11-30）

> **全屏故事式交互页面（如「我的生涯」16 章播放器）必须守住五条工程底线：① 首屏核心封面预热必须先于 `statsLoad = .ready` 切入并原子启动播放，且预算倒计时必须以独立超时任务竞速全部在途请求（绝不能在 `withTaskGroup` 循环里等到 `group.next()` 返回才检查 `Date() >= deadline`，否则慢请求会把开屏或分享卡导出死锁在加载态）；② 长按暂停与横滑/下滑手势的瞬态活跃标志必须交由 `@GestureState` 托管，常驻循环位姿计算必须把「时钟是否推进」与「冻结态是否保留当前位姿」拆开（`.paused` 期间保持渲染冻结的 `elapsed` 绝不归零回弹），跟手 3D 立方体松手须按 `startProgress` + `animElapsed` + `easeOutSmooth` 连续收尾避免角度跳变与速度二次缩放，且弹出系统分享面板期间与静止章节 5 秒后必须暂停时钟防止空转或背后偷翻页；③ 内部交互控件（如片头 6 域玻璃切换条、年轮切年按钮）禁用态或满宽热区须由自身吞掉点击而非 `.disabled` 透传给父层 `SpatialTapGesture` 误翻页；④ 多域聚合（`OtherUserCollectionsCache.careerStatistics`）与用户解析（`getUser`）遇局部失败必须快速向上传播并保留本人数字 ID/别名重定向，全路径统一使用 `.coverURL` 而非 `.imageLarge`，且任何文案结论只能陈述实测统计量（不得拿固定阈值推导未测量的全站用户分位）；⑤ 独立视觉画板配色与专属字体若获负责人批准走单文件白名单（`CareerStoryTheme.swift`），必须在同一 PR 补齐专项静态门禁（`tools/guards/check_career_story.py`）锁死全部业务章节文件禁止散落硬编码色值、字阶、`.rounded`、`.repeatForever` 与「TA」代词。**
> - 出事：#52 初版模拟器实测在点开「我的生涯」后出现约 1.4 秒开屏黑停；独立代码评审检出手动 `@State` 手势标志被系统中断后无法复位、交互立方体松手以 `cubeTurn` 直接乘进度造成跳角与双倍速度、分享面板弹出后仍在背后自动翻页、静止章节无自动翻页时 `TimelineView` 永不落定、`OpeningChapter` 禁用域按钮透传点击给外层翻页、`OtherUserCollectionsCache.careerStatistics` 吞掉局部域失败、`CareerStoryViewModel` 吞掉 `getUser` 失败且多处误用 `.imageLarge`，以及部分章节内联 `Color.black` / `Color.white` 旁路 `CareerStoryTheme`；Codex 四轮审查进一步指出六项 P2：`preloadCovers` 仅在 `group.next()` 返回后才检查超时预算、`shouldAnimateLoops` 在 `.paused` 返回 `false` 导致长按暂停与 3D 立方体离场页循环元素跳回起点、`NicheChapter` 以固定 10,000 阈值宣称「比全站一半的人更大众/偏门」、`timeMachineLeadText` 将 `averageLag == nil` 合并入 `< 1.0` 误判为「当季就看」、`loadOtherStatistics` 在 `getUser` 过期缓存首拍上提前 `break` 导致错过资料刷新并漏抓新增内容域，以及 `CareerStoryScreen` 关闭时未在 `.onDisappear` 显式取消模型内非结构化 `loadTask` 导致后台继续分页拉取
> - 修好：#52 在 `CareerStoryViewModel` 切入 `.ready` 前以 `CareerStoryBoundedPreloader.run`（独立超时任务竞速 + 到点 `group.cancelAll()`）预热首屏 8 张封面并原子转入 `.entering`、完整消费 `getUser` 流并经 `CareerStoryPlanner.domainsToFetch` 仅在资料未降级失败时裁剪空域、补齐 `getUser` 失败传播与本人 ID 重定向、新增 `cancelActiveTasks()` 在 `CareerStoryScreen.onDisappear` 立即作废加载代数并取消全部在途任务、全量改用 `.coverURL` 与无障碍 5 秒停钟定格 `.paused`；在 `CareerStoryPresentation` 抽离 `shouldRenderLoops`（`.entering` / `.paused` 均保留按 `elapsed` 算出的位姿）、基于中位数定义的 `nichePopularityNote` 与显式区分 `averageLag == nil` 的 `timeMachineLeadText`；在 `CareerStoryScreen` 改用 `@GestureState` + `.onChange` 安全回滚、统一 `startProgress` / `animElapsed` / `easeOutSmooth` 立方体松手收尾、分享态暂停帧时钟；在 `OtherUserCollectionsCache.careerStatistics` 改为任一域失败即快速报错并补单测；在 `OpeningChapter` / `YearRingChapter` 移除会透传的 `.disabled` 并铺满按钮 `contentShape`；将全部章节内联颜色收口至 `CareerStoryTheme` 并由 `tools/guards/check_career_story.py` 与 `CareerStoryPresentationTests` / `CareerStoryModelsTests` 永久锁定
> - Seen 1×（2026-11-30）

> **认证与 OAuth 回调必须守住三条铁律：① 同一协议的授权、换码与刷新走同源新站端点（`https://next.bgm.tv/oauth/*`）并显式带上全部业务 `scope`，且只有明确业务拒绝（400/401 `invalid_grant` 才清会话、明确拒绝 `set nsfw subject preference` 才锁定 NSFW 开关）才改变持久凭据或权限缓存；② 清理失败登录的半截会话（`TokenStore.clear(expected:clearOAuthState: false)`）不得无条件清空并行新发起的 `oauthState`，`oauthState` 消费与清理须在独立 `oauthStateLock` 与尝试轮次下串行；③ 凡同时存在流式消费观察者（`loginErrors()` + `claimLoginError`）与直接 `await` 调用方（如 `WebAuthenticationBroker.signIn`、`AuthFlowModel`）的异步操作，绝不能在返回后再去反查可被观察者提前清空的共享错误队列，必须由仓库直接返回绑定当次尝试身份的强类型结果（`OAuthCallbackResult` / `LoginAttemptResult` / `PendingLoginFailure?`）再幂等 `claimLoginError(pending)`。** `performLogin` 发布失败并 `await finalizeLogin` 期间，常驻观察者即可率先消费 `pendingLoginError` 并把队列置空；若调用方事后读队列拿到 `nil` 并回退为 `.loginCallbackMismatch`，会把真实断网、无效授权码或磁盘故障覆写成风马牛不相及的回调不匹配。
> - 出事：#53 研发单测先红暴露 `TokenStore.clear(expected:)` 在失败收尾清半截会话时顺手清空并发新发起的 `oauthState`；首轮 Codex 审查指出 `WebAuthenticationBroker.handleActiveSessionCallbackURL` 在 `handleOAuthCallback` 返回 `false` 后调用 `claimCurrentLoginError()` 可能撞上 `AuthFlowModel.startObservingLoginErrors()` 已提前消费队列，导致回退为 `.loginCallbackMismatch` 覆盖真实错误（P2）
> - 修好：#53 为 `TokenStore.clear` 增加 `clearOAuthState: Bool = true` 并在 `AuthRepository.finalizeLogin` 仅交由 `oauthStateLock` 条件清理；在 `AuthRepository` 新增直接携带 `PendingLoginFailure` 的 `handleOAuthCallbackResult` / `handleOAuthCallbackErrorResult` / `loginWithPasswordResult` / `loginWithTokenResult` 并删掉无身份的 `claimCurrentLoginError()`，连带同步 `WebAuthenticationBroker` 与 `AuthFlowModel` 全部登录路径并补齐常驻观察者并发领取回归单测
> - Seen 1×（2026-11-30）

> **全部根标签页与推入二级页必须声明非空 `.navigationTitle`（动态标题经 `ChogumiNavigationTitlePolicy.resolve` 兜底）；无 `.principal` 的居中留白页配对 `.toolbar(removing: .title)`，而含条件显隐 `.principal` 的页面必须在隐藏分支无条件输出具体非空占位视图，严禁靠 `if` 留空。** 缺失 `.navigationTitle` 会让系统长按返回键弹出的导航历史菜单出现空白行；而在带有条件 `if showsTitle` `.principal` 的详情页上补齐 `.navigationTitle` 后，顶部归零、`if` 为假时 SwiftUI 会把空 `.principal` 当作无自定义标题槽，直接将底层 `.navigationTitle` 漏显到头图顶栏上。
> - 出事：真机/模拟器验收指出长按系统返回键弹出的导航历史菜单多页空白，排查全仓发现 4 个根标签页与 11 个二级页漏配 `.navigationTitle`，且 `SubjectDetailScreen`、`MonoScreen`、`IndexScreen`、`TopicScreen`、`GroupDetailScreen` 的 `.principal` 存在条件空分支风险
> - 修好：新增 `ChogumiNavigationTitlePolicy.resolve(_:fallback:)`，为全仓 15 处页面补齐非空 `.navigationTitle`，为 `TodayScreen` 与 `UserProfileScreen` 配对 `.toolbar(removing: .title)`，将 5 个条件 `.principal` 改为无条件非空占位（`1×1` `Color.clear` 或透明渐变 `Text`），并在 `tools/guards/check_ui_tokens.py`（U7）与 `ShellPrimitivesTests` 永久锁死
> - Seen 1×（2026-11-30）

> **原生 `UITabBarController` 右侧条件分离浮钮必须复用单一常驻 `detachedActionTab`（iOS 27+ `UITab` / iOS 26.x `UISearchTab`），在搜索与撰写之间切换时原地更新标题与图标而不重建标签数组；结构性增删分离浮钮时在 iOS 27+ 必须把 `setTabs` 与 `setProminentTabIdentifier` 包进 `performBatchUpdates` 原子合批。** 分别持有 `searchTab` 与 `composeTab` 并在切换底栏标签时分步调用 `setTabs` 与 `setProminentTabIdentifier`，会让原生底栏在中间帧把新浮钮短暂塞进主底栏胶囊闪现出 5 个标签，随后才弹出为右侧独立圆钮。
> - 出事：真机/模拟器验收指出在「探索 / 进度 / 圈子」之间切换时，底部导航栏先闪现 5 个标签合并胶囊再弹开右侧圆钮
> - 修好：抽出 `ChogumiDetachedTabSyncPolicy.resolveUpdate(...)`，将 `NativeTabBarController` 改为单一常驻 `detachedActionTab`（搜索与撰写之间原地改写 `.title` / `.image`，结构性增删在 iOS 27+ 经 `performBatchUpdates` 原子合批 `setTabs` 与 `setProminentTabIdentifier`），并在 `tools/guards/check_shared_primitives.py` 与 `ShellPrimitivesTests` 固化门禁与单测
> - Seen 1×（2026-11-30）

> **原生液态玻璃 `ToolbarItem` / `ToolbarItemGroup` 内的单图标按钮与菜单严禁显式叠加 `.frame(width: ChogumiControlMetrics.circularIconSide, height: ChogumiControlMetrics.circularIconSide)`，且须选用方形紧凑 SF Symbols（如 `square.grid.2x2` / `square.grid.3x3` 替代 `rectangle.3.group`）或对偏宽符号施加 `.imageScale(.small)`。** 在原生玻璃工具栏项内把图标显式框为 `44×44pt` 会与系统内边距叠加，连同横向较宽的符号一起把标准 `44×44pt` 正圆玻璃钮撑成横向椭圆。
> - 出事：真机/模拟器验收指出多个导航栏单图标玻璃按钮呈椭圆而非正圆，全仓排查出探索页与每日放送使用宽符号 `rectangle.3.group`、进度与搜索范围菜单偏宽，以及 7 个文件 9 处原生玻璃 `ToolbarItem` / `ToolbarItemGroup` 内存在显式 `circularIconSide` 宽高框
> - 修好：将 `rectangle.3.group` 替换为 `square.grid.2x2`（探索）与 `square.grid.3x3`（每日放送），为 `ProgressSubjectTypeMenu` 与 `SearchScopeToolbarMenu` 应用 `.imageScale(.small)`，移除 9 处原生玻璃工具栏内的显式 `circularIconSide` 框，并在 `check_ui_tokens.py`（U8）、`check_shared_primitives.py`、`check_explore.py` 与 `check_progress_and_search.py` 锁定契约
> - Seen 1×（2026-11-30）

> **模态编辑器 `.sheet`（如 `GroupTopicComposerSheet`）体内严禁放置行内 SwiftUI `Menu { ... }` 选择器，须改为普通按钮触发挂在独立视图节点且与验证弹窗互斥的嵌套 `.sheet`（如 `GroupTopicTargetPickerSheet`）。** 在嵌套 `NavigationStack` 且含自动聚焦输入框的模态 `.sheet` 体内点击行内 `Menu` 会触发 UIKit / SwiftUI 模态呈现冲突，导致整张发帖面板被意外关闭退回底页而下拉菜单孤立留在主壳之上。
> - 出事：真机/模拟器验收指出在「圈子」发新帖面板内点击目标小组下拉菜单时，整个发帖面板直接关闭退回圈子页
> - 修好：将 `GroupTopicComposerSheet.targetGroupPickerRow` 改为普通 `Button` 弹出挂载于独立视图节点的嵌套 `GroupTopicTargetPickerSheet`（按 `GroupTopicTargetPickerPolicy` 门控并与 `TurnstileChallengeSheet` 互斥），并在 `tools/guards/check_community_suite.py` 与 `CommunityAndTimelinePresentationTests` 锁定禁止在 `GroupTopicComposerSheet.swift` 使用行内 `Menu`
> - Seen 1×（2026-11-30）

> **实时标签输入切词（`CollectionTagEditorState.updateInputText`）严禁按 `Character.isWhitespace` 切分，必须仅按显式提交分隔符（半角空格 `" "`、全角空格 `"\u{3000}"`、`"\t"`、`"\n"`、`"\r"`）触发实时成签，将完整 NFKC 与 `.whitespacesAndNewlines` 归一化留给提交校验且在重复判定两侧对称归一化。** iOS 中文拼音输入法在未上屏组合串中会插入六分之一空格 `U+2006` 作为音节分隔符（如 `"qi\u{2006}huan"`），`Character.isWhitespace` 会将其误判为空格并在输入途中强行切碎拼音生成非法短标签。
> - 出事：收藏编辑标签功能审查指出初版使用 `.lastIndex(where: { $0.isWhitespace || $0.isNewline })` 实时切词会打断 iOS 拼音输入法 `U+2006`，且 `CollectionInput.tagProblem` 未对两侧执行对称 NFKC 归一化
> - 修好：在 `CollectionTagEditorState` 改为 `isLiveCommitDelimiter(_:)` 仅响应显式提交空白符，在 `CollectionInput.tagProblem` 两侧对称 NFKC 归一化，补充 `U+2006` 先红后绿回归单测并在 `tools/guards/check_shared_primitives.py` 禁用实时 `isWhitespace` 切词
> - Seen 1×（2026-11-30）

> **全应用所有草稿表（`topic_reply_drafts` 与 `post_drafts`）必须统一经 `draftLock` 与 `PendingPayload` 内存暂存区、350ms 防抖及 `ChogumiApp` 非活跃期全局 `flushPending()` 串行落盘，同时按楼层 `postId` 建键并缓冲未绑定早打字；所有异步 `bindDraftOwner` / 恢复 / 延迟写回必须校验 `ownerGeneration`、`editingSession`、`unboundBindToken` 与实时 `owner.session.sessionState == container.sessionState`，严禁切号后迟到任务复活旧 `draftOwner` 或跨账号串写草稿。** 未统一走防抖、后台落盘与未绑定缓冲会在冷杀或快退时丢字；动态回复按 `replyToId` 建键会让同锚点下不同楼中楼相互覆盖；而未按代数与当前会话校验的异步绑定与读盘回包在切换账号后会把旧账号草稿复活或写入新账号表。
> - 出事：草稿持久化全仓审计检出 6 处丢字与键冲突缺陷（D1 至 D6：日志/目录/单集缺防抖与全局切后台落盘、`draftOwner == nil` 早打字丢失、`topic_reply_drafts` 绕过 `draftLock` 暂存、动态回复误按 `replyToId` 建键、说说面板取消/下滑未落盘、角色留言绑定期间输入丢失）；随后独立审查进一步检出 `GroupTopicComposerModel`、`CommentReplyDraftHelper` 与各回复模型在跨 `await` 绑定与恢复路径缺少 `ownerGeneration` / `editingSession` / 实时 `sessionState` 校验可能导致切号串写
> - 修好：在 `DraftRepository` 统一 `PendingPayload` + `draftLock`（覆盖 `stageTopicReplyDraft` 与 `timelineReplyDraftKey(timelineId:postId:)`），在 `ChogumiApp` 增加 `scenePhase != .active` 全局 `flushPending()`，在 `CommentReplyDraftHelper`、`TopicViewModel`、`TimelineViewModel`、`BlogViewModel`、`IndexViewModel`、`EpisodeDiscussionModel`、`MonoReplyComposerSheet` 与 `GroupTopicComposerModel` 补齐未绑定缓冲、取消/下滑落盘、`ownerGeneration`、`editingSession`、`unboundBindToken` 及恢复态会话一致性校验，并写入 `check_data_and_concurrency.py`、`check_reader_suite.py`、`check_community_suite.py` 与 `ChogumiDataTests`
> - Seen 1×（2026-11-30）

> **角色/人物与用户肖像从列表进入详情时必须复用跨尺寸缓存候选与阶段感知占位（`.loading` 仅呈中性骨架，`.failed` 或空地址才显双色纹章），并经有界提示缓存 `MonoPortraitHintCache` 首帧直出。** 仅对 `/pic/cover/` 解析低清候选而遗漏 `/pic/crt/`、`/pic/person/`、`/pic/user/`，并在 `CachedAsyncImage` 加载期无条件渲染 `MonoCircularCrestView`，会导致进入 `MonoScreen` 在高清图解码前短暂闪现首字色块。
> - 出事：真机/模拟器实测指出从角色/人物列表点进 `MonoScreen` 时头像先闪一下双色首字纹章再变真图
> - 修好：在 `BgmWeb` 抽出共享 `splitBangumiMedia(_:)` 与 `portraitURL(for:quality:)` 覆盖全部 Bangumi 肖像/头像尺寸段，为 `ImageDataProviding` 新增零网络磁盘回退 `firstCachedData(in:)`，为 `CachedAsyncImage` 新增 `CachedImagePlaceholderPhase`（`.loading` vs `.failed`）并在 `MonoPortraitHintCache` / `MonoViewModel` / `MonoPageSkeletonView` 实现第 0 帧零闪烁直出，同步写入 `check_shared_primitives.py` 与单元测试
> - Seen 1×（2026-12-01）

> **带有 `.principal` 原生分段 `Picker(...).pickerStyle(.segmented)` 的页面严禁将 `.toolbar` 直接挂在条件切换的 `@ViewBuilder` 分支或 `Group { switch ... }` 上，必须以稳定 `ZStack` 包裹内容、对 `.principal` 声明 `.sharedBackgroundVisibility(.hidden)` 并以遵循 `accessibilityReduceMotion` 的 `ChogumiMotion.indicator` 动画驱动选定绑定。** 将 `.toolbar` 挂在 `Group { switch ... }` 或条件切换的根滚动视图上，切换分段与异步加载态时会触发 SwiftUI 销毁并重建底层 `UISegmentedControl`，导致 iOS 26/27 原生液态玻璃滑块瞬移无滑动过渡。
> - 出事：真机/模拟器实测指出 `UserMonoCollectionsScreen`（`角色 | 人物`）顶栏分段切换时滑块直接跳变无滑动动画，连带清查出兄弟页 `UserIndexesScreen`、`UserFriendsScreen` 与 `InboxScreen` 存在同类问题
> - 修好：4 个页面全部改用稳定 `ZStack` 包裹条件内容、为 `.principal` 补充 `.sharedBackgroundVisibility(.hidden)` 与 `ChogumiMotion.indicator` 动画绑定，经 iOS 27.2 模拟器逐帧核实 `UISegmentedControl` 实例复用（`same=true`）与 `_UILiquidLensView` 平滑滑动，并固化进 `check_profile_suite.py` 与 `check_messages_and_sidebar_suite.py`
> - Seen 1×（2026-12-01）

> **评论楼层 BBCode 正文折叠严禁使用固定像素 `.frame(maxHeight:).clipped()`，必须按 AST 与视觉行边界（纯文本 `.lineLimit`、行内表情 CoreText 折行、代码块按行切片）收敛，且折叠态完整保留首张图片并仅隐藏第 2 张及后续图片。** 按固定像素高度硬裁剪会把底部文字腰斩成半行、把首张插图切掉下半截，且无法区分超长文字与多图折叠。
> - 出事：真机/模拟器实测指出楼层长回复被固定像素 `collapsedBodyMaxHeight` 从文字中间与图片半截裁断
> - 修好：删除 `collapsedBodyMaxHeight` 与 `collapsedLineHeightMultiplier`，在 `BBCodeView.swift` 引入 `BBCodeCollapsePolicy`、`BBCodeCollapseProjector` 与单遍投影 `CollapsibleBBCodeView`，搭配 `CommentFloorCollapseTogglePresentation`（`展开全文` / `收起` + `还有 N 张图片`），并固化进 `check_composer_and_typography.py`、`BBCodeViewTests` 与 `B32CommentFloorTests`
> - Seen 1×（2026-12-01）

> **排查 OAuth 缺权限（403 `NOT_ALLOWED`）与密码登录后丢失网页会话时必须分别核查服务端应用配置与本机钥匙串签名权限：上游 `next.bgm.tv/oauth/authorize` 忽略请求 `scope` 参数而只按 `bgm.tv/dev/app` 后台勾选签发权限；未签名模拟器（`CODE_SIGNING_ALLOWED=NO`）或侧载包因缺失钥匙串权限令 `SecItemCopyMatching` / `SecItemAdd` 返回 `errSecMissingEntitlement`（`-34018`），会导致 `KeychainCookieCipher` 静默跳过写入 `sealedWebCookie`。** 仅看客户端代码会误以为代码漏传 `scope` 或密码登录未拿回 Cookie；而在 `-34018` 下无受保护本地回退密钥会让每次密码登录后的站内短信与编辑资料都退回「需要网页会话」。
> - 出事：真机/模拟器实测发现新登录令牌仅含 8 项 scope（缺 `read/write:user`、`relationship`、`notify`）导致 NSFW 开关报缺权限；使用 `CODE_SIGNING_ALLOWED=NO` 安装模拟器包后账号密码登录仍提示短信/编辑资料需要网页会话
> - 修好：核对上游 `bangumi/server-private` 并同步记录在 `AuthAPI.swift` 与 `docs/dev/guide.md` §1.3；为 `KeychainCookieCipher` 增加可选 `fallbackKeyURL`（`ChogumiAuth/chogumi_webcookie.key`，仅在 `errSecMissingEntitlement` `-34018` 时经 `Mutex` 原子创建 `0o600` 排除云备份的受保护本地密钥，其他钥匙串错误仍安全返回 `nil`），模拟器安装改用标准签名构建，并补齐先红后绿单测
> - Seen 1×（2026-12-01）

> **全仓严禁使用 SwiftUI 的可失败可选解包构造器 `Binding($optionalState)`（底层 `BindingOperations.ForceUnwrapping`），模态表单草稿必须经 `.sheet(item:)` 配 `Binding.chogumiUnwrapped(_:fallback:)` 安全桥接。** SwiftUI 的 `Binding.init?(_ base: Binding<Value?>)` 通过 `BindingOperations.ForceUnwrapping` 投影底层可选值；在 `.sheet` 点击关闭或保存置 `nil` 的退场事务刷屏期间，子控件（如 `TextField` / `Toggle`）的 `Binding.Box.update` 仍会在 `GraphHost.flushTransactions()` 中读取该投影并触发 `EXC_BREAKPOINT`（`SIGTRAP` / `brk 1`）必现闪退。
> - 出事：真机/模拟器实测「我的目录 -> 右上角 `+` 新建目录 -> 左上角 `xmark` 关闭」100% 闪退，崩溃日志 `Chogumi-2026-12-01-083342.ips` 指向主线程 `SwiftUICore` `BindingOperations.ForceUnwrapping.get(base:)`（`IndexEditorDraft`）；全仓清查同时检出 4 处同类兄弟隐患（`IndexScreen` 的 `editorDraft` / `entryCommentDraft` / `linkDraft` 与 `UserProfileSheetsView` 的 `editDraft`）
> - 修好：在 `ChogumiUI` 新增 `Binding.chogumiUnwrapped(_:fallback:)`（源值置 `nil` 后返回最近非空快照防崩溃与白闪、忽略退场迟到写入防草稿复活），为 `IndexEditorDraft` 与 `IndexLinkDraft` 补齐 `Identifiable` 并将全仓全部 5 处 `.sheet` 统一迁至 `Binding.chogumiUnwrapped`，在 `tools/guards/check_ui_tokens.py` 新增全局 U9 门禁永久禁用 `Binding(_:)` 可选强解包构造器并补齐单测
> - Seen 1×（2026-12-01）

> **固有宽度聊天气泡严禁在 `.background` 之前叠加 `.frame(maxWidth: maxBubbleWidth, alignment: .leading)`，且 `BBCodeView(expandsToFullWidth: false)` 的行内表情流式布局（`BBCodeInlineFlowLayout`）必须按 `min(maxRowWidth, maxWidth)` 收缩而不返还父容器全宽、并禁止将收缩后宽度回灌进 `BBCodeParagraphView.measuredWidth`。** 在 `HStack` 配 `Spacer` 的行内，带有限 `maxWidth` 的 `FlexFrame` 仍会按灵活性规则先拿满 `maxBubbleWidth`（280pt）再把背景铺满整个框架，令 `"hi"`、`"你是"` 等短私信气泡全部撑满行宽；同时 `BBCodeInlineFlowLayout.sizeThatFits` 返回 `proposal.width` 会把含表情短气泡再次拉宽至 280pt，而将收缩后宽度减 2pt 回写 `measuredWidth` 会引发逐帧缩窄死循环。
> - 出事：真机/模拟器实测站内短信对话页中 `"hi"`、`"你是"`、`"hihihi"` 等短气泡均撑满至最大气泡宽度
> - 修好：在 `ChogumiUI` 新增 `PmBubbleMaxWidthLayout` 在 `.background` / `.contentShape` / `.contextMenu` 之前按内容固有宽度封顶；在 `BBCodeView.swift` 为 `BBCodeInlineFlowLayout` 传入 `expandsToFullWidth` 收缩宽度并仅在 `expandsToFullWidth && availableWidth == nil` 时更新 `measuredWidth`；`PmConversationScreen` 传入 `measuredWidth: maxBubbleContentWidth`；补齐 `ImageRenderer` 像素宽先红后绿单测与 `check_messages_and_sidebar_suite.py` 门禁
> - Seen 1×（2026-12-01）

> **全幅沉浸头图溶底与护读幕布严禁使用纯白/纯黑 `canvasColor` 遮罩或少段折线渐变，必须以 `CoverAmbientPalette` 明暗分校准的封面强调色（`heroAccentBacking` / `heroAccentWash` / `heroBackdropTint`）配合 $C^2$ 连续多阶曲线 `HeroDissolveCurve` 直接羽化浸染背景，且叠加在 `ImmersiveHeroBackdrop` 之上的模糊延续层与浸染幕布必须在自身底框之前归零，杜绝简介下方水平接缝。** 5 阶折线遮罩在停靠点处产生陡峭斜率突变与马赫带生硬感；在 `HeroProgressiveBlurArtworkBackdrop` 顶层叠加到达底缘 `100%` 不透明的 `Color.black` / `canvasColor` 幕布不仅会把标题与简介背景洗白/洗黑吞噬封面强调色，还会在 `effectiveHeight + 240pt` 处截断底层 `ImmersiveHeroBackdrop` 余晖形成肉眼可见的水平接缝。
> - 出事：模拟器实测 `SubjectDetailScreen` 时，封面下缘羽化偏生硬，标题与简介区被纯白/纯黑护读幕布覆盖且简介下方出现水平色阶接缝
> - 修好：在 `AmbientCoverPalette.swift` 校准 18 桶亮彩提取并新增明暗明度分离、满足全色相 WCAG 对比度且黑白封面严格中性的 `heroAccentBacking` / `heroAccentWash` / `heroBackdropTint`；在 `ImmersiveHeroScaffold.swift` 新增 `HeroDissolveCurve`（五次 $C^2$ `smootherstep` 与低中段斜率 `featheredEase`、16 阶 `fadeOutStops` / `bellStops` / `backdropColumnStops`）统一驱动 `HeroSharpArtworkDissolveMask`、`HeroBlurredContinuationMask`、封面强调色 `coverAccentImmersionVeil` 与 `ImmersiveHeroBackdrop`，移除 `HeroProgressiveBlurArtworkBackdrop` 内的白/黑护读幕布并同步更新 `SubjectHeroAndSynopsisView`、`SubjectDetailSkeletonView`、`HeroDissolveAndAccentTests` 与 `check_shared_primitives.py` 门禁
> - Seen 1×（2026-12-01）

> **作品详情页头图严禁从封面中段（如 `0.34`–`0.42`）起雾遮挡下半幅原画、严禁拿全局高饱和微亮点替代底缘实采色、严禁在浅色模式强行将黑红等极暗底缘封面漂白成刺眼浅粉、严禁把未经亮度衰减的模糊原图叠在已校准三区色桥之上冲垮深色白字/浅色墨字对比度、严禁将底缘裁切写死为单一竖屏比例而忽略横屏旋转，且整页必须以底缘取色统一到底而非滚过头图后跳回暖白/纯黑画布。** 中段叠加不透明雾幕会把海报下半部角色与构图完全抹除；未经校准衰减的模糊原图盖在三区色桥之上时，纯白/高亮封面会在深色模式下将白字背景冲亮至对比度不足 `2:1`；写死竖屏宽高比会导致横屏顶对齐裁切的真实底缘与取色错位；而仅在头图下方铺短条渐变再回退 `ChogumiColors.canvas` 会让详情页滚下后仍是大片白底。
> - 出事：#58 合并后真机级模拟器验收指出封面下半部分被 `0.34`/`0.42` 浓雾彻底遮盖、滚下后背景仍退回白色、且暗底封面在浅色模式下被强行漂白成草莓粉与封面底边脱节；#59 审查补充检出模糊延续层位于色桥之上会令深色模式亮封面标题对比度塌陷，以及横屏宽容器未按实际可视宽高比采样底缘
> - 修好：在 `AmbientCoverPalette.swift` 新增按 `visibleAspectRatio` 分桶缓存（`aspectScopedCacheKey`）的严格可见裁切底缘 18%（`y ∈ [0.82, 1.00]`）采样与左 / 中 / 右三区局部色（`BottomEdgeProfile`）、方案 C 自适应极性 `subjectEffectiveColorScheme(for:)`、全页底色 `subjectPageBackgroundColor(for:)` 与经 `clampBridgeLuminance` 限幅的三区色桥 `subjectBottomBridgeColors(for:)`；删除 `coverAccentImmersionVeil`，将 `HeroSharpArtworkDissolveMask.dissolveStartLocation` 锁至 `0.82` 保持 `0%–82%` 封面 100% 锐利，将经 `pageBackground.opacity(...)` 衰减的 `40pt` 底缘柔化层置于已校准三区色桥之下延展 `216pt` 至简介中部归零入整页 `subjectPageBackgroundColor`，在 `SubjectPoster` 与 `SubjectDetailViewModel` 全链路透传 `HeroBackdropContext.visibleAspectRatio`，并在 `HeroDissolveAndAccentTests` 与 `check_shared_primitives.py` 锁定全部契约
> - Seen 1×（2026-12-01）

> **Swift `String` 中 `"\r\n"`（CRLF）是单个 `Character`（Extended Grapheme Cluster，`"\r\n".count == 1`），严禁在 `hasPrefix("\r\n")` / `hasSuffix("\r\n")` 分支后调用 `dropFirst(2)` / `removeFirst(2)` / `dropLast(2)` / `removeLast(2)`，且按字符扫描换行必须显式匹配 `ch == "\r\n" || ch == "\n" || ch == "\r"`。** 把 CRLF 当成 2 个字符做 `removeLast(2)` 会在独立 `"\r\n"` 文本上直接触发 `RangeReplaceableCollection` `EXC_BREAKPOINT` / `SIGTRAP` 必现闪退，并在带正文的文本上静默吞掉相邻字符；漏判 `"\r\n"` 字符簇还会令换行拆分器跳过 CRLF 并将裸 `"\r\n"` 送进块前裁剪逻辑。
> - 出事：真机级模拟器打开含 CRLF 换行的帖子触发 `Chogumi-2026-12-01-103956.ips` 闪退，崩溃栈指向 `BBCodeView.swift` `trimTrailingSingleNewline` 的 `text.removeLast(2)`；全仓清查同时检出 `WebHTMLParser.stripSingleLeadingNewline` 与 `PmPageParsers.cleanText` 存在同类 `dropFirst(2)` 吞首字缺陷
> - 修好：统一改为校验单字符簇 `"\r\n" || "\n" || "\r"` 后仅 `removeLast()` / `dropFirst()`（1 步）并在 `emitTextSplittingParagraphs` 统一用 `isNewlineCluster` 识别 CRLF/LF/CR，补齐先红后绿单元测试并在 `tools/guards/check_data_and_concurrency.py` 新增全仓静态门禁永久封堵 CRLF 两步裁剪
> - Seen 1×（2026-12-01）

> **两阶段加载（缓存缩略图占位 -> 原图升级）在原图拉取或解码失败时，绝不可因为屏幕上已有低清垫图而静默吞掉报错；嵌套在 UIKit 宿主里的 SwiftUI 悬浮控件必须使用可随 Dynamic Type 缩放的 `ChogumiTypography` 与 `ChogumiControlMetrics`；且 BBCode 贴内引用的 Bangumi 缩略图地址进全屏看图器前必须经 `BgmWeb.originalImageURL` 升级至原图并保留原嵌地址作垫图。** 已有垫图却隐藏原图失败会让保存与分享按钮长期灰置且无重试入口；固定字号符号按钮在无障碍大字号下无法按比例缩放；直接拿 `resolveBBCodeImageURL` 结果当 `originalURL` 会把 `/r/200/pic/cover/l/...` 或 `/pic/photo/m/...` 缩略图当作原图展示与保存。
> - 出事：#60 初版 `ImageViewerPageViewController` 仅在 `imageView.image == nil` 时显示错误覆盖层且悬浮控件误用 `.font(.system(size:))`；第二轮审查指出 BBCode 嵌入缩放版 Bangumi 图片地址时未升级原图
> - 修好：#60 新增 `onOriginalLoadFailed` / `onOriginalLoadCleared` / `pendingOriginalFailure` 与 `retryOriginalLoad()` 保留缩略图并经查看器内 `FailureNoticeCenter` 展示带重试横幅；悬浮控件与错误图标改用 `ChogumiTypography` 与 `ChogumiControlMetrics`；在 `BgmWeb` 扩充 `photo` 家族并新增 `BgmWeb.originalImageURL(for:)` 与 `MediaURLResolving.originalImageURL(for:)`，使 BBCode 画廊自动升级 Bangumi 缩放/旧档地址且原样保留外链图，并补齐单测与 `check_shared_primitives.py` 门禁
> - Seen 1×（2026-12-01）

> **放送提醒直接读取本地收藏快照（`CollectionStore.cachedUserCollections`）时必须显式接入 `NsfwControlling` 过滤并在 NSFW 偏好关闭时同步清理锁屏与待发队列；iOS 上提前写入 `UNCalendarNotificationTrigger` 的本地排程在触发并被用户划掉后不会回写应用账本，后台宽限期补发前必须先按持久化排程记录（`ScheduledAiringEntry`）对账当日已触发条目。** 仅过滤每日放送表而放过本地在看收藏会让带未播剧集缓存的 NSFW 作品经 `followedWorks` 泄漏进锁屏通知；不记录已提交给系统的定时排程会导致 `BGAppRefreshTask` 在 1 小时宽限期内误将已被用户划掉的开播提醒与每日汇总当作未发送而重复弹出。
> - 出事：#61 首轮审查指出 `AiringReminderSource.loadLocalSnapshot` 未按 `NsfwControlling` 过滤在看收藏，以及 `SystemNotificationCoordinator.reconcileAiringReminders(deliverDueWithinGrace: true)` 未对账已由 `UNCalendarNotificationTrigger` 触发并划掉的提醒
> - 修好：#61 在 `AiringReminderSource` 注入 `NsfwControlling` 过滤在看收藏、在追列表与「看过了」动作解析；在 `NsfwPreferenceRepository` 新增 `observeChanges()` 驱动协调器在关闭 NSFW 时立即清理锁屏与待发队列；新增 `ScheduledAiringEntry`、`reconcileAiringPostedIds`、`SystemNoticeLedger.replaceAiringScheduled` 与 `SystemNotificationIdentifiers.airingEntry(fromIdentifier:)`，每轮重排前先将已到点离开待发队列或位于已送达队列的条目落盘进当日已发账本，并补齐单测与 `check_settings_suite.py` 门禁
> - Seen 1×（2026-12-01）

> **异步协调器唤醒结果等待者（`idleWaiters`）前必须先写入失败态，且会话钉死读取的 `catch` 分支必须显式捕获 `SessionChangedError`（而非仅捕获 `Failure.sessionChanged`）。** 在 `EpTapCoordinator` 中若先调用 `endSend` / `settle` 再调用 `emitError`，同步等待提交落定的小组件/通知快捷动作会收到 `.succeeded` 并把真实网络失败静默吞掉、同时把残余错误遗留到下一轮；而 `TokenStore.requireCurrent(session)` 抛出的是 `SessionChangedError`，仅捕获 `Failure.sessionChanged` 会漏掉换号中断导致快照重建不再自动重跑。
> - 出事：#63 开发主屏「待看」小组件单测 `WidgetSnapshotSourceAndRunnerTests` 时先红发现：断网勾选返回 `.succeeded`，且中途切换账号未命中 `Failure.sessionChanged` 重试分支
> - 修好：#63 调整 `EpTapCoordinator` 提交与特别篇失败路径在 `endSend` / `settle` 之前先记录并广播错误、在新周期 `insertActive` 时清空旧错误；在 `WidgetSnapshotCoordinator` 显式捕获 `SessionChangedError` 置位 `needsAnotherRebuild = true` 并为 `rebuildNow` 补齐 `rebuildWaiters` 等待队列，确保意图返回前最新快照已落盘
> - Seen 1×（2026-12-01）

> **小组件跨多实例并发勾选同一集必须双层合并防误推进（协调器按键合并等待 + `EpTapCoordinator` 串行 actor 内核验 `expectedEpisodeId`），待提交勾选态必须严格绑定具体 `(subjectId, episodeId)`（禁止把仅按作品聚合的 `epTapCoordinator.observePending()` / `observeActive()` 灌入快照），所有在途勾选与失败表必须按账号与代际 `(userId, generation)` 隔离并在意图结案写回前重新 `tokenStore.requireCurrent(session)` 校验会话，小组件显式登录深链 `chogumi://login` 必须在本地会话仍为已登录态时同样打开重认证登录页（以会话 `generation` 推进作为自动关闭条件），快照生成与勾选动作解析必须共用同一份章节元数据新鲜度合并函数（`HomeRepository.mergeFreshEpisodes`），导出缩略图文件名必须编入封面 URL 哈希（`WidgetCoverThumbnailKey`）以随封面更新自动失效旧图，快照语义比对（`hasSameSemanticContent` / `hasSameToWatchContent`）必须剔除首帧重建时刻 `nowMillis` 而仅保留未来帧时间边界，且小组件快照的后台续期必须拥有独立于系统通知权限与开关的 `BGAppRefreshTask`。** 仅在解析阶段校验 `expectedEpisodeId` 时，两个小组件在乐观写落盘前并发点击同一集会双双入队 `.advance` 令第二笔把下一话一并标为已看；把在途勾选态仅按 `subjectId` 记录并在 `EpTapCoordinator.writeOptimistic` 写穿数据库后继续沿用，会把刚推进出来的下一话误标为写入中并重复扣减剩余待看集数（2 集秒变 0 集）；若意图失败结案不按会话隔离也不复验 `requireCurrent(session)`，在途期间换号会把 A 账号的失败状态写入 B 账号的同集条目；若 `chogumi://login` 在 `isAuthenticated == true` 时被改道回今日页，小组件写回收到 HTTP 401（本地会话尚未清空）后点击「登录过期」将陷入无重试也无重登的死路；若快照源按 `episodesFetchedAt >= homeProgressMeta` 优先本地更新的开播日期而 `HomeRepository.cachedEpisodes` 盲目以旧首页窗口覆盖，小组件展示可勾选但动作解析判为未开播返回 `nil` 导致点击无反应；缩略图文件名若仅含 `subjectId`，作品换封面后缓存永不失效且不会触发快照变更与重载；直接用合成 `Equatable` 比较含 `nowMillis` 的首帧会让每次重建都判定变化白耗 WidgetKit 刷新配额；若把小组件后台续期搭在通知后台任务上，用户关闭通知或拒授通知权限后预计算帧在 24 小时到期即永久停更。
> - 出事：#63 首轮审查检出 `WidgetSnapshotCoordinator.handleMarkWatchedIntent` 未合并同一集并发意图与首帧时间戳绕过语义快路径；二轮审查检出小组件后台续期耦合在 `SystemNotificationCoordinator` 的通知刷新任务上；三轮审查检出 `pendingSubjectIds` 仅按作品维度标记导致 `writeOptimistic` 推进后误涂下一话并二次扣减剩余集数；四轮审查检出 `WidgetSnapshotSource` 与 `HomeRepository.cachedEpisodes`（供 `AiringReminderSource.resolveWatchedActionTarget` 消费）对本地与首页章节元数据新鲜度策略不一致；五轮审查检出导出缩略图仅按 `subjectId` 命名在封面 URL 变更后永久复用旧图；六轮审查检出意图结案写回 `failuresBySubject` 前未按归属会话复验导致在途换号串写失败态；七轮审查检出 `AppContainer.handleIncomingURL` 在已登录态把 `chogumi://login` 导向今日页而非重认证登录页
> - 修好：#63 在 `WidgetSnapshotCoordinator` 新增按会话隔离的 `InFlightIntentKey` 与 `WidgetAccountOverlayStore`，在意图结案前显式 `tokenStore.requireCurrent(session)` 复验并对乐观写盘校验 `expectedAccount`，在 `AdvanceTarget` 与 `EpTapCoordinator.State` 串行 `.advance` 内新增 `expectedEpisodeId` 核验；新增 `LoginPresentationState` 支持已登录态由 `chogumi://login` 发起重认证并按 `tokenStore.sessions()` 的 `generation` 推进自动收起登录页；将 `pendingSubjectIds` 升级为集级 `WidgetPendingEpisode` 并在 `WidgetSnapshotBuilder` 与 `WidgetToWatchFrame.displayedRemainingEpisodes(pendingEpisodes:)` 双侧按 `(subjectId, episodeId)` 精确裁剪与扣减、移除 `epTapCoordinator.observePending()` / `observeActive()` 订阅；抽取 `HomeRepository.mergeFreshEpisodes(localEpisodes:homeEpisodes:localFetchedAtMillis:homeSnapshotMillis:)` 统一 `HomeRepository.cachedEpisodes` 与 `WidgetSnapshotSource` 的新鲜度合并策略；新增 `WidgetCoverThumbnailKey.fileName(subjectId:sourceURL:)` 将封面 URL SHA-256 前缀编入缩略图文件名使换图自动失效并清理旧文件；在 `WidgetToWatchFrame` 新增 `hasSamePayload(as:)` 并以 `WidgetSnapshot.hasSameToWatchFrames` 剔除首帧重建时间戳；新增独立后台刷新任务 `WidgetShared.backgroundRefreshTaskId`（`io.github.touhougo.chogumi.widgets.refresh`）与 `nextBackgroundRefreshDelaySeconds(nowMillis:)`，并补齐单测与 `check_widgets.py` W9 门禁
> - Seen 1×（2026-12-01）

> **楼层长按 `.popover` 严禁直接锚在整层全宽/超长主帖矩形上且不约束纵向箭头，必须经 `CommentFloorPopoverAnchor` 计算落点处 `1×1` 紧凑锚区与严格纵向 `arrowEdge`；BBCode 贴图管线必须支持无外联、禁脚本的沙盒 SVG 矢量光栅化，按自然逻辑尺寸与徽章并排规则（`BBCodeImageLayout`）绘制且将单张失败图收拢为带重试与浏览器入口的紧凑「图片加载失败」小条，位图降采样后必须独立保留朝向校正后的原始尺寸（`DecodedImage.sourcePixelSize`）供排版消费而非把降采样缩略图尺寸当成原图自然尺寸，共享图片缓存中的失败记录必须设短 TTL 并支持 `clearFailure(forKey:)` 立即重试；小组与目录简介须开启 BBCode 渲染。** 直接把 `.popover` 挂在超长主帖 `VStack` 上时，UIKit 垂直方向无可用空间，会强制切换左右侧箭头把 `280pt` 宽浮层压窄到约 `190pt`，导致两侧操作图标与贴贴列被齐腰裁切；仅依赖 `CGImageSourceCreateWithData` 无法解码商店与开源徽章等 SVG 贴图，同时将全部图片强拉满栏宽并套用 4:1 裁切与静态 16:9 灰框会把小徽章拉变形且在失败时留下巨型灰框；在 `AppContainer` 级共享 `BBCodeImageAspectRatioCache` 中无限期缓存失败 URL 会导致瞬时断网或服务端抖动后整次运行期都无法靠重试或重进恢复；若把 `maxPixelSize` / 动图内存预算降采样后的 `pixelSize` 直接作为不放大排版的自然尺寸，800×8000 长截图按 1600 限边降采样为 160×1600 后会被错误压成 160pt 窄条；小组与目录简介按纯 `Text` 渲染会原样露出 `[url=...]` 标记。
> - 出事：#64 真机级模拟器打开含 SVG 徽章的超长小组主帖并长按时，长按浮层左右图标与两列贴贴被严重裁切，SVG 徽章解码失败残留 16:9 巨型灰框，小组简介露出原始 `[url=...]` 标记；首轮审查补充指出共享 `BBCodeImageAspectRatioCache` 记录永久失败态会阻断断网恢复后的重试；二轮审查补充指出位图降采样后的 `pixelSize` 被当作自然尺寸会把超长截图压窄
> - 修好：#64 在 `CommentFloorPresentation.swift` 与 `CommentFloorView.swift` 新增 `CommentFloorPopoverAnchor` 与 `UIGestureRecognizerRepresentable` 落点长按手势，锚定 `1×1` 矩形与严格 `.top`/`.bottom` 纵向箭头；新增 `SVGRasterizer.swift`（严格 XML 嗅探、拒 HTML 与 `<!ENTITY`、禁 JS、严格 CSP、`nonPersistent` 数据源与 `@3x` 逻辑点尺寸分离）并接入 `DecodedImage.decodeAsync` 与 `ChogumiImageViewerViewController`；在 `DecodedImage` 为静态与动图独立保存 EXIF 朝向校正后的 `sourcePixelSize` 并令 `naturalPointSize` 返回 `sourcePixelSize`；在 `BBCodeView.swift` 新增 `BBCodeImageLayout`、`BBCodeImageBlockGrouping`、支持原地重试与浏览器打开的 `BBCodeFailedImageBar`，并为 `BBCodeImageAspectRatioCache` 失败态引入 30 秒 TTL 与 `clearFailure(forKey:)`，补齐嵌套 `[url]` 图片链接继承与块尾多余换行裁剪；在 `CollapsibleTextBlock` 增加 `rendersBBCode` 并在小组与目录详情页启用，同步补齐单测与 `check_composer_and_typography.py` 门禁
> - Seen 1×（2026-12-01）

> **桌面小组件按固定行上限铺排多条事件条时必须按 iOS 中文 PingFang SC 真实行高验算 6.1 英寸内边距垂直预算并经 `ViewThatFits(in: .vertical)` 逐级收拢至完整整行，实时倒计时严禁使用 `Text(..., style: .timer)` 而必须统一采用 `Text(timerInterval:countsDown: true)` 并由纯函数显式注入 `nowMillis`，且小组件 `Link(destination:)` 内的标题与静态副标题严禁使用层级色 `.foregroundStyle(.primary/.secondary)` 而必须使用显式语义色 `Color(.label)` / `Color(.secondaryLabel)`。** SwiftUI 默认动态字阶在 PingFang SC 下的实测行高显著高于英文字体估算（`.largeTitle` 约 41pt、`.subheadline` 22pt、`.footnote` 19pt、`.caption` 17pt、`.caption2` 16pt），若事件条叠加 `.fixedSize(horizontal: false, vertical: true)` 且未按小/中/大三家族收紧内边距与间距，在 6.1 英寸小/中尺寸（`126pt` 内高）与大尺寸（`322pt` 内高）下必然发生底部事件条半截裁切；`Text(target, style: .timer)` 在越过目标时刻后会反向正数计时，且 `SystemFormatStyle.Timer` 在中文区域会展开为过长文字或负值，唯有 `Text(timerInterval: now...airAt, countsDown: true)` 才能零配额走秒并在到点归零不出现负数；而在 SwiftUI `Link` 标签内部，`.primary` 与 `.secondary` 会被链接默认 tint 覆盖成系统链接蓝，必须改用 `Color(.label)` / `Color(.secondaryLabel)` 才能保持正文与副标题的中性对比度。
> - 出事：开发「放送」小组件初版时，小/中/大尺寸事件条沿用统一外边距与行高导致 6.1 英寸内高超出 `15–32pt` 存在底部裁切隐患；集成阶段在 iOS 27.2 模拟器渲染全尺寸预览时进一步发现 `AiringEventStripRow` / `AiringEventStripSubtitleView` 在 `Link` 内使用 `.primary`/`.secondary` 令全部片名与静态副标题变蓝，且中尺寸 `78pt` 左栏将「今天 4 部更新」拆字折行
> - 修好：拆分 `AiringEventStripStyle`（`.small` / `.medium` / `.large`）及对应 `WidgetAiringLayoutMetrics` 间距与内边距（中尺寸左栏加宽至 `88pt`），以 `ViewThatFits(in: .vertical)` 保证小/中/大尺寸仅渲染完整整行、小尺寸在 6.1 英寸与大字号下自适应收拢日期字阶与条数；全部实时倒计时统一改用 `Text(timerInterval:countsDown: true)` 并由 `WidgetAiringTimelinePlanner` / `WidgetAiringPresentation` 纯函数显式注入 `nowMillis`；将 `AiringEventStripRow` / `AiringEventStripSubtitleView` 文本改用 `Color(.label)` / `Color(.secondaryLabel)`；同步补齐 `WidgetAiringPresentationTests` 6.1 英寸 PingFang SC 垂直预算单测与 `tools/guards/check_widgets.py` W10/W11/W12 门禁
> - Seen 1×（2026-12-02）

> **可配置小组件 `AppIntentConfiguration` 的 `EntityQuery.entities(for:)` 在已指定作品移出在看、NSFW 隐藏或快照暂不可用时必须原样保留已保存 ID 并返回不泄密占位实体（严禁返回空数组令 WidgetKit 静默清空参数退回自动模式），满版海报缩略图（510px `-poster.jpg`）必须与清单缩略图（120px `-thumb.jpg`）分变体导出、纳入 `referencedCoverFiles()` 统一保活与孤立回收，勾选乐观态写盘必须同步重载 `toWatchKind` 与 `continueKind`，且小组件玻璃态勾选圈必须将 `.glassEffect(.regular, in: .circle)` 置于 `.background` 而非直接套在前景描边 `Circle` 上。** WidgetKit 在调用 `timeline(for:in:)` 前会先通过 `EntityQuery.entities(for:)` 水合已保存配置；若仅返回当前 `suggestedEntities()` 中仍可勾选的作品，一旦用户把指定作品改为「看过」、关闭 NSFW 或遇快照暂不可读，系统会把 `configuration.subject` 置为 `nil` 并把组件静默切回自动模式，使「这部作品已不在在看列表」状态永远无法触发；此外若只给待看清单导出 120px 缩略图或未在乐观写盘后同时通知 `continueKind`，满版小组件会出现明显糊图与点击勾选圈延迟反馈；而将 `.glassEffect` 直接挂在 `Circle().fill().strokeBorder()` 上会在 WidgetKit 离线快照与无动态玻璃宿主渲染中令整个前景圆环消失。
> - 出事：开发「继续看」小组件初版时，`SubjectEntityQuery.entities(for:)` 仅在快照命中候选时返回实体，导致已移出在看或快照暂不可用时的指定作品在 WidgetKit 侧静默丢失并退回自动模式；集成阶段在 iOS 27.2 模拟器渲染全状态海报预览时进一步发现 `idleGlassCircle` 与 `waitingCheckCircle` 因前景直接挂载 `.glassEffect` 导致描边圆环完全不可见；#66 首轮审查指出候选总数超过 24 部时，用户显式指定排位靠后的作品未优先进入 `exportPosterCovers` 导出列表导致永久退回无图兜底；二轮审查指出 `exportPosterCovers` 在快照发布主路径对 24 部候选逐个等待 3 秒网络超时会拖慢勾选落盘与后台刷新
> - 修好：在 `WidgetContinueResolver.resolveEntities(for:loadResult:atMillis:)` 保留全部有效已保存 ID（命中快照返回真实标题与进度、移出或 NSFW 隐藏返回 `"已不在在看列表"`、快照暂不可用或未登录返回 `"已指定的作品"`，零敏感标题泄漏）并由 `SubjectEntityQuery.entities(for:)` 直接委托；将 `ContinueWatchingIntents.swift` 迁入 `Chogumi/Widgets/Shared/` 跨主 App 与扩展共享，新增 `WidgetContinueResolver.posterExportSubjectIds` 由 `WidgetSnapshotCoordinator` 经 `WidgetCenter.shared.getCurrentConfigurations` 读取已安装指定 ID 并优先于 24 条候选上限导出 510px `-poster.jpg`（且屏蔽已移出与隐藏 NSFW 条目），并将 `exportPosterCovers` 严格收口为纯本地缓存导出（先用已缓存封面即时发版，仅当已安装「继续看」小组件时再以有界总预算异步预取升清），经 `referencedCoverFiles()` 统一保活与清理孤立文件；在 `writeOptimisticPendingOverlay` 与 `MarkEpisodeWatchedIntent` 同步重载 `WidgetShared.continueKind`；将 `idleGlassCircle` 与 `waitingCheckCircle` 的 `.glassEffect(.regular, in: .circle)` 拆入 `.background` 保留显式前景半透明底与 `1.8pt` 白描边；同步补齐单测与 `tools/guards/check_widgets.py` W13/W14/W15 门禁
> - Seen 1×（2026-12-02）

> **（注：本条原关于 `Toggle(isOn:intent:)` 与自定义 `ToggleStyle` 的要求已由下条实测结论取代；保留立即提交与无阻塞快照链路规则）`EpTapCoordinator` 对 `.widget` / `.notification` 来源必须跳过 1.5 秒连点防抖立即提交，且主 App 侧快照发布路径中全部封面导出（含缩略图与海报）与单条目目标解析均不得触发阻塞网络等待、全表 N+1 查询或在途冗余重建。** `EpTapCoordinator` 若对小组件与通知沿用 1.5 秒 `epCommitDelayNanos` 防抖、`exportCoverThumbnails` 在发布路径等待 3 秒网络拉图、`AiringReminderSource.resolveWatchedActionTarget` 扫描全部首页进度并执行 N+1 `episodesFetchedAt` 查询、以及 `watchStateStore.observeLocalChanges()` 在小组件在途勾选期间重复触发重建，会把端到端推进拖慢至 2–5 秒以上。
> - 出事：主屏「待看」与「继续看」小组件实测反馈点击勾选圈推进偏慢；链路审计检出 `EpTapCoordinator` 对 `.widget`/`.notification` 仍空等 1.5 秒防抖、`exportCoverThumbnails` 在快照发布主路径同步 `fetchImageWithTimeout`、单条目解析扫描全库与 N+1 查询，以及在途勾选触发冗余重建与双次 `WidgetCenter.getCurrentConfigurations`
> - 修好：在 `EpTapCoordinator` 新增 `ProgressOrigin.commitsImmediately` 令 `.widget`/`.notification` 跳过 1.5 秒防抖即时提交（保留应用内 1.5 秒连点合并）；为 `CacheDatabase` / `HomeRepository` 补齐批量 `episodesFetchedAt(subjectIds:)` 与单条目 `cachedEpisodes(subjectId:)` 快路径；令 `WidgetSnapshotCoordinator.exportCoverThumbnails` 严格仅读本地缓存（缺失缩略图走后台预算异步预取）、在途勾选跳过冗余中途重建并仅对交互 `kind` 强制重载；同步补齐单测与 `tools/guards/check_widgets.py` W17 门禁
> - Seen 1×（2026-12-02）

> **iOS 27+ 交互式小组件后台 `AppIntent` 严禁遵守 `LiveActivityIntent`（必须用纯 `AppIntent` 搭配 `allowedExecutionTargets = .main` 与 `supportedModes = .background`，仅在 iOS 26 回落独立 `LiveActivityIntent` 兼容类型），`perform()` 必须在申请 `beginBackgroundTask` 保护后于本地 SQLite 乐观写入与单次快照落盘完成时立即返回（严禁在 `perform()` 内同步等待远端 HTTP 往返、重复构建快照或向暂停中的 `chronod` 发起 `getCurrentConfigurations`），单向正片累加的小组件/通知快捷提交必须走零 `GET` 批量 `PATCH`（`ProgressOrchestrator.markForwardEpisodesWatched`），且本地逐集写入触发的放送提醒对账必须先过滤无关作品再按内容指纹差量更新系统通知中心。** `LiveActivityIntent` 会在编译期元数据注入 `com.apple.link.systemProtocol.SessionStarting`，令 `BackgroundShortcutRunner` 在 `perform()` 返回后硬等 3.000 秒 `SessionKit` 断言超时，期间 `chronod` 持续保持 `Reload state paused` 冻结组件；在 `perform()` 内同步等待远端请求与双次 `WidgetSnapshotBuilder.build` 会把交互阻塞拉长数秒；对长篇番（如 1350 集）直接走 `markWatchedUpTo` 的全分页 `fetchServerEpisodeWatchStates` 会在 `PATCH` 前先发 14 次 `GET` 请求；而 `SystemNotificationCoordinator` 丢弃 `changedSubjectIds` 并全量重投 12 条本地通知与临时 JPEG 附件会在每次乐观写与回包确认时触发 24 次无谓 `UNUserNotificationCenter.add` IPC。
> - 出事：iOS 27.2 模拟器实测点击主屏「待看」小组件名侦探柯南（1350 集）勾选圈，端到端耗时 `8.94s`：包含 `3.000s` `SessionKit` 超时冻结、`3.19s` `perform()` 阻塞、`1.002s` 14 路并发 `GET` 风暴、24 次无谓本地通知重投及双次主线程快照重建
> - 修好：将 `MarkEpisodeWatchedIntent` 拆分为 `@available(iOS 27.0, *)` 纯 `AppIntent`（零 `SessionStarting`、`allowedExecutionTargets = .main`）与 iOS 26 专用 `MarkEpisodeWatchedLegacyIntent: AppIntent, LiveActivityIntent`；在 `EpTapCoordinator` 新增 `advanceResolvedOptimistically` 与零 `GET` 批量 `PATCH` 快路径 `ProgressOrchestrator.markForwardEpisodesWatched`（失败单 `PATCH` 同步本地零 `GET` 回滚）；新增 `WidgetMarkWatchedExecutor` 在 `beginBackgroundTask` 保护下仅等本地乐观写与单次后台构建 + `applyingCoverFiles` 落盘即返回、后台结案处理成功/失败回滚/超时/到期/换号隔离；在 `SystemNotificationCoordinator` 接入 `airingWatchChangeAffectsFollowed` 短路与 `diffAiringScheduledNotifications` 差量重投；补齐零 `Task.sleep` 回归单测并升级 `tools/guards/check_widgets.py` W7/W15/W16/W17/W18 门禁
> - Seen 1×（2026-12-02）

> **桌面小组件内严禁使用 `Toggle(isOn:intent:)` 或任何自定义 `ToggleStyle`（必须统一使用 `Button(intent:)` 搭配 `.buttonStyle(.plain)`、`.allowsHitTesting(!isPending)` 与 `.invalidatableContent()`），且小组件勾选按钮扩大触控热区时严禁把 `.frame(width: hitWidth/hitSide, height: ...)` 写在 `Button`/`Link` 标签内部（必须在外层固定热区容器并在标签内用对称 `.padding(...)` + `.contentShape(Rectangle())` 居中包裹圆形图标）。** iOS 27.2 `WidgetRenderer_Default` 对归档后带视觉双态差异的 `Toggle(isOn:intent:)`（包括任何自定义 `ToggleStyle` 以及 `.toggleStyle(.button)` + `.buttonStyle(.borderless)`，即使删光 `.id`/`.transition`/`.invalidatableContent()`/`.contentTransition` 亦然）存在渲染管线冻结缺陷：首次点击后圆圈不会切换为已勾态（只压暗空心环），且该小组件实例的屏幕像素会在后续所有时间线重载中永久滞后 1 帧冻结，直到下一次触摸命中该窗口才补放上一帧（同屏未点击的兄弟小组件则即时更新），同时还会生成嵌套 `Switch -> 无标签 Button` 无障碍树；而把扩大热区的 `.frame(width: hitWidth, height: hitHeight, alignment: .leading)` 写在归档 `Button`/`Link` 标签内部会让无障碍与视觉锚框坍缩至左上角（偏离行中心 10pt）。改用 `Button(intent:)` + `.buttonStyle(.plain)` + `.invalidatableContent()`（与系统原生交互小组件归档路径一致）彻底规避 `toggleState` 状态附件图，在 ~0.3s 端到端乐观重载下连点零冻结且无障碍树保持单层 `Button`；对称 `.padding(...)` + `.contentShape(Rectangle())` 同时令无障碍锚框与圆形图标精确居中并保留完整 `30×42pt` / `44×44pt` 热区。
> - 出事：iOS 27.2 模拟器实测主屏「待看」大/小组件与「继续看」小组件：点击勾选圈后 `snapshot.json`、`.chrono-timeline`、无障碍树与未点击的兄弟小组件均在 `0.57s–1.18s` 内更新至下一集，唯独被点击的小组件实例像素永久卡在上一集（35 秒至 2 分钟后仍不动），再点一次才在 195ms 时补播上一次的过渡并再度滞后 1 帧；6 组真机级模拟器对照实验定位元凶为 `Toggle(isOn:intent:)` 视觉双态 `ToggleStyle`，同时检出 `ToWatchCheckControl` 内层 `.frame` 令按钮无障碍框顶对齐偏移 10pt
> - 修好：将 `ToWatchCheckControl` 与 `ContinueWatchingCheckControl` 全面迁回 `Button(intent:)`（保留 iOS 27+ `MarkEpisodeWatchedIntent` 与 iOS 26 `MarkEpisodeWatchedLegacyIntent` 双分支）+ `.buttonStyle(.plain)` + `.allowsHitTesting(!isPending)` + `.invalidatableContent()`，删除 `ToWatchCheckToggleStyle`、`ContinueWatchingCheckToggleStyle` 与失效的 `WidgetCheckControlIdentity`；在 `WidgetLayoutMetrics` 新增 `checkVerticalPadding(compact:)` / `checkTrailingPadding`，统一用 `paddedHitTarget`（`.padding(...)` + `.contentShape(Rectangle())`）对齐 W1 与 W3 全部按钮及登录过期链接热区；更新 `WidgetPresentationTests` 与 `tools/guards/check_widgets.py` W16 门禁永久禁止 `ChogumiWidgets/` 内出现 `Toggle(isOn:intent:)`、自定义 `ToggleStyle` 及按钮标签内 `.frame(width: hitWidth/hitSide, ...)`
> - Seen 1×（2026-12-02）

> **纯原生 iOS 26/27 无法独立完成 `bgm.tv` 的 ECH 直连（必须采用嵌入式纯标准库 Go 核心 + 进程内 C-ABI `XCFramework`），应用内代理必须使用原生 fail-closed `Network.ProxyConfiguration`（`allowFailover = false`）与仅设备钥匙串凭据（零 `UserDefaults` / JSON 明文密码与零明文文件回退），且整个网络路由层必须维持单向解耦包 `ChogumiNetRoute`（严禁 `ChogumiKit` 反向依赖、严禁链接 `ChogumiWidgetsExtension`，并通过 `CHOGUMI_NETROUTE_SWIFT_FLAGS` 按分发渠道编译期门控）。** 实测确认两大原生硬阻断：其一，`bgm.tv` / `api.bgm.tv` / `next.bgm.tv` / `lain.bgm.tv` 的 HTTPS/TYPE65 DNS 记录均未发布 `ech=` 参数，即便配置 DoH，`URLSession` 也拿不到 ECH 配置而退回明文 SNI；其二，iPhoneOS 26/27 SDK 中 `sec_protocol_options_set_enable_encrypted_client_hello` / `get` 明确标为 `API_UNAVAILABLE(macos, ios, watchos, tvos)` 且 `Network.framework` 的 ECH 端点钩子属私有 SPI，无公开手段注入引导 `ECHConfigList`、捕获 `RetryConfigList` 或强制禁止明文回落。与此同时，若把 Go 核心直接耦入 `ChogumiKit` 或链接进 `ChogumiWidgetsExtension`，既会破坏核心层边界，也会给 30 MB 内存上限的 WidgetKit 扩展引入无谓运行时压力；而代理层若放开 `allowFailover = true` 或将账号密码落入 JSON/`UserDefaults`/明文回退文件，就会在代理故障时静默泄露真实流量或暴露敏感凭据。
> - Done right：`feat/network-settings`（`fd290c0`、`4ab0b64`、`9b2074c`）以独立单向解耦包 `Packages/ChogumiNetRoute` 落地：Go 纯标准库 ECH 核心以 `c-archive` 打包为三切片 `ChogumiECHCore.xcframework` 并经进程内 C-ABI FFI（强制 `bgm.tv` / `*.bgm.tv` 白名单、`MinVersion: tls.VersionTLS13`、`EncryptedClientHelloConfigList`、零 `InsecureSkipVerify: true`）规避 iOS 挂起回收 `127.0.0.1` 监听端口问题；应用内代理经 `ProxyConfigurationBuilder` 显式锁死 `allowFailover = false`、`KeychainProxyCredentialStore` 严格锁定 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` 零明文回退；`Chogumi.xcodeproj` 仅将 `ChogumiNetRoute` 链接至主 `Chogumi` 目标并对 `ChogumiWidgetsExtension` 保持零引用；通过 `Config/Base.xcconfig` 的 `CHOGUMI_NETROUTE_SWIFT_FLAGS`（`CHOGUMI_DISABLE_DIRECT_ECH` / `CHOGUMI_DISABLE_NETWORK_ROUTING`）门控 `NetworkRouteCapabilities`、`DirectECHEngine` 与 `SettingsAboutView` 的 Go Standard Library `BSD-3-Clause` 署名；全部边界由 `tools/guards/check_netroute.py`（NR1–NR9）及 `test_check_netroute.py` 永久锁定
> - Seen 1×（2026-12-02）

> **统一转场体系中的跨模块几何对齐、缓存预算、实例级源 ID 与手势轴隔离必须由单源策略与静态门禁锁死，不得在业务页散落硬编码：**
> 1. `SubjectPoster` 的 `Color.clear.overlay` 必须显式透传 `alignment: alignment`，否则顶对齐沉浸头图（`alignment: .top`）仍被居中裁切，在图片查看器英雄缩放与原位接棒间产生约 17pt 纵向跳变；自定义 UIKit 图片查看器关闭动画必须拆分为承接 2D 松手初速的中心位移 `UIViewPropertyAnimator` 与零初速的几何/圆角/遮罩伴随动画，并用拥有者令牌隔离源图隐藏、保存还原 VoiceOver 焦点；
> 2. `DecodedImageMemoryCache` 必须设置单条内存预算上限（`maxEntryBytes`）并在 `CachedImageLoadCoordinator` 为临时磁盘/内存占位解码施加像素上限（`800px`），否则列表冷启动回退命中磁盘 4K 原图（如 `2912×4096 ≈ 47.7 MB`）作临时占位时，单张图就会把整个 48 MB 全局解码缓存全部挤空，令首页点击海报缩放进入 `SubjectDetailScreen` 的首帧 600ms 持续显示纯暗空框；
> 3. 同栈嵌套压栈的推入页（如 `SubjectDetailScreen -> SubjectDetailScreen`、`MonoScreen -> MonoScreen`）必须使用每实例随机 `zoomInstanceToken` 构造 `surface` 隔离 `.chogumiTabZoomSource` ID，个人主页 `CareerPortraitMonolithView` 缩放源必须绑定不可变 `userKey`（严禁绑定异步水合后可能变化的 `model.effectiveUsername`）；`ScrollView` 内部切换高矮悬殊的 `list <-> grid` 严禁对整段文档施加 `.scale(..., anchor: .top)`（深滚 10,000pt 时 `0.015` 缩放会产生 150pt 跳动，必须改用纯 `.opacity` 过渡）；
> 4. SwiftUI 的 `.simultaneousGesture(DragGesture)` 既不能在识别前按方向放行系统 `.navigationTransition(.zoom)` 下拉手势，也无法在左边缘返回拖曳成立时取消底层卡片点击（`LongPressGesture.sequenced(before: DragGesture(minimumDistance: 0))` 同样会在 0.22s 后锁死触点阻断下拉与横滑）：凡需与系统缩放下拉、滚动容器或底层按钮精确互斥的手势，必须经 `UIGestureRecognizerRepresentable` 桥接原生 UIKit 识别器——`CareerStoryScreen` 以方向门控 `CareerStoryPanGesture`（`gestureRecognizerShouldBegin` 在系统缩放下滑生效时对纵向拖曳立即返回 `false`）配合 `cancelsTouchesInView = false` 且允许共存、位移超 18pt 自动取消的 `CareerStoryHoldGesture`，`SearchOverlayShellView` 以 `SearchEdgeBackSwipeGesture`（`cancelsTouchesInView = true` + 窗口坐标系位移 + 拖曳期 `.allowsHitTesting(false)`）根治边缘返回误触底层海报跳转。
> - 出事：#72 实机模拟器录屏抽帧检出作品详情头图英雄转场顶部双影与 17pt 纵向跳变；#73 实机模拟器录屏抽帧检出首页点按作品海报缩放展开前 5 帧顶半屏纯暗空白，追踪日志定位 `DecodedImageMemoryCache` 被单张 47.7 MB 4K 磁盘占位原图挤空至仅剩 14 条底部头像；#74 冷眼审查检出可变 `effectiveUsername` 缩放源、`ProgressScreen` 滚距放大跳变与 `IndexScreen` 拖拽落位期间 `editMode` 弹跳，随后的实机模拟器录屏抽帧进一步检出 SwiftUI `DragGesture` / `LongPressGesture.sequenced(before: DragGesture)` 阻断 `CareerStoryScreen` 系统缩放下拉归位，以及 `SearchOverlayShellView` 左边缘返回误触发首列海报点击推入详情
> - 修好：#71–#74 全部转场收束于 `TransitionPolicy.swift` 与 `tools/guards/check_transitions.py`（T1–T7）/`check_career_story.py`；修复 `SubjectPoster.swift` `.overlay(alignment: alignment)` 与双 `UIViewPropertyAnimator` 归位；在 `CachedAsyncImage.swift` 补齐 `maxEntryBytes` 与 `800px` 占位降采样上限及 `firstAnySizeImage` 跨尺寸回退；补齐 `zoomInstanceToken`、不可变 `userKey`、UIKit 桥接 `CareerStoryPanGesture` / `CareerStoryHoldGesture` / `SearchEdgeBackSwipeGesture`、共享 `ChogumiTransitionPolicy.modeSwitchTransition` / `inPlaceFadeTransition`、交互式 `.progressiveDefocus(progress:)` 与 `IndexScreen` `isReorderSessionActive`
> - Done right：#71、#72、#73、#74 均结合 `xcodebuild` 签名模拟器录屏 + `ffmpeg` 动效窗口 4×2 抽帧拼图验收，逐帧核实零跳变、零黑闪、零双影、零误触与零新增 SwiftUI 运行时告警
> - Seen 1×（2026-12-02）

> **跨页面推入、全站搜索浮层、页内模式保活与生涯画布动效必须贴合 iOS 26 原生几何与渲染边界，严禁把不同几何语义硬塞进同一转场原语：**
> 1. **筛选浏览下钻与全站搜索浮层严格二分，作品与人物详情统一走原生 120Hz `NavigationStack` 压栈：** 将探索页筛选/新番/排行/模块「全部」/分类磁贴与作品标签塞进顶层 `SearchOverlayShellView` 会因移除底部输入坞引发 `safeAreaInset` 跳变并在点击结果后直接清空整层搜索上下文；而对全幅出血头图 `SubjectDetailScreen` 或圆形肖像 `MonoScreen` 强挂 `.navigationTransition(.zoom)`，会在返回收束至 `3:4` 列表小卡或迷你圆头像时产生整屏宽高比裁切变形与回弹跳动。唯留底栏右侧搜索钮唤起 `SearchOverlayShellView`，其余带条件浏览入口一律经 `AppRouter.openBrowseSearch` 推入 `.searchBrowse`，作品与人物详情一律走原生压栈配 `SubjectCoverHintCache` / `MonoPortraitHintCache` 首帧直出；锚定 `.sheet` 触发器（如 `SubjectBottomThumbDockView`）在面板写操作改写状态时必须保持单一无条件 `Button` 根视图稳定挂载，防止条件分支切换销毁反向缩放源锚点。
> 2. **全站搜索散焦必须保持 `1:1` 零缩放、半透明空闲衬底与单层 `GlassEffectContainer(spacing: 28)` 首帧后展开：** 对全屏主壳施加 `< 1.0` 的 `defocusTargetScale` 会令四周向机身黑边内缩并在关闭时弹跳，搜索空闲态铺满不透明 `ChogumiColors.canvas` 或隐藏底层 `UITabBar` 会彻底遮死背后的渐进散焦，而把输入胶囊与右侧圆钮拆在不同玻璃容器或在首帧挂载瞬间同步切换状态则会让 iOS 26 `GlassEffectContainer` 跳过自右向左的液态玻璃生长动画。
> 3. **页内视图/整理模式与状态切签必须保活底层滚动舞台并消除条件重排：** `if/else` 卸载底层浏览树或套用 `0.985` 缩放 `modeSwitchTransition` 会在退出整理/切回单日时触发整页骨架重挂载、滚动复位与边缘缩放闪跳，`CalendarScreen` 顶部七日条做纵向滑入滑出裁剪会挤压下方排期视口，`IndexScreen` 拆分两棵 `List` 会在吸顶与常规位置切换时重建 `ChogumiBinarySlidingSwitch` `@Namespace` 打断滑块，`UserCollectionsScreen` 每次切签把 `ownLoad` 置回 `.pending` 或仅在选中态插入计数文字则会带来空白闪跳与邻近标签横向挤压。
> 4. **`CareerStoryScreen` 横向切章严禁用 3D `PerspectiveTransform`、动态 `.brightness` 或 `TimelineView` 内 `.onChange(of: date)`：** `m34` 立方体透视投影在暗底全屏卡上会产生明显梯形夹扁与中缝裂口，拖拽期 `.brightness` 会迫使整章退回离屏 Metal 纹理合成掉帧，而在 `TimelineView(.animation)` 闭包内用 `.onChange(of: date)` 二次写回 `@State` 进度则会触发 `UpdateCoalescingCollection` 单帧双遍求值抖动，必须改为预热三槽 `ParallaxTransition` 平面视差与单遍锚点时钟纯算进度。
> - 出事：真机全面走查逐项暴露：探索页筛选与标签下钻共用搜索浮层导致返回栈丢失与顶底跳变；`SubjectDetailScreen` / `MonoScreen` `.zoom` 返回时出现封面宽高比变形弹跳、`SubjectBottomThumbDockView` 收藏提交后因 `if/else` 分支切换丢失关闭锚点；全站搜索 `0.985` 缩放露出机身黑边、不透明底色遮死散焦、搜索胶囊无自右向左液态生长；`CalendarScreen` / `ExploreScreen` / `SubjectStatsScreen` / `IndexScreen` 切模式闪骨架或断滑块、`UserCollectionsScreen` 切五态闪空且计数伸缩挤动邻签；`CareerStoryScreen` 3D 立方体翻页梯形夹扁掉帧并伴随 `TimelineView` 双遍更新告警；冷眼复核进一步检出未完成全量同步时首页/每日放送顺带写入的零星 SQLite 收藏行会污染 `ownPartitionMemo` 覆盖真实计数，以及 `.pushedBrowse` 无搜索栏模式下筛选面板若暴露「全部」空类别会掉入无输入框空闲页死胡同并复活过期 `initialTitle`
> - 修好：新增 `.searchBrowse` 与 `AppRouter.openBrowseSearch` 收束探索页全部 4 类浏览入口与标签下钻（限制 `.pushedBrowse` 仅可选具体内容域并动态回落 `defaultPinnedShelfTitle`，`check_explore.py` 禁 `ExploreScreen` 调 `router.openSearch(` 并强制要求 `router.openBrowseSearch(`）；退役 `chogumiTabZoomSource`、`chogumiZoomDestination`、`ChogumiZoomRoutePolicy` 与 `.coverExpand` 死代码（`check_transitions.py` T8 永久封禁），固定 `SubjectBottomThumbDockView` 单一 `Button` 根视图与 5 处兄弟按钮触发 `.sheet` 锚定缩放；将 `MainShellView.defocusTargetScale` 锁为 `1.0`（`check_transitions.py` T10 封禁 `< 1.0`）、保留底层 `UITabBar`、半透明化搜索空闲底色并在 `GlassEffectContainer(spacing: 28)` 内以 `Task.yield()` + `glassExpandSpring` 驱动 `48pt` 等高胶囊自右向左展开；`CalendarScreen`（禁 `CalendarDayStripSlideEffect`，由 `check_shared_primitives.py` 锁定）、`ExploreScreen`、`SubjectStatsScreen`、`ProgressScreen` 与 `IndexScreen` 全面改为保活舞台 + `inPlaceFadeTransition`（`check_transitions.py` T9 全仓禁 `modeSwitchTransition`），`UserCollectionsScreen` 补齐经 `CollectionStore.hasSyncedUserCollections` / `confirmedOwnPartitions` 门控的 `ownPartitionMemo`（由 `check_profile_suite.py` 锁定）、常驻 `count > 0` 计数与统一 `ChogumiMotion.indicatorSpring`；`CareerStoryScreen` 落地三槽预热 `ParallaxTransition`、反向快拨取消阈值、`scenePhase` 挂起与单遍锚点时钟（`check_career_story.py` 禁 `.rotation3DEffect(`、`.brightness(` 与 `.onChange(of: date)`）
> - Seen 1×（2026-12-03）

> **离散卡片推入缩放、SwiftUI `Button` 手势遮罩、`GlassEffectContainer` 融合距离、滤镜后安全区出血与行内搜索底栏交接必须严守视图修饰链与几何阈值：**
> 1. **离散竖版卡片零耦合推入缩放与 `Button` 外侧挂载铁律：** 返回挤压弹跳的真因是把 `.navigationTransition(.zoom)` 挂在裸 `1:1` 圆头像（`r = size / 2`）或 `<= 48pt` 行内小图上，而非离散竖版海报卡本身；恢复卡片连续展开时严禁向 `AppRouteDestination` 或 `*NavigationActions` 注入 UI 载荷，须经同栈 `@Namespace`、按栈深隔离的 `DestinationPushZoomHost`、零干扰 UIKit `TouchDownRecognizer`（`cancelsTouchesInView = false`、`delaysTouchesBegan = false`、`delaysTouchesEnded = false`、`touchesBegan` 记录后立即置 `state = .failed`）与 `ChogumiPushZoomRegistry` 瞬态配对整张离散矩形卡或 `ChogumiPersonGridItem` 外层 `VStack`（连续曲率 `RoundedRectangle` + 实体背景）；同时 `.chogumiCardZoomSource` 必须严格挂在 `Button` 外侧（`.buttonStyle` / `.accessibilityLabel` 之后）且位于 `.subjectCollectionContextMenu` 之前——若放进 `Button` 标签闭包内部，SwiftUI `Button` 的 `GestureMask.gesture` 会遮蔽子视图 `UIGestureRecognizerRepresentable` 导致点击漏记 `lastTouchDown`，并误把 `ChogumiTactileKeyButtonStyle` 的 `0.97x` 按压缩帧捕获进过渡源。
> 2. **`GlassEffectContainer(spacing:)` 融合阈值必须严格小于静息间距：** `spacing` 是 iOS 26 液态玻璃 SDF 形状融合距离上限而非布局间距；当 `HStack(spacing: 12)` 静息间距为 `12pt` 时，设 `spacing: 28`（`12 < 28`）会让左侧输入胶囊与右侧 `48pt` 关闭圆钮在静息态永久黏连出细颈玻璃桥；将 `dockGlassMergeSpacing` 校准为 `ChogumiSpacing.xs`（`8pt < 12pt`，留 `4pt` 余量抵消 `@3x` 舍入与 `.interactive()` 微胀），即可在 `0..8pt` 开闭形变期顺滑融合生长、落定于 `12pt` 时干净分离，并配齐 `ChogumiMotion.exit` 对称收缩归位。
> 3. **全屏模糊滤镜（`.progressiveDefocus`）之后必须再次声明 `.ignoresSafeArea()`：** 即便内层容器已忽略安全区，外层 `.blur(..., opaque: true)` 仍默认按当前视图安全区裁剪滤镜纹理，在 `SearchOverlayShellView` 半透明空闲衬底下会把 `y = 0..safeAreaTop`（状态栏与灵动岛）裁出整条暖白 `#F7F6F3` 水平断层带；必须在 `.progressiveDefocus(...)` 后紧接 `.ignoresSafeArea()` 使散焦纹理完整出血至物理 `y = 0`。
> 4. **与 `UITabBar` 互斥的行内底部搜索坞必须同步交接底栏并禁用全宽滚动边缘帘幕：** 在 `ProgressScreen` 使用 `.safeAreaBar(edge: .bottom)` 挂载行内搜索坞会生成通栏模糊帘幕，而异步显隐 `UITabBar` 与卸载过渡叠加会让搜索框退场时随 `safeAreaInsets.bottom` 恢复向上弹跳 `49pt`；须在激活/关闭行内搜索时同步调用 `setTabBarHidden(_, animated: false)`，改用 `.safeAreaInset(edge: .bottom, spacing: 0)` + `retractsBeforeDismiss: true` + `.transition(.asymmetric(insertion: .opacity, removal: .identity))`，并在全状态滚动视图声明 `.scrollEdgeEffectHidden(router.isProgressSearchActive, for: .bottom)`。
> 5. **同步零毫秒缓存切签仍须绑定复合舞台键（`PartitionStageKey`）驱动交叉淡变与滚距隔离，并同步清查全仓漏挂原语：** `ownPartitionMemo` 消除异步加载空白后，若 `domainContent` 未包裹带 `.id(stageKey)` + `inPlaceFadeTransition` + `ChogumiMotion.stageCrossfade` 的 `ZStack`，五态与七域切换会退化为硬切且跨分区串用深滚偏移；须连带补齐兄弟分段舞台淡变、评分胶囊进入 `SubjectStatsScreen` 的单次柱图生长（状态提升至 `LazyVStack` 之上）、`BlogScreen` / `EpisodeDiscussionScreen` 28pt 滚动标题收纳以及全部可见按钮/卡片触发 `.sheet` 的锚定过渡。
> - 出事：#75 真机复测暴露 5 项退化（作品与角色详情丢失卡片连续展开、全站与进度搜索输入后底部液态玻璃胶囊与关闭钮黏连、打开全站搜索顶部状态栏与灵动岛出现 `#F7F6F3` 白带、进度行内搜索开闭底栏闪跳与模糊帘幕、「我的收藏」五态与多域切换缺失淡入淡出），全仓连带审计检出多处已定义但漏挂的 `TransitionPolicy` 锚定弹层、28pt 顶栏收纳与分段舞台淡变，且 `swarm/nav-zoom` 初版审阅（`50bfce1`）检出 3 处 `.chogumiCardZoomSource` 误置于 `Button` 标签内部被 `GestureMask.gesture` 屏蔽手势
> - 修好：接入零耦合 `ChogumiPushZoomRegistry` + `TouchDownRecognizer` + `Button` 外侧 `.chogumiCardZoomSource` / `.chogumiPushZoomDestination`（T5/T8 门禁）；将 `dockGlassMergeSpacing` 锁为 `ChogumiSpacing.xs`（`8pt < 12pt`）并补齐双向收缩、`ProgressScreen` 同步 `UITabBar` 交接与 `.safeAreaInset` + `.scrollEdgeEffectHidden`（`check_progress_and_search.py` 门禁）；在 `MainShellView` `.progressiveDefocus` 后追加 `.ignoresSafeArea()`（T10 门禁）；为 `UserCollectionsScreen`（`PartitionStageKey`、`check_profile_suite.py` 门禁）及 8 处兄弟切签舞台统一接入 `inPlaceFadeTransition` + `ChogumiMotion.stageCrossfade`，补齐 `SubjectStatsScreen` 单次入场生长、`BlogScreen` / `EpisodeDiscussionScreen` `.chogumiScrollTuckTitle`（`check_reader_suite.py` 门禁）与漏挂锚定 `.sheet`
> - Seen 1×（2026-12-03）

> **卡片 `.navigationTransition(.zoom)` 返回根页时严禁在转场起步帧同步调用 `UITabBarController.setTabBarHidden(false, animated: true)`，且取消型边缘返回（`!tc.isInteractive && tc.isCancelled`）收尾期必须阻断串点、允许拖拽提前落定并退回自适应顶栏色系。** iOS 26/27 `_UIZoomTransition` 依赖 `CAMatchMoveAnimation` 将悬浮封面传送层锚定在目标 `UIScrollView` 槽位上；若在 `paths[tab]` 刚变为空数组时立刻执行带动画的 `setTabBarHidden(false, animated: true)`，`UITabBarController` 并发触发布局与底部安全区动画会撕裂该锚定关系，导致返回后立即下滑时封面脱离槽位悬停在其他卡片之上。同时，边缘返回中途松手取消后系统存在约 `1.16s` 的非交互取消收尾期，期间须遮蔽旧详情浮层误触、在纵向起滚前提前结算转场并解除强制暗色顶栏。
> - 出事：真机录屏检出从 `SubjectDetailScreen` 返回根页后立即滑动列表时封面脱离卡片槽位跟随滚偏，以及边缘返回取消后 1 秒内点邻卡串回旧详情页弹层、顶栏分段波轮短暂变暗
> - 修好：新增 `ChogumiNavigationTransitionInspector.activeTransitionCoordinator(in:)` 并在 `NativeTabBarController` 中将 `setTabBarHidden(false, ...)` 推迟至缩放返回 `transitionCoordinator` 完成后执行；补齐 `NavigationDismissHitShieldView`、`CancelledPushDragSettleRecognizer` 与 `ChogumiPushZoomPopPolicy.resolvedDetailNavigationBarColorScheme`，由 `TransitionPolicyTests` 与 `check_transitions.py` T7/T8 门禁锁定
> - Seen 1×（2026-12-04）

> **社区新建写操作必须全量接入可见 Cloudflare Turnstile 验证（共享回复坞验证绑定设为必选非可选，嵌套弹层统一收口为单一 `.sheet(item:)`），且楼层内子级贴贴长按必须经 UIKit 触摸视图与父楼层 `UILongPressGestureRecognizer` 显式互斥。** 将 `ChogumiReplyThumbDock` 的 `isTurnstilePresented` 设为可选默认值 `nil` 会让新增业务页静默漏接验证弹窗并裸传空令牌 `turnstileToken: ""`；在同一撰写弹层内把目标圈子选择器与验证弹窗分别挂在内外两层 `.sheet(isPresented:)` 上则会触发祖先/后代弹层冲突导致内层验证框无法弹出；而楼层根视图挂载了 `shouldRecognizeSimultaneouslyWith = true` 的 `CommentFloorLongPressGesture`，若贴贴胶囊或投票项不通过自定义触摸视图拦截并由楼层手势委托在 `gestureRecognizer(_:shouldReceive:)` 中跳过，长按查看贴贴名单时就会同时误触楼层举报/屏蔽气泡并与底部抽屉冲突。
> - 出事：真机反馈话题、日志、目录、章节与人物页回复及圈子发帖无法弹出 Cloudflare 验证框（5 处漏接 `TurnstileChallengeSheet` 裸传 `""`、`GroupTopicComposerSheet` 双层 `.sheet(isPresented:)` 冲突、`TurnstileChallengeSheet` 每次求值重建 `WKWebsiteDataStore` 且下滑关闭漏调 `onCancel`），同时全端缺少长按贴贴查看人员抽屉（仅 `CommentFloorView` 残留未接通的局部占位视图且与楼层长按手势冲突）
> - 修好：将 `ChogumiReplyThumbDock` 的 Turnstile 绑定与回调改为必选参数，补齐全部 8 类新建社区写入口（话题/日志/目录/章节/人物回复、时间线吐槽与回复、小组发新帖）的可见 `TurnstileChallengeSheet`（锁死 `#widget` `300×65px` 最小尺寸、仅在 `makeUIView` 创建一次 `WKWebsiteDataStore`、`.onDisappear` 幂等兜底取消，并将 `GroupTopicComposerSheet` 收束为单一 `.sheet(item: activeNestedModal)`）；复用安卓状态机落地共享 `ReactionUsersPresentation` + `ReactionUsersSheet`（表情筛选胶囊、「我」置顶圆形头像网格、点击跳转用户主页、计数清零自动收起）与 `ChogumiLongPressInterceptingTouchView` 手势隔离，覆盖全部 7 类评论/时间线场景及 `ReactionPoll` 投票项，并由 `check_composer_and_typography.py` 与 `check_reader_suite.py` 静态门禁及 `ReactionUsersPresentationTests` 锁定
> - Seen 1×（2026-12-04）

> **iOS 26/27 原生分段选择器 `Picker(.segmented)` 与 `Toggle` 的 `Binding.set` 必须在 `@MainActor` 当前调用栈同步写入乐观状态（严禁把状态变更延迟到 `Task { await ... }` 后再反映回 `Binding.get`），且长按贴贴唤起的名单抽屉应锚定触发芯片做连续缩放过渡。** iOS 26/27 `UISegmentedControl` 采用 `_UILiquidLensView` 液态玻璃折射滑块：用户点击新分段松手瞬间，SwiftUI 调用 `Binding.set` 后会立即同帧重读 `Binding.get`；若 `set` 只启动异步 `Task` 写盘而未同步更新内存态，`Binding.get` 仍返回旧分段，SwiftUI 会先把选中态强行掰回旧索引销毁玻璃透镜（表现约 100ms 灰底无滑块卡顿），待 2–4 帧后 actor 落盘发流再以代码跳往新索引，中途撕裂 `_UILiquidLensView` 折射纹理边界产生上下倒置的文字残影帧。将乐观快照在当前主线程调用栈同步落位并串行化后台持久化（挂起期间屏蔽旧快照回灌、失败自动回滚已确认快照），即可在不改动原生控件样式的前提下一次性修复全端设置项分段选择器与开关的果冻滑动与按压跟手性；同时将 `ReactionUsersSheet` 接入 `.chogumiZoomSource` + `.chogumiAnchoredSheetTransition`（锁定初始点击芯片锚点跨页内筛选不漂移，计数清零时自动回退系统默认收起），使贴贴人员抽屉与作品详情「资料 / 收藏成员」保持同一套空间连续性。
> - 出事：真机录屏抽帧检出设置页「首页与进度 / 外观与排版」等偏好分段按钮按压松手卡顿约 100ms，并在滑块到达新分段前闪出 2 帧上下倒置折射残影文字（而同为原生 `.segmented`、绑定同步 `@Observable` 状态的「网络」代理类型分段则完全顺滑无残影）；同时长按贴贴抽屉仅做默认底滑，未与触发胶囊建立空间锚定
> - 修好：新增 `@MainActor PreferencesMutationCoordinator` 并为 `AppContainer` 补齐同步乐观 `select*` 接口与在途流屏蔽（覆盖 `SettingsHomeProgressView`、`SettingsAppearanceView`、`SettingsRatingsCommunityView`、`SettingsNotificationsView`、`ContentSettingsViewModel` 与 `BlogViewModel`），由 `PreferencesThemePresetTests` 与 `check_settings_suite.py` / `check_reader_suite.py` 门禁禁止 UI `Binding` 内再写 `Task { await container.update... }`；为 `ReactionUsersSheet` 补齐 `ReactionUsersZoomAnchor`、`.chogumiZoomSource`、`.chogumiAnchoredSheetTransition` 与 `ChogumiMotion.indicatorSpring` 表情筛选滑块，由 `ReactionUsersPresentationTests` 锁定
> - Seen 1×（2026-12-04）

> **统一 BBCode 编辑器 `ChogumiComposerSheet` 必须经 `.chogumiComposerSheetPresentation()` 锁定 `.large` 档位，且表情面板槽位必须按实时软件键盘重叠量动态消长（`visibleSlotHeight = max(0, panelHeight - liveKeyboardOverlap)`），防止收起键盘切表情时弹层坍缩回半屏或过渡期双倍高度挤压正文框。** 当 `.sheet` 声明无 `selection` 的 `.presentationDetents([.medium, .large])` 时，系统默认停在 `.medium` 半屏档位，仅在输入框聚焦呼出键盘时被临时顶到全高；一旦点击表情或预览收起键盘（`focusedField = nil`），`UISheetPresentationController` 会立刻把弹层缩回约 `490pt` 的 `.medium` 半屏，同时若直接插入全高表情面板而未扣除尚未退尽的键盘重叠安全区与底部主屏指示条安全区，过渡期会出现「退场键盘 + 表情面板」双倍高度叠加、落定后也会把上方 `TextEditor` 彻底挤成 `0pt` 消失。全部撰写与回复入口统一锁定 `.large` 并以实时键盘重叠量互补裁剪表情槽位，即可保持工具栏与正文框全程等高零抖动。
> - 出事：真机录屏检出帖子内回复他人时点击工具栏表情按钮，系统键盘落下瞬间回复面板坍缩至半屏且表情面板直接把上方正文编辑区挤没；连带清查发现全端 5 处 `ChogumiComposerSheet` 调用点均写了 `.presentationDetents([.medium, .large])`，且圈子「动态」频道右上角漏挂「我的帖子」入口
> - 修好：在 `SmileyPickerLayoutMetrics` 新增 `resolvedPanelHeight` 与 `visibleSlotHeight` 并在 `ChogumiComposerSheet` 接入无键盘参考舞台高度与实时键盘重叠互补槽位，新增 `.chogumiComposerSheetPresentation()` 统一收束全端 6 处 `ChogumiComposerSheet` 调用点的 `.large` 档位；在 `CircleScreen` 将右上角 `doc.plaintext`「我的帖子」扩展至全部三频道已登录态常驻，同步更新 `docs/design/ios-ui-system.md` 并由 `ReadingTypographyAndComposerTests`、`check_composer_and_typography.py` 与 `check_community_suite.py` 锁定
> - Seen 1×（2026-12-04）

> **并发可取消下载不仅要隔离 `.part` 轮次 `UUID`（`<file>.<attemptID>.part`），共享 `targetURL` 的删除、原子转正与目录清理还必须与轮次切换/取消在同一互斥锁（`withActiveAttempt`）内串行化；在途 `recheck` 合并循环必须保留错误回调直至最终轮落定，同步重开未水合候选（`!notesKnown`）须后台补拉说明，同步乐观偏好控件的 `Binding(get:set:)` 必须动态读取实时 `@Observable` 状态（严禁捕获按值传入的快照常量 `current` / `snapshot`）且协调器跨存储 `await` 读取有效偏好时必须在恢复回 `@MainActor` 之后再采样 `currentPreferencesProvider`，全屏模态临时抑制 `.sheet` 时 `Binding.set(false)` 严禁误清状态，且禁用 `.rounded` 字体或中点符号的静态门禁必须排除数值 `FloatingPoint.rounded()` 并经 `sources.py` 词法屏蔽注释与 `#if DEBUG`。** 多个下载轮次若共用固定 `<file>.part` 路径，或仅在删除/移动共享 `targetURL` 之前做独立的 `isCurrent` 检查而未与 `beginAttempt`/`cancelActive` 持同一互斥锁，旧后台线程在通过检查后一旦被系统线程调度器抢占并由新轮次率先落盘转正，恢复执行时就会误删新轮次已就绪的正式 `.ipa`；手动检查在途触发 `recheck` 时若提前清空或漏记 `pendingManualFailureHandler`，重查轮次遇到网络或网关错误就会静默吞掉用户显式发起的报错横幅；后台自动检查写下 `knownAvailableRelease` 后若说明拉取因回后台中断，`presentReleaseOffer` 仅做同步赋值而不补拉 `resolveReleaseNotes` 会永久展示无说明面板；即使 `Binding.set` 已调用 `container.select*` 同步写入乐观偏好，若 `Binding(get: { current }, ...)` 捕获了外层按值传入的旧快照常量，SwiftUI 在 `set` 后同帧立即重读同一 `Binding` 实例时仍会拿到旧值并把分段滑块掰回旧位；而在 `AppUpdates.readEffectivePreferences()` 中若在 `await preferencesRepository.snapshot()` 挂起之前提前捕获 `currentPreferencesProvider?()`，用户在存储读取挂起期间关闭预发布或自动检查开关的主线程同步变更就会在恢复后被挂起前的旧乐观快照覆盖；当登录流或生涯全屏将派生 `activeUpdateSheetStage` 临时置为 `nil` 时，UIKit 弹层收起触发的 `Binding.set(false)` 若不校验抑制条件会误调 `dismissOffer` / `closeDownload`；静态正则若直接拦截裸 `.rounded` 或裸扫未脱敏源码，会把百分比四舍五入 `Double.rounded()`、文档注释与 `#Preview` 夹具误判为违规。
> - 出事：应用内更新模块分波次复核与 PR #78 自动审查依次检出 `AppUpdates.performDownloadAttempt` 共用同名 `.part` 及转正前独立 `isCurrent` 检查存在取消重下误删竞态、在途 `recheck` 错误回调生命周期可丢失、`presentReleaseOffer` 未补拉 `notesKnown == false` 的说明、`SettingsUpdateView` 三处偏好绑定在 `get` 中捕获不可变 `current` 参数导致同帧重读返回旧值、`AppUpdates.readEffectivePreferences` 在 `await preferencesRepository.snapshot()` 前提前采样乐观快照覆盖挂起期开关变更、`MainShellView.appUpdateSheetBinding.set` 未过滤登录/生涯全屏抑制收起，以及 `check_app_update.py` 初版宽泛匹配 `.rounded` 误伤 `Double.rounded()` 且部分扫描未统一走 `sources.py` 词法屏蔽
> - 修好：将下载暂存路径改为 `<ipaFileName>.<attemptID>.part` 并引入 `DownloadAttemptGate.withActiveAttempt` 将共享目录清理、损坏目标移除与 `promoteStagedPackage` 转正同 `beginAttempt`/`cancelActive` 置于同一互斥临界区内，令 `pendingManualFailureHandler` 跨 `recheck` 持续保活至整轮手动检查落定后消费，为 `presentReleaseOffer` 补充 `0ms` 展开 + `!notesKnown` 异步按版本号回填（已关闭面板不复活），新增 `UpdateSettingsControlBindings.distinctBinding` 令 `SettingsUpdateView` 每次经实时闭包动态读取 `preferences.*` 并将 `readEffectivePreferences()` 的 `currentPreferencesProvider?()` 采样移至存储 `await` 恢复之后（均补齐先红后绿单测与 `check_app_update.py` AU4/AU6 门禁），在 `appUpdateSheetBinding.set` 守卫 `!isLoginPresentationRequested && activeCareerStoryContext == nil`；收紧 `check_app_update.py` 的 `ROUNDED_FONT_RE` 仅匹配字体设计语法并全量接入 `strip_debug_blocks` / `mask_swift` / `extract_string_literals` 与 `test_check_app_update.py` 回归单测
> - Seen 1×（2026-12-05）

> **可滚动视图内的自定义长按手势严禁无条件返回 `shouldRecognizeSimultaneouslyWith -> true`，必须避让右边缘滚动条抓手保护带（`28pt` 含横屏安全区与 RTL 适配）及 `_UIScrollViewScrollIndicator` 热区，并与 `UIScrollViewKnobLongPressGestureRecognizer` / `UIPanGestureRecognizer` 严格互斥、在滚动或 `contentOffset` 漂移 `> 2pt` 当帧取消。** 在超长列表（如数千楼帖子）中长按快拖右侧 `_UIScrollViewScrollIndicator` 时，手指物理位移不足 `10pt` 即可驱动视口滚动数十层楼，且 `UIScrollView` 内置两枚 `UIScrollViewKnobLongPressGestureRecognizer`（`0.1s` / `0.0s` 的 `UILongPressGestureRecognizer` 子类而非 `UIPanGestureRecognizer`）；若楼层或子控件全宽接收右边缘触点且无条件允许并发识别，系统滚动条快拖激活后自定义长按仍会继续计时并在 `0.45s` 误弹贴贴 `.popover`。
> - 出事：真机录屏检出在 2619 楼超长帖右侧按住系统滚动进度条快拖上下翻阅时，右边缘在 `0.45s` 误弹出楼层贴贴 `.popover`；连带清查发现 `ChogumiLongPressInterceptingTouchView` 与章节网格/横轨、统计及探索标题栏同样未避让右侧滚动条热区或未与滚动快拖手势互斥
> - 修好：在 `CommentFloorPresentation.swift` 统一收口 `ChogumiScrollSafeLongPressPolicy`、`ChogumiScrollSafeLongPressInspector`、`ChogumiScrollGuardedLongPressRecognizer` 与 `.chogumiScrollSafeLongPress`（避让右侧 `28pt` 保护带与 `_UIScrollViewScrollIndicator` 扩展热区、与 `Knob` / `Pan` / `Pinch` 互斥同时放行 `DelayedTouchesBegan`、`isDragging` / `isDecelerating` / `contentOffset` 漂移 `> 2pt` 当帧取消），全量接入 `ChogumiCommentFloorView`、`ChogumiLongPressInterceptingTouchView`、`SubjectEpisodesScreen`、`SubjectLuminousEpisodesRailView`、`SubjectStatsScreen` 与 `ExploreWorksShelfViews`，并由 `B32CommentFloorTests` 及 `check_shared_primitives.py` / `check_reader_suite.py` 静态门禁锁定
> - Seen 1×（2026-12-05）

> **锚定 `.sheet` 的带角标圆形工具栏钮必须采用单一无条件 `Button` 根视图、恒定 `.sharedBackgroundVisibility(.hidden)`，并将 `.chogumiZoomSource` 绑定在内层圆体上（位于右上角外溢角标 `.overlay` 之前），且带居中 `WheelCapsulePicker` 的导航栏必须维持左右单钮对称（筛选浏览页将「固定到探索页模块」收进筛选面板内）。** 把 `.chogumiSheetZoomSource` 挂在外层 `44×44pt` `ToolbarItem` 上会把探出右上角 `4pt` 的 `ChogumiCountBadge` 一并裁入 `0..44 × 0..44` 缩放门户并在 `.zoom` 收起全程削平角标，而在面板打开期间切换 `if/else` `Button` 分支或动态翻转 `.sharedBackgroundVisibility` 会销毁反向缩放锚点并残留 `_UIButtonBarButton` 暗圈；同时在 `440pt` 屏宽下右侧并排两枚 `44pt` `ToolbarItem` 会侵入 3 字「标注数」波轮（`194pt`）右侧 `9pt`，迫使 `UINavigationBar` 将 `.principal` 左推偏离中轴（窄屏更直接重叠）。
> - 出事：真机录屏检出搜索筛选浏览页关闭筛选面板过程中及归位后右上角数字角标被裁切遮挡，且顶栏居中排序 `WheelCapsulePicker` 明显向左偏移；连带清查发现 `PersonalSidebarView` 铃铛角标漏加内缩镂空描边、`ReplyThumbDockView` 折叠草稿圆点置于 `.chogumiZoomSource` 之内存在同源裁切
> - 修好：在 `CoverBadge.swift` 内缩描边态 `ChogumiCountBadge` 底色并提炼共享 `ChogumiBadgedOrbButton`（单一 `Button` 根、`.chogumiZoomSource` 仅包裹 `44×44pt` 圆体并置于右上角角标 `.overlay` 之前），连带修齐 `PersonalSidebarView` 与 `ReplyThumbDockView`；新增 `SearchPresentation.resolveExplorePinState` 将固定/移除探索页模块收纳进 `SearchFilterSheetView`，使 `SearchScreen` 恢复左右单钮对称布局（模拟器实测 `WheelCapsulePicker` `deltaMidX = 0.00pt`），并由 `SearchPresentationTests` 与 `check_progress_and_search.py` 门禁锁定
> - Seen 1×（2026-12-05）

> **折叠态纯文本 BBCode 在显式 `\n` 恰好耗尽 `maxLines` 且仍有后文时必须预裁后续逻辑行并合入省略号，段落与可折叠容器须保持单分支 `Text` 修饰链且无动画贯通实测容器宽度；未闭合配对/图片 BBCode 标签须在剩余闭合数不足或跨行时退回字面文本，且未揭开的 `[mask][img]` / `[mask][photo]` 剧透图必须全遮蔽并从看图画廊剔除。** CoreText 在 `.lineLimit(N)` 落于短行显式 `\n` 断行处时会触发行内中文标点挤压（如顿号被压缩 `-5.5pt`），点击「展开」解除行数限制后整行字形向右回弹跳动；用 `if/else` 切换 `Text` 修饰链或漏向 `BBCodeBlocksStackView` 透传实测宽度会导致切换瞬间重影与首帧按回退宽度二次折行；而把未揭开的剧透图留在 `visibleGalleryItems` 中会在用户从邻近普通图左右划页时提前泄露剧透原图。
> - 出事：真机录屏检出小组详情简介点击「展开全部」时既有首行文字与标点向右跳动 `5.5pt` 并伴随过渡重影；同步跟进安卓修复时核查出未闭合 `[img]`/`[photo]`/`[mask]` 会吞掉后续正文，且 `[mask][img]` 未揭开时缺少剧透遮罩并仍进入看图画廊
> - 修好：在 `BBCodeView.swift` 新增 `BBCodeInlineLineBreaker.segmentsForCollapsedPureText` 显式换行预裁省略号、实测宽度感知 `truncatedLines`、单分支 `Text` 修饰链与 `CollapsibleBBCodeView` 无动画实测宽度贯通；在 `BBCodeParser.swift` 补齐 `pairedTags` 闭合计数校验与单趟 `O(log N)` `ImageBoundaries` 单行叶子校验；将含图片的 `[mask]` 拆分为同组 `maskIndex` 联动的文字段与三档自适应遮罩图片块并从未揭开态 `visibleGalleryItems` 剔除，由 `BBCodeViewTests`、`BBCodePreferencesAndStatsModelsTests` 与 `check_composer_and_typography.py` 门禁锁定
> - Seen 1×（2026-12-05）

> **网页站内私信解析与缓存草稿体系必须兼容自定义非纯数字用户名与无回复表单的只读/系统会话，严禁强假设 `peerId` 必为正整数或把 `uid == 0` 拼入路由/缓存/草稿键。** 旧站私信会话中既有修改过字母/连字符用户名的普通用户（若未设自定义头像则整页无数字 UID，仅 `input[name=msg_receivers]` 含用户名字符串），也有无 `<a>` 链接与无 `form#pmReplyForm` 的系统只读通知；若解析器强校验数字 `peerId` 会直接抛 `Failure.badResponse` 打不开会话，而把缺失 UID 当作 `0` 写入 `userKeyOf`、`PeerMemo` 或 `"0/<threadId>"` 草稿键则会引发跳往 `/user/0`、多个自定义用户名会话互相串人串稿以及对默认头像用户重复发无意义的 `/user/` 探针。
> - 出事：同步跟进安卓私信修复并排查全仓网页解析器时，确认 `PmPageParsers.conversation` 对无数字 `peerId` 的自定义用户名默认头像会话与系统只读会话直接抛 `Failure.badResponse`，`PmRecipientFilter.isValidUsername` 漏放行连字符 `-`，且 `uid == 0` 会污染主页跳转键、仓库 `PeerMemo` 与回复草稿键
> - 修好：放宽 `PmPageParsers.conversation` 提取可选字符串 `replyReceiver`、解码 `/user/` 路径、回退 `strong` 标题并在无回复表单时置 `replyThreadId = nil`；新增 `userKeyOrNull`、`PmReplyTarget.resolveForChat`（正数 UID 保既有草稿兼容、未知 UID 回退用户名键、只读返回 `nil`）、双索引 `PmRepository.PeerMemo`（禁写 `peerId <= 0`、删空同步双清、跳过无意义重定向探针）、无参数 `BgmWeb.pmComposeURL` 与连字符用户名校验；在 `PmConversationScreen` 为只读会话挂载原生液态玻璃 `ChogumiPmReadOnlyNoticeBar` 并收起回复动作与空主页点击，由 5 套模型/网络/仓库/UI 单测与 `check_messages_and_sidebar_suite.py` 门禁锁定
> - Seen 1×（2026-12-05）

> **登录原墙在展开表单与输入提交期间必须保持单遍时钟持续漂移（仅对减弱动态与非活跃场景暂停），展开为多字段表单面板时必须关闭容器级液态玻璃 `.interactive()`、将 `GlassEffectContainer(spacing:)` 压低至静息间距以下，并以单一无条件 `IntrinsicHeightScrollLayout` + 整框聚焦热区固定焦点身份。** 将 `LoginCoverWallView` 的 `isPaused` / 全屏 `.progressiveDefocus` 绑定到面板展开态会在点击登录后立刻冻结背景漂移并把无遮挡海报墙糊成静态平板；展开后的多行表单面板若继续保留 `.glassEffect(.regular.interactive(), in: shape)` 且 `GlassEffectContainer(spacing: 12)` 等于相邻胶囊静息间距 `12pt`，每次轻点输入框或显隐按钮都会触发整卡 `_UILiquidLensView` 按压膨胀与左侧「取消」胶囊 SDF 黏连抖动；而按字号档位做 `if/else` 条件包裹 `ScrollView`、将顶栏与表单塞进同一键盘挤压 `VStack` 或漏做输入外框整框聚焦吸收，则会在报错横幅弹出或点到内边距时引发顶撞回弹与误收键盘丢焦点。
> - 出事：真机验收反馈登录界面点击登录后背景海报墙动画消失，且点击输入框时整张卡片与软键盘发生抖动；连带清查发现展开态次级菜单同样开启了容器级 `.interactive()`、顶栏未与键盘安全区隔离、输入井上下内边距可穿透触发背景收起键盘，且验证码框未声明 `.keyboardType(.asciiCapable)`
> - 修好：在 `ExpandingGlassPrimitives.swift` 新增 `CoverWallMotionPolicy`、`CoverWallClock`、`ExpandingGlassClusterLayout.isPrimarySurfaceInteractive(isExpanded:)`（展开态返回 `false`）、`resolvedGlassMergeSpacing`（`8pt < 12pt`）与固定焦点身份的 `IntrinsicHeightScrollLayout`，在 `LoginCoverWallView` 接入原生刷新率 `TimelineView(.animation(paused:))`、父级动画事务隔离与全安全区 `.ignoresSafeArea()`，在 `LoginScreen` 独立隔离顶栏软键盘安全区并为邮箱、密码、验证码与 Access Token 全部输入井补齐整框聚焦与 `.asciiCapable` 键盘，由 `ShellPrimitivesTests` 与 `check_auth_suite.py`（A1–A5）锁定
> - Seen 1×（2026-12-06）

> **全局与局部失败提示横幅（`FailureNoticeCenter` / `FailureNoticeHost`）无论是否附带重试按钮均须在模型层按每条提示 `UUID` 与单调递增世代令牌（`activeTimerGeneration`）在 `3s` 后自动消失，严禁省略自动收起计时或将计时放在视图层 `.task` 中。** 已有内容在场时的网络/网关刷新失败（如 `HTTP 502`）与写操作失败属于瞬态提示而非整页阻断态，若省略自动消失计时会让横幅永久滞留遮挡底栏或操作区；若按 `retryAction == nil` 跳过计时会让绝大多数带重试回调的 502 提示继续常驻；若把 `Task.sleep` 写在 `FailureNoticeHost` 视图层，跨主壳与弹层的多宿主挂载或视图重求值又会重复启动或意外重置计时器。
> - 出事：真机验收在服务端 `HTTP 502` 期间检出失败提示 Toast 弹出后持续悬停不自动消失；连带清查全部 5 处 `FailureNoticeHost` 宿主（`ChogumiApp`、`ChogumiComposerSheet`、`ChogumiImageViewerController`、`CommentModerationHost`、`IndexCollectSheet`）确认均共用 `FailureNoticeCenter` 且模型层缺失自动消失计时
> - 修好：在 `FailureNoticeCenter` 新增默认 `.seconds(3)` 的可注入时钟自动收起机制，以每条 `FailureNotice.id` + `activeTimerGeneration` + `[weak self]` + `isolated deinit` 隔离计时生命周期（同原因重发重置完整 `3s` 窗口，队列递补开启新 `3s` 窗口，手动关闭、点击重试与 `clearAll()` 立即取消挂起任务），由零真实休眠的 `FailureNoticeAutoDismissTests` 与 `check_shared_primitives.py` 静态门禁锁定
> - Seen 1×（2026-12-06）

> **同页多区块卡片缩放重构必须覆盖页内全部兄弟区块并由文件白名单门禁锁死；当可选偏好（`T?`）的缺省值非 `nil`（如 `progressDefaultType: SubjectType? = .anime`）而 `nil` 代表用户显式业务选项（「全部作品」）时，`Codable` 必须对 `nil` 显式写入 JSON `null`（`encodeNil`）并在解码时以 `contains` + `decodeNil` 区分缺省键与显式 `null`；且 `UITabBarController` 冷启动预创建的后台标签页必须在首次真正进入时同步最新默认偏好。** 重构卡片缩放时若只核对首屏局部区块而未对同页其余横向架与抬升行做兄弟清查，会导致同一「今日」页内部分卡片有连续展开、部分退化为硬推栈；Swift 合成 `Encodable` 默认通过 `encodeIfPresent` 省略 `nil` 键，一旦把缺键默认值从 `nil` 改为 `.anime`，用户主动选中的「全部作品」（`nil`）落盘后因键缺失会在下次冷启动被误重置回「动画」；同时 `NativeTabBarController` 在启动首帧即预创建全部 4 个根标签 `UIHostingController`，若 `ProgressViewModel` 仅在 `init` 读一次默认分类，用户在首次点进「进度」前去设置修改默认分类就会失效。
> - 出事：真机验收指出首页「今日」的「继续」与「也在进行」点击作品缺失无缝放大过渡（连带清查发现同页「好友在看」亦在 PR #76 重接卡片缩放时遗漏）；同时按需求将进度页默认分类改为「动画」并补齐探索页搜索默认偏好（`exploreSearchAll`）时，核查出合成 `Codable` 省略 `nil` 键会导致「全部作品」重启回弹为「动画」，且预创建四标签架构会吞掉首次进入「进度」前的设置变更
> - 修好：为 `TodayContinueRowView` 外层抬升卡补齐 `.chogumiCardZoomSource` 及行内 `+1` / 完成动作的 `clearTouchDown()`，为 `TodayDoingMiniCardView` 与 `TodayFriendSubjectCardView` 补齐 `.chogumiCardZoomPosterAnchor` + `.chogumiCardZoomTouchScope`，并在 `check_transitions.py` 以 `EXPECTED_CARD_ZOOM_FILES` 锁死全端 14 个卡片缩放文件（含「今日」全部 5 个区块）；在 `AppPreferencesSnapshot` 实现全字段显式 `encode(to:)`（`progressDefaultType == nil` 写 `encodeNil`）与 `contains(.progressDefaultType)` + `decodeNil` 解码，新增 `ProgressInitialScopeTracker` 对齐首次进入「进度」标签的默认分类且保持已打开页不被后续设置改动打扰，同步落地 `exploreSearchAll` 与 `ExplorePresentation.resolveContextualSearch`，由 `TransitionPolicyTests`、`PreferencesThemePresetTests`、`ProgressPresentationTests`、`ExplorePresentationTests` 及四套静态门禁锁定
> - Seen 1×（2026-12-06）

> **设置根页严禁堆砌彩色圆角图标方框，须以无底框单色线框符号搭配全套设置二级页共享的抬升卡片底板与对齐标题左缘的内缩分割线修饰原语；搜索筛选面板标题保持简短语义「筛选」并以单开互斥同心手风琴摘要矩阵替代胶囊汤，且自定义标签去重必须仅排除题材抽屉实际解析为 `.userTag` 的词、单年重合标尺把手须待位移方向明确后再锁定、替换旧滑块后须当场删净遗留度量常量。** 设置根页模仿系统彩色方框会破坏中性墨色层级并与二级页手写 `.listRowBackground` 产生卡片底板与分割线内缩分裂；在筛选面板中，若用户在「全部」分类下输入「恋爱」存入 `.user("恋爱")` 后切入「动画」，`resolveTagInput(type: .anime, text: "恋爱")` 会转为 `.dimension(.genre, ...)`，此时若 `customTags` 仅按 `isThemeWord` 剔除，就会导致题材抽屉与标签井双向隐去该 `.user` 过滤项且无法单独移除；`DragGesture(minimumDistance: 0)` 在单年锁定（`lowerIndex == upperIndex`）按下瞬间即触发 `targetIndex == lowerIndex`，若当帧抢锁 `.lower` 会被 `min(targetIndex, upperIndex)` 锁死向右拖拽；替换滑块实现后遗留无调用的 `SearchMetrics.slider*` 则直接违反不留死代码红线。
> - 出事：真机验收指出设置主屏彩色图标盒质感欠佳且根页与二级页卡片底板/分割线内缩不一致，搜索筛选面板标题「一屏结构化筛选」冗长、选项平铺堆砌；PR #81 首轮审查进一步检出跨分类迁移词典同名 `.user` 标签被误从可移除芯片隐藏、单年标尺把手按下抢锁 `.lower` 无法右拖以及 `SearchMetrics.swift` 残留 3 项未引用滑块常量
> - 修好：在 `SettingsPresentation.swift` 与 `UpdateSettingsPresentation.swift` 提炼 `ChogumiSettingsLeadingIcon`、`.chogumiSettingsListChrome()`、`.chogumiSettingsCardSection()` 与 `.chogumiSettingsSeparatorLeading()` 统一 `SettingsScreen` 与全部 10 个设置二级页；将 `SearchFilterSheetView` 默认标题收拢为「筛选」并基于 `SearchFilterBentoPresentation` 重构为单开互斥同心手风琴摘要矩阵，在 `customTags(in:)` 校验 `resolveTagInput == .userTag` 保留迁移用户标签可移除芯片，新增 `SearchAirtimeRulerHandle` / `resolveRulerActiveHandle` 延迟单年重合点锁定支持双向自由拖开并移除 `SearchMetrics.slider*` 死常量，由 `SettingsPresentationTests`、`UpdateSettingsPresentationTests`、`SearchFilterBentoPresentationTests`（8 项先红后绿单测）及 `check_settings_suite.py`、`check_progress_and_search.py` 静态门禁锁定
> - Seen 1×（2026-12-06）

> **iOS 26 全部 `.confirmationDialog` 与 `.popover` 必须直接挂载在具体触发控件（`Button`、`Menu`、消息气泡、列表行或 `1×1` 楼层手指触点锚视图）上，严禁挂载在外层全屏 `Form`、`List`、`Group`、`ZStack`、`VStack` 或无约束 `Color.clear` 容器上。** iOS 26 液态玻璃将 `confirmationDialog` 渲染为指向宿主视图几何边界的浮动气泡；若挂在外层全屏容器上，气泡会脱离用户点按的按钮或菜单漂浮在屏幕固定位置，而跨楼层共用的审核绝交确认若缺少按楼层隔离的 `sourceAnchorID`，在同一作者连发多楼时还会导致多处楼层锚点竞争。
> - 出事：真机验收指出二次确认浮动气泡未跟随点击按钮位置弹出；全仓排查全量 3 处 `.popover` 与 17 处 `.confirmationDialog` 确认，除编辑器清空正文按钮已局部锚定外，其余 16 处 `.confirmationDialog` 仍挂在外层 `Form` / `List` / `Group` / `ZStack` / `VStack` / `Color.clear` 容器上，且动态详情 `.sheet` 顶栏菜单删除入口缺少独立面板内锚点
> - 修好：将全仓 16 处未锚定 `.confirmationDialog` 逐一重挂到对应触发 `Button`、`Menu`、`PmBubbleMaxWidthLayout`、`draftRow`、`TimelineEntryBodyView` 与 `CommentFloorView` `1×1` 触点锚视图（`popoverAnchor.rect`），补齐 `TimelineDetailSheetView` 顶栏 `detailMoreToolbarMenu` 独立锚点，为 `ModerationBlockConfirm` / `CommentFloorModerationAction.block` 增加 `sourceAnchorID` + `matchesAnchor(_:)` 并经 `@Environment(\.commentModerationController)` 注入，由 `B32CommentFloorTests` 与 `check_shared_primitives.py` 括号配对宿主门禁锁定
> - Seen 1×（2026-12-06）

> **同行混排文字与大小表情的 BBCode `[mask]` 必须由流式布局层按同组 `maskIndex` 的行内联合 `CGRect` 铺设单一连续遮罩带（隐藏态禁用单枚表情独立药丸底色与外边距割裂、揭示态禁用底带命中测试放行链接点击），纯文本相邻不同 `[mask]` 须按 `maskIndex` 独立绘制，同组 `[mask]` 内图文分块采用 `4pt` 紧凑恒等间距；自建目录（`!canToggleCollection`）须隐藏收藏入口且 `collectedAt <= 0` 判为未收藏并补齐取消收藏 5xx 网页兜底，筛选面板须将「题材」置顶于标签检索井正下方。** `BBCodeSmileyView` 若在 `1.5pt` 水平外边距内侧各自填充 `6pt` 圆角色块，会在文字与表情间留出 `1.5pt–3.0pt` 画布断缝与高度阶梯，且同组 `[mask]...[img]...[/mask]` 套用 `14pt` 常规富块间距会割裂同一条剧透块；同时 `/p1/indexes/{id}` 未收藏时可返回 `collectedAt: 0`，开放接口取消收藏目录恒回 5xx 且网页端不允许收藏自建目录。
> - 出事：真机验收指出帖子内混排文字、小表情与大表情的 `[mask]` 遮罩中间断开有缝隙，以及搜索筛选面板「题材」未排在标签搜索框正下方首位；同步跟进安卓目录修复时核查出自建目录仍暴露顶栏收藏按钮、`collectedAt: 0` 被误映射为已收藏且取消收藏目录遇 5xx 无网页回退
> - 修好：在 `BBCodeView.swift` 令 `FlowToken` 按单一 `maskIndex` 切分，新增 `BBCodeInlineFlowRoleKey` + `MaskBackdropSlot` 由 `BBCodeInlineFlowLayout` 沿每行同组联合边界铺设连续遮罩带、纯文本行按 `BBCodeHiddenMaskAttribute(maskIndex:)` 分组且同组图文块改用 `BBCodeMaskMetrics.intraMaskBlockSpacing`（`4pt`），经 `@2x`/`@3x` 像素级扫描单测确认零断缝且隐藏/揭示 `0px` 位移；新增 `IndexDetailsBo.canToggleCollection`、`IndexDetailsPresentation.showsCollectControl`、`(collectedAt ?? 0) > 0` 映射与 `IndexRepository.setCollected` 网页 `/index/{id}/erase_collect?gh=` 兜底，以及 `SearchFilterBentoPresentation.orderedDrawers(for:)` 题材置顶，由多套模型/数据/UI 单测与 `check_composer_and_typography.py`、`check_reader_suite.py`、`check_progress_and_search.py` 门禁锁定
> - Seen 1×（2026-12-06）

> **含 `TimelineView(.animation)` 120Hz 子树的整屏覆层严禁使用 `.transaction { $0.disablesAnimations = true }`，必须改为局部 `.animation(nil, value: offsetY)` 配合 `.clipped()` 与外层 `.geometryGroup()` 整屏物理视口高度刚体平移（`FullScreenCoverSlideModifier`），且多输入框表单切换焦点时必须经 `LoginKeyboardOverlapState` 吸收 `SecureField <-> TextField` 瞬态 AutoFill 附件栏卸载/重挂引发的 `27pt` 双帧跳变。** 在 `LoginCoverWallView` 声明 `disablesAnimations = true` 并搭配未分组的 `.move(edge: .bottom).combined(with: .opacity)`，会在打开和关闭首帧剥夺海报列的容器位移动画（关闭首帧海报瞬移 `+860pt` 消失，留下空白画布与顶栏从上往下滑落成空框，同时 `-8°` 未裁切超扫区残留在底端且半透明叠印透出侧栏文字）；而在密码 `SecureField` 与邮箱 `TextField` 间互点时，UIKit 会先以 `0.0s` 同步拆除 `27pt` AutoFill 附件栏、隔 `33ms` 再重新挂载，导致整张底部玻璃登录卡在 2 帧内上下弹跳 `±27pt`，切往带工具栏的第三方输入法时也会产生单帧 `25pt` 硬跳。
> - 出事：两段 60fps 真机录屏逐帧分析检出从个人侧栏打开与返回 `LoginScreen` 时海报墙首帧瞬移跳出、关闭时出现自上而下的空白框，以及展开账号密码面板后互点邮箱、密码与验证码输入框时整张登录卡片发生 `27pt` 双帧上下弹跳与 `25pt` 单帧硬切
> - 修好：在 `ExpandingGlassPrimitives.swift` 新增 `CoverWallMotionPolicy.loginPresentationTransition(reducedMotion:viewportHeight:)`、`FullScreenCoverSlideModifier`（`.geometryGroup()` + 忽略安全区实测完整视口高度纵向滑动，减弱动态退回 `.opacity`）与纯值状态机 `LoginKeyboardOverlapState`（`120ms` 吸收 `<= 80pt` 焦点交接瞬态回落、已展开键盘增高走 `.smoothStep`、显式收起 `markExplicitDismiss()` 零延迟释放），在 `LoginCoverWallView` 改为列级 `.animation(nil, value: offsetY)` + `.clipped()` 并在 `LoginScreen` 接入双高度探针与 `onDisappear` 任务取消，同时将 `AppUpdatesTests` 中等待跨线程池回填 `@Observable` 属性的定次数 `Task.yield()` 循环替换为确定性 `withObservationTracking` 条件等待，由 60fps 模拟器录屏抽帧核验、`ShellPrimitivesTests`、`AppUpdatesTests` 与 `check_auth_suite.py`（A4/A6/A7）锁定
> - Seen 1×（2026-12-06）

> **SwiftUI 测量忽略安全区尺寸的 `.onGeometryChange` 必须严格置于 `.ignoresSafeArea(...)` 内侧（且涉及软键盘避让的界面改动必须在开启模拟器屏幕软键盘下实测录屏验证），顶层标签根视图必须经 `ChogumiRootTabBarSafeAreaPolicy` 在推入/弹出二级页隐藏与延迟恢复 `UITabBar` 期间补齐缺失的底栏安全区。** `.ignoresSafeArea(...)` 仅向下扩展子视图接收的布局提案而不会改变向上回传给父修饰器的布局尺寸；若把 `.onGeometryChange` 串在 `.ignoresSafeArea(.keyboard, edges: .bottom)` 外侧，读取到的仍是扣除键盘后的收缩高度（与无修饰对照探针完全相等），令 `fullStageHeight - keyboardConstrainedHeight` 恒为 `0pt`、软键盘弹起后直接整块盖住全部登录输入框，且仅靠纯值状态机单测而不调出真实屏幕软键盘无法检出该修饰链顺序错误；同时 `NativeTabBarController` 在推入二级页时调用 `setTabBarHidden(true, ...)` 并在退栈 `transitionCoordinator` 收尾后才调用 `setTabBarHidden(false, ...)`，期间 `UIHostingController` 底部安全区在 `83.33pt` 与 `34.0pt` 之间跳变 `49.33pt`，会导致今日、探索、进度与圈子四个根标签页的 `PageStateScrollStage` 垂直居中内容随底栏消失下坠 `+24.67pt`、底栏重现瞬间又单帧上跳 `-24.67pt`。
> - 出事：真机录屏验收指出两项缺陷：① PR #82 将 `LoginScreen`（及 `LaunchFlowCoordinatorView`）高度探针写成 `Color.clear.ignoresSafeArea(...).onGeometryChange(...)`（连带全仓清查检出 `ChogumiComposerSheet` 同源探针亦顺序颠倒，且 `LoginKeyboardOverlapState` 初始升起返回 `.immediate`、连续多帧交互下滑未解除 `80pt` 暂挂），导致点击登录输入框弹出软键盘后表单完全未抬升被键盘整块遮盖；② 在「进度」游客页从侧栏进入「设置」再返回时，中间「同步你的追番与收藏」与登录按钮随底栏显隐发生 `74px`（`24.67pt`）上下跳变，连带清查确认「今日」「探索」「圈子」全部根标签页均受同一 `UITabBar` 安全区跳变影响；此外本地并发测试还复现出 `AppUpdatesTests` 中两处残余定次数 `Task.yield()` 循环在满核调度下早于 `Task.detached` 下载工作线程清理 `.part` 文件完成断言的偶发竞态
> - 修好：将 `LoginScreen`、`LaunchFlowCoordinatorView` 与 `ChogumiComposerSheet` 三处探针的 `.onGeometryChange` 全部移至 `.ignoresSafeArea(...)` 内侧，为 `LoginKeyboardOverlapState` 补齐 `.smoothPresent` 平滑升起与连续下滑 `isInteractiveDragging` 即时跟手释放；在 `TransitionPolicy.swift` 与 `NativeTabBarController.swift` 新增 `ChogumiRootTabBarSafeAreaBaseline`、`ChogumiRootTabBarSafeAreaPolicy`、`RootTabBarInsetModel` 与仅包裹 `registry.rootView` 的 `RootTabBarSafeAreaStabilizer`（在 `isTabBarHidden || hasPushedSubpage` 且非行内搜索/模块整理接管态时精确补足 `max(0, restingBottomSafeArea - observedBottomSafeArea)`，不影响二级页 `34pt` 安全区）；在 `DownloadAttemptGate` 新增 `startWorker` / `waitForInactiveTasks()` 确定性等待已取消或已取代后台下载任务退栈清理完毕，替换 `AppUpdatesTests` 两处 `Task.yield()` 循环；经开启屏幕软键盘的 iOS 27.2 模拟器 30fps/60fps 录屏逐帧像素核验（登录卡稳居键盘上方 `12pt` 且邮箱/密码互切连续 2,408 帧 `0px` 抖动，「进度」305 帧与「今日」273 帧进出设置返回全程 `Delta = 0px`），并由 `ShellPrimitivesTests`、`AppUpdatesTests` 与 `check_shared_primitives.py` / `check_auth_suite.py` 静态门禁锁定
> - Seen 1×（2026-12-06）

> **挂载自定义 `.geometryGroup()` + `.offset(y:)` 过渡的全屏条件覆层必须将 `if isPresented` 包裹在外层常驻 `ZStack { ... }.ignoresSafeArea(.container)` 内，且 `.offset(y:)` 子树内严禁对 `.container` 调用 `.ignoresSafeArea`。** SwiftUI 中：① `.transition(...)` 通过 `_TransitionTraitKey` 上浮绑定在 `if isPresented` 条件分支节点上（且过渡修饰器仅在插入/移除动画期间挂载、落定静息帧即被卸载），若外层未先忽略 `.container` 安全区，过渡期的 `.geometryGroup()` 会将子视图锁死在安全区盒（如 `y = 62..922pt`）内阻断内层安全区外扩，导致动画结束卸载 `.geometryGroup()` 的那一帧海报墙瞬间上跳 `-62pt`（`-186px`）并闪出顶部状态栏内容、点击返回首帧又瞬间下跳 `+62pt` 并闪黑；② 即便外层已忽略 `.container` 安全区，若 `.offset(y: slideOffsetY)` 子树内部（如 `LoginScreen` 或 `LoginCoverWallView`）仍写 `.ignoresSafeArea()`，当 `0 < slideOffsetY < 62pt` 时 `IgnoresSafeAreaLayout` 会因视图顶边进入窗口顶部安全区带而将其强行吸附回窗口 `y = 0`，一跨越 `62pt` 阈值即产生单帧 `186px` 断裂跳变。
> - 出事：真机 60fps 录屏验收指出打开登录页落定瞬间整面海报墙向上瞬移抬升并伴随顶栏闪烁、点击返回首帧顶栏闪黑下跳；模拟器 60fps 三轮对照验证进一步复现出：① 将 `.ignoresSafeArea(.container)` 直接串在 `if isLoginPresented` 内的 `LoginScreen` 上仍会被 `_TransitionTraitKey` 包进 `FullScreenCoverSlideModifier` 内侧；② 保留 `LoginScreen` / `LoginCoverWallView` 内层 `.ignoresSafeArea()` 会在 `slideOffsetY` 穿越 `62pt`（`186px`）时触发 `IgnoresSafeAreaLayout` 吸附跳变（打开中途 `-171px`、关闭第 3 帧 `+209px`）
> - 修好：在 `ExpandingGlassPrimitives.swift` 新增 `CoverWallMotionPolicy.resolvedContainerSafeAreaInsets(fullViewportRect:safeStageRect:)` 与 `resolvedBottomStageInset(containerBottomSafeArea:effectiveKeyboardOverlap:)`，在 `LaunchFlowCoordinatorView` 将 `if isLoginPresented` 放入外层 `ZStack { ... }.allowsHitTesting(isLoginPresented).ignoresSafeArea(.container)`（保留 `.keyboard` 安全区透传）并向 `LoginScreen` 传入静息 `containerSafeAreaInsets`，同时将 `LoginScreen` 与 `LoginCoverWallView` 两处 `.ignoresSafeArea()` 收敛为 `.ignoresSafeArea(.keyboard, edges: .bottom)`；经 iOS 27.2 模拟器 60fps 连续两轮开合录屏（`1,192` 帧）与软键盘录屏逐帧核验，开合全程 `chevronTop - wall_top == 257px` 刚体同速零跳变零闪烁、软键盘保持 `12.0pt` 净距与 `0px` 焦点抖动，并由 `ShellPrimitivesTests` 与 `check_auth_suite.py`（禁止内层 `.container` / `.all` `ignoresSafeArea` 且强制外层 `ZStack` 包裹）锁定
> - Seen 1×（2026-12-06）

> **含 `SecureField` 与明文 `TextField` 的登录/代理表单必须在 `UIScene.willDeactivateNotification` 前台仍活跃时同步注销 `resignFirstResponder`（保留展开态与已输入内容），明密文双框稳态互斥启用且点按显隐切换必须走跨真实渲染帧的三阶段焦点交接（先启用目标框 -> 次帧转移焦点 -> 末帧禁用旧框，配 `!isWithinResponderHandoff` 屏蔽拖拽误判），且导航栏 `.principal` 原生分段 `Picker` 必须统一经 `.chogumiNavigationSegmentedPicker(width:)` 固定固有高度并注入 `4pt` 顶部净空。** ① 当登录表单保持活跃 `UITextField` / `SecureField` 响应者进入多任务切走再切回时，UIKit `UIWindow._savedFirstResponder` 与 `RTIInputSystemClient` 会在场景恢复瞬间同时唤醒挂起的第三方输入法扩展（如微信输入法 `UIInputViewController` XPC）并强制切回系统安全键盘，叠加 `ZStack` 内未禁用的明密文双框矛盾属性、每帧重求值 `LoginScreen.body` 与随键盘位移 `ScrollView` 的 `.scrollDismissesKeyboard(.interactively)`，直接死锁主线程 `UIKeyboardTaskQueue`；若修复双框互斥时直接写成裸 `.disabled(isPasswordRevealed)` 或仅用同帧微任务 `Task.yield()`，旧框会在新框向 UIKit 提交 `isEnabled = true` 之前同步失焦收起键盘，引发 `+34pt` 遮挡下坠、`-50pt` 回弹过冲或 `TextField -> SecureField` 时 14 帧空卡滚动跳变；② 在 `ToolbarItem(placement: .principal)` 中，UIKit `UINavigationBar` 会忽略 SwiftUI `.controlSize(.regular)` 并将 `UISegmentedControl` 固定为 `47pt` 高居中于 `44pt` 内容行（顶缘高光探至 `y = 60.67pt = 182px`，高出 `62.00pt = 186px` 导航栏顶边界 `1.33pt`），静息时因 `clipsToBounds == false` 可见，一旦交互式右滑返回启动，`_UINavigationBarTransitionContextPop` 即在 `bounds.minY = 0`（`y = 186px`）处水平削平整条顶部高光边。
> - 出事：真机验收反馈两项缺陷：① 双输入法（系统输入法 + 微信输入法）环境下点击登录账号后下滑切换应用再切回时，微信输入法与系统输入法争抢顶死导致整应用卡死无法操作；② 个人目录页导航栏居中 `[ 创建的 | 收藏的 ]` 分段胶囊在右滑返回过程中顶部高光上边缘被水平横切（连带清查确认 `UserMonoCollectionsScreen`、`UserFriendsScreen` 与 `InboxScreen` 共 4 处 `.principal` 分段 `Picker` 存在同源问题）；模拟器 60fps 验证初版修复时进一步检出裸 `.disabled(...)` 与 `Task.yield()` 导致点按眼睛切换密码显隐时键盘瞬态收起抖动，且 `.controlSize(.regular)` 在 `.principal` 内被 `UINavigationBar` 忽略仍维持 `top_y = 182px`
> - 修好：在 `LoginScreen` 与 `SettingsNetworkView` 监听 `UIScene.willDeactivateNotification`（及 `scenePhase != .active`）同步执行 `UIResponder.resignFirstResponder` 与 `LoginKeyboardOverlapState.resetForSceneDeactivation()`，将 `LoginScreen` 中间高度探针收进非 `@Observable` 的 `LoginKeyboardRuntime` 并将表单滚动区改为 `.scrollDismissesKeyboard(.immediately)`，在 `ExpandingGlassPrimitives.swift` 新增 `PasswordRevealFocusPolicy`（`preEnableCommitDelay = 25ms`、`postSwapDisableDelay = 80ms`）与 `beginResponderHandoff(now:)`（门控 `!isWithinResponderHandoff` 防多帧误判交互拖拽）；在 `ChogumiButtons.swift` 新增共享 `.chogumiNavigationSegmentedPicker(width:)`（`.labelsHidden()` + `.fixedSize(horizontal: false, vertical: true)` + `.frame(width:)` + `.padding(.top, ChogumiSpacing.xxs)`）统一接入全仓 4 处 `.principal` 分段 `Picker`；经 iOS 27.2 模拟器 60fps 实测核验（切往系统设置再返回 `0` 卡顿且输入保留、明密文双向切换连续 `3,008` 帧零掉键盘零过冲、暗色模式右滑返回 `87` 帧全程 `top_y = 188px >= 186px` 顶光亮度 `94.4–95.6` `0px` 裁切），并由 `ShellPrimitivesTests` 与 `check_auth_suite.py`、`check_ui_tokens.py`、`check_profile_suite.py`、`check_messages_and_sidebar_suite.py` 锁定
> - Seen 1×（2026-12-07）

> **只读登录态诊断请求（`GET /v0/me`）返回后必须同时校验 `(session, accessToken)` 双相等（同会话并发刷新换牌时最多只读重查一次），且挂载 `.animation(..., value:)` 的 `Form` 分组行必须锁死状态胶囊槽位高度并对按钮内部文案切换关闭隐式交叉淡变。** ① `TokenStore.refreshSession` 在同一 `AccountSession` 内原地轮换 `accessToken`，若诊断返回后只核对 `session` 是否未换号，业务并发 401 单飞刷新完成时诊断请求拿着旧令牌收到的 `401` 会把已刷新成功的活跃会话误报为「授权已过期」；② SwiftUI `Form` 由 `UICollectionView` 承载，当外层声明 `.animation(..., value: diagnosticState)` 时，若行内状态胶囊从 `EmptyView` 变为带垂直内边距的 `Capsule` 或在核对期卸下底排状态芯片，单元格收缩/撑开过渡帧会裁切淡出芯片，并令按钮新旧标题在同一胶囊内叠印重影。
> - 出事：移植设置网络页连接诊断时，单测先红验证确认仅校验 `latestSession == currentSession` 会在同会话令牌轮换后把旧 `401` 误报为 `.expired`；iOS 27.2 模拟器过渡帧截图进一步检出点击「开始诊断」瞬间按钮出现「开始诊断 / 诊断中…」叠字重影，且游客态「登录态」行卸下芯片收缩 `29.3pt` 导致底部芯片被单元格下沿半截裁切
> - 修好：在 `DefaultNetRouteProber.checkAuth` 同时校验 `latestSession == currentSession && latestToken == currentToken`（同会话换牌只读重试上限 2 次，换号或连续轮换回落 `.localPresent`），由 `ConnectivityProberAndControllerTests` 与 `check_netroute.py`（NR10）锁定；在 `SettingsNetworkView` 为 `ConnectivityHostTileView` 顶栏状态微囊铺设隐形等高参考槽（实测空闲、诊断中、完成三态恒为 `176.0×87.7pt` `0.0pt` 跳变）、令游客态保持静态展示且已登录核对期保留本机状态芯片不卸载，并在 `diagnosticRunButton` 内层声明 `.transaction { $0.animation = nil }` 消除按钮叠字
> - Seen 1×（2026-12-07）

> **跨「系统安全键盘 <-> 第三方输入法 XPC 扩展」焦点切换的多字段凭据表单（登录与网络代理）必须采用单一实例原生 UIKit `ChogumiFormTextField` + 非 `@Observable` `ChogumiFormFocusGroup`（严禁 SwiftUI `SecureField`/`TextField` 双框 `ZStack`、`@FocusState` 与 `.keyboardType(.asciiCapable)`），外层覆层以 `.ignoresSafeArea(.all)` 切断 `.keyboard` 安全区布局重入并改由 `UIResponder.keyboardWillChangeFrameNotification` 下一主运行循环异步合并驱动面板底距、内部 `ScrollView` 固定 `.scrollDismissesKeyboard(.never)`、背景 120Hz `TimelineView` 海报列加 `.equatable()` 隔离子树重算。** 在同时启用系统输入法与微信输入法等第三方 `UIInputViewController` 扩展的真机上，从第 2 框密码（`isSecureTextEntry = true` 强制系统安全键盘）点向第 3 框验证码会触发系统键盘向第三方输入法扩展的跨进程 XPC 切换：此时若验证码框声明 `.asciiCapable` 会直接撞上第三方中文输入法从安全框切入 `UIKeyboardTypeASCIICapable` 的 XPC 状态机死锁；SwiftUI `@FocusState` 对四框（含双框密码 `ZStack`）的中间 `nil` 焦点双向重入协调、`.keyboard` 安全区 `onGeometryChange` 在 `layoutSubviews()` 内同步动画改写 `@State` 引发的 `IntrinsicHeightScrollLayout` <-> `RTIInputSystemClient` 几何回传闭环、第三方输入法更高工具栏夹紧卡片触发 `.scrollDismissesKeyboard(.immediately)` 反向抢夺 `resignFirstResponder`，以及背景 120Hz 每 `8.33ms` 重算 54 张 `SubjectPoster` 挤占 `RunLoop.main`，五重机制叠加会在 `UIKeyboardTaskQueue` 同步等待点彻底锁死主线程。
> - 出事：真机双输入法（系统输入法 + 微信输入法）验收反馈登录页只能点击前两个输入框，点击第 3 个验证码输入框触发从系统输入法切回第三方输入法时整个应用直接完全卡死；连带清查全部兄弟表单确认 `SettingsNetworkView` 代理配置与认证区同样使用 SwiftUI `TextField` / `SecureField` 双框 `ZStack` + `@FocusState`；PR #87 首轮审查进一步检出明文密码框存在中日文预编辑组合文本（`markedTextRange != nil`）时点按眼睛切回密文，原地重插会清除 `markedTextRange` 并被当帧尚未收到回写的旧 `Binding` 反向覆写丢失预编辑输入
> - 修好：在 `ChogumiUI` 新增 `ChogumiFormFieldConfiguration`、`ChogumiFormTextSyncPolicy`、非 `@Observable` `ChogumiFormFocusGroup` 与单实例原生 `ChogumiFormTextField`（单一 `UITextField` 原地无损 `applySecureTextEntry`、切换明密文前先经 `unmarkText()` 固化预编辑文本并以 `ChogumiFormPendingCompositionCommit` 阻止同帧旧 `Binding` 反向覆盖、保护 `markedTextRange == nil` 预编辑组合态、同步清洗回退被 `Binding` 拒绝的非法输入、按需 `prefersASCIIInputMode` 偏好已启用的英文模式且彻底移除 `.asciiCapable` 与 `PasswordRevealFocusPolicy` 死代码），在 `ExpandingGlassPrimitives.swift` 新增 `CoverWallMotionPolicy.keyboardBottomOverlap(endFrameInViewport:viewportBounds:)`，将 `LaunchFlowCoordinatorView` 登录宿主改为 `.ignoresSafeArea(.all)`、`LoginScreen` 改为 `UIResponder.keyboardWillChangeFrameNotification` / `keyboardWillHideNotification` 异步合并派发（屏蔽网络设置 `.sheet` 期间的外部键盘通知）+ `.scrollDismissesKeyboard(.never)`、`LoginCoverWallView` 抽离 `Equatable` 的 `CoverWallColumnStripView`，并同步将兄弟模块 `SettingsNetworkView` 全部 4 个代理输入框迁移至 `ChogumiFormTextField`；由先红后绿 `ShellPrimitivesTests` 与 `check_auth_suite.py`（A1–A9）静态门禁永久锁死
> - Seen 1×（2026-12-07）

## 已进规范的

<!-- 还没有条目转正。 -->
