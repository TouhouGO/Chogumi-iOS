import ChogumiModel
import ChogumiUI
import CoreGraphics
import Foundation
import SwiftUI
import Testing

struct InboxAndMessagesPresentationTests {
    @Test
    func allNoticeKindsHaveNonEmptyLocalizedActionLabels() {
        for kind in NoticeKind.allCases {
            #expect(!kind.actionLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        #expect(NoticeKind.groupPostReply.actionLabel == "在小组话题中回复了你")
        #expect(NoticeKind.requestFriend.actionLabel == "请求与你成为好友")
        #expect(NoticeKind.unknown.actionLabel == "收到新通知")
    }

    @Test
    func unreadBadgeFormattingCapsAt99PlusAndHidesNonPositive() {
        #expect(PmUnreadBadgeFormatting.compactText(-5) == nil)
        #expect(PmUnreadBadgeFormatting.compactText(0) == nil)
        #expect(PmUnreadBadgeFormatting.compactText(1) == "1")
        #expect(PmUnreadBadgeFormatting.compactText(99) == "99")
        #expect(PmUnreadBadgeFormatting.compactText(100) == "99+")
        #expect(InboxTab.notices.segmentedTitle(unreadCount: 0) == "通知")
        #expect(InboxTab.notices.segmentedTitle(unreadCount: 4) == "通知 4")
        #expect(InboxTab.messages.segmentedTitle(unreadCount: 120) == "短信 99+")
    }

    @Test
    func pmCalendarDateFormatsTodayYesterdaySameYearAndPreviousYear() {
        let tz = BangumiSite.displayTimeZone
        // 2026-11-29 15:00:00 UTC+8
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tz
        let nowDate = calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 15))!
        let nowMillis = Int64(nowDate.timeIntervalSince1970 * 1000)

        #expect(PmDateFormatting.formatCalendarDate(nil, nowMillis: nowMillis, timeZone: tz) == "")
        #expect(PmDateFormatting.formatCalendarDate(CalendarDate(year: 2026, month: 11, day: 29), nowMillis: nowMillis, timeZone: tz) == "今天")
        #expect(PmDateFormatting.formatCalendarDate(CalendarDate(year: 2026, month: 11, day: 28), nowMillis: nowMillis, timeZone: tz) == "昨天")
        #expect(PmDateFormatting.formatCalendarDate(CalendarDate(year: 2026, month: 10, day: 3), nowMillis: nowMillis, timeZone: tz) == "10 月 3 日")
        #expect(PmDateFormatting.formatCalendarDate(CalendarDate(year: 2025, month: 12, day: 31), nowMillis: nowMillis, timeZone: tz) == "2025 年 12 月 31 日")
    }

    @Test
    func pmBubbleCornerRadiiTightensOnlySpeakerInnerSeams() {
        let outer = InboxLayoutMetrics.pmBubbleOuterRadius
        let seam = InboxLayoutMetrics.pmBubbleInnerSeamRadius

        // 我发单条：四角全外圆角
        #expect(
            PmBubbleCornerRadii.resolve(mine: true, startsRun: true, endsRun: true)
                == PmBubbleCornerRadii(topLeading: outer, topTrailing: outer, bottomLeading: outer, bottomTrailing: outer)
        )
        // 我发连组中段：右侧上下均收紧
        #expect(
            PmBubbleCornerRadii.resolve(mine: true, startsRun: false, endsRun: false)
                == PmBubbleCornerRadii(topLeading: outer, topTrailing: seam, bottomLeading: outer, bottomTrailing: seam)
        )
        // 对方连组首条：仅左下收紧
        #expect(
            PmBubbleCornerRadii.resolve(mine: false, startsRun: true, endsRun: false)
                == PmBubbleCornerRadii(topLeading: outer, topTrailing: outer, bottomLeading: seam, bottomTrailing: outer)
        )
        // 对方连组末条：仅左上收紧
        #expect(
            PmBubbleCornerRadii.resolve(mine: false, startsRun: false, endsRun: true)
                == PmBubbleCornerRadii(topLeading: seam, topTrailing: outer, bottomLeading: outer, bottomTrailing: outer)
        )
    }

    @Test
    func noticeDisplayPresentationBuildsCleanAccessibilitySummary() {
        let notice = NoticeBo(
            id: 1,
            type: 2,
            sender: NoticeSenderBo(id: 5, username: "sayo", nickname: "月咏小夜"),
            title: "  秋季番剧讨论  ",
            mainId: 10,
            relatedId: 20,
            createdAtMillis: 1000,
            unread: true
        )
        #expect(NoticeDisplayPresentation.targetTitle(for: notice) == "秋季番剧讨论")
        let summary = NoticeDisplayPresentation.accessibilitySummary(for: notice, timeText: "5 分钟前")
        #expect(summary == "未读，月咏小夜，在小组话题中回复了你，「秋季番剧讨论」，5 分钟前")

        let duplicateFriendNotice = NoticeBo(
            id: 2,
            type: 14,
            sender: NoticeSenderBo(id: 6, username: "meow", nickname: "黄昏喵"),
            title: "黄昏喵",
            mainId: 0,
            relatedId: 0,
            createdAtMillis: 1000,
            unread: false
        )
        #expect(NoticeDisplayPresentation.targetTitle(for: duplicateFriendNotice) == nil)
    }

    @Test
    func sidebarLayoutMetricsKeepAppleHIGHeaderAndMenuProportionsAndAccessibleTapHeight() {
        #expect(SidebarLayoutMetrics.avatarSize == 48)
        #expect(SidebarLayoutMetrics.bellOrbSize == ChogumiControlMetrics.circularIconSide)
        #expect(SidebarLayoutMetrics.settingsOrbSize == ChogumiControlMetrics.circularIconSide)
        #expect(SidebarLayoutMetrics.bellOrbSize >= ChogumiControlMetrics.primaryButtonMinHeight)
        #expect(SidebarLayoutMetrics.bellOrbSize == SidebarLayoutMetrics.settingsOrbSize)
        #expect(SidebarLayoutMetrics.headerTitleSubtitleSpacing == 2)
        #expect(SidebarLayoutMetrics.headerBottomSpacing == ChogumiSpacing.xl)
        #expect(SidebarLayoutMetrics.contentHorizontalPadding == ChogumiReadingMetrics.horizontalMargin)
        #expect(SidebarLayoutMetrics.menuIconBaseFontSize == 20)
        #expect(SidebarLayoutMetrics.menuIconColumnWidth == 26)
        #expect(SidebarLayoutMetrics.menuIconColumnWidth >= SidebarLayoutMetrics.menuIconBaseFontSize)
        #expect(SidebarLayoutMetrics.menuIconTextGap == ChogumiSpacing.sm)
        #expect(SidebarLayoutMetrics.menuRowMinHeight == ChogumiControlMetrics.circularIconSide)
        #expect(SidebarLayoutMetrics.menuRowMinHeight >= ChogumiControlMetrics.primaryButtonMinHeight)
        #expect(SidebarLayoutMetrics.menuRowSpacing == 2)
    }

    // MARK: - PM Bubble Intrinsic Sizing & Safe Optional Draft Binding

    private struct StubPmMediaResolver: MediaURLResolving {
        func coverURL(raw: String?, quality: CoverQuality) -> URL? { nil }
        func thumbnailURLs(for raw: String?) -> [URL] { [] }
        func smileyURL(code: String) -> URL? {
            URL(string: "https://bgm.tv/img/smiles/tv/\(code).gif")
        }
        func resolveBBCodeImageURL(raw: String?) -> URL? {
            raw.flatMap(URL.init(string:))
        }
    }

    @MainActor
    private func measureRedBubbleSpan<V: View>(in view: V, rowWidth: CGFloat) -> (width: Int, height: Int, minX: Int, maxX: Int) {
        let renderer = ImageRenderer(content: view.frame(width: rowWidth))
        renderer.scale = 1
        guard let cgImage = renderer.cgImage,
              let data = cgImage.dataProvider?.data,
              let bytes = CFDataGetBytePtr(data) else {
            return (0, 0, 0, -1)
        }
        let bpr = cgImage.bytesPerRow
        let width = cgImage.width
        let height = cgImage.height
        var minX = width
        var maxX = -1
        for y in 0..<height {
            for x in 0..<width {
                let off = y * bpr + x * 4
                if bytes[off + 3] > 128 && bytes[off] > 180 && bytes[off + 1] < 80 && bytes[off + 2] < 80 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                }
            }
        }
        let span = maxX >= minX ? (maxX - minX + 1) : 0
        return (span, height, minX, maxX)
    }

    @Test
    @MainActor
    func pmBubbleMaxWidthLayoutShrinksShortOutgoingAndIncomingBubblesAndCapsLongMessages() {
        let rowWidth: CGFloat = 361
        let maxBubbleWidth: CGFloat = 280
        let maxContentWidth = maxBubbleWidth - InboxLayoutMetrics.pmBubbleHorizontalPadding * 2
        let resolver = StubPmMediaResolver()

        func outgoingRow(_ body: String) -> some View {
            HStack(alignment: .bottom, spacing: ChogumiSpacing.xs) {
                Spacer(minLength: ChogumiSpacing.xxl)
                PmBubbleMaxWidthLayout(maxWidth: maxBubbleWidth) {
                    BBCodeView(
                        source: body,
                        readingRole: .compact,
                        expandsToFullWidth: false,
                        measuredWidth: maxContentWidth
                    )
                    .padding(.horizontal, InboxLayoutMetrics.pmBubbleHorizontalPadding)
                    .padding(.vertical, InboxLayoutMetrics.pmBubbleVerticalPadding)
                }
                .background(Color.red)
            }
            .environment(\.chogumiMediaURLResolver, resolver)
        }

        func incomingRow(_ body: String) -> some View {
            HStack(alignment: .bottom, spacing: ChogumiSpacing.xs) {
                Color.clear
                    .frame(width: InboxLayoutMetrics.pmBubbleAvatarSize, height: 1)
                PmBubbleMaxWidthLayout(maxWidth: maxBubbleWidth) {
                    BBCodeView(
                        source: body,
                        readingRole: .compact,
                        expandsToFullWidth: false,
                        measuredWidth: maxContentWidth
                    )
                    .padding(.horizontal, InboxLayoutMetrics.pmBubbleHorizontalPadding)
                    .padding(.vertical, InboxLayoutMetrics.pmBubbleVerticalPadding)
                }
                .background(Color.red)
                Spacer(minLength: ChogumiSpacing.xxl)
            }
            .environment(\.chogumiMediaURLResolver, resolver)
        }

        // Short outgoing & incoming bubbles hug content width instead of stretching to 280pt.
        for shortText in ["hi", "你是", "hihihi"] {
            let out = measureRedBubbleSpan(in: outgoingRow(shortText), rowWidth: rowWidth)
            #expect(out.width > 32)
            #expect(out.width < 120)
            #expect(out.maxX >= Int(rowWidth) - 2)

            let inc = measureRedBubbleSpan(in: incomingRow(shortText), rowWidth: rowWidth)
            #expect(inc.width > 32)
            #expect(inc.width < 120)
            #expect(inc.minX <= Int(InboxLayoutMetrics.pmBubbleAvatarSize + ChogumiSpacing.xs) + 2)
        }

        // Short text + inline smiley shrinks tightly too.
        let smileyOut = measureRedBubbleSpan(in: outgoingRow("hi (bgm38)"), rowWidth: rowWidth)
        #expect(smileyOut.width > 40)
        #expect(smileyOut.width < 140)

        // Long multi-line text wraps and caps at maxBubbleWidth for both outgoing and incoming bubbles.
        let longText = "这是一段用来验证私信长消息多行自动折行并且严格封顶在最大气泡宽度以内的测试正文内容。"
        let longOut = measureRedBubbleSpan(in: outgoingRow(longText), rowWidth: rowWidth)
        #expect(longOut.width > 200)
        #expect(longOut.width <= Int(maxBubbleWidth))
        #expect(longOut.height > 44)

        let longInc = measureRedBubbleSpan(in: incomingRow(longText), rowWidth: rowWidth)
        #expect(longInc.width > 200)
        #expect(longInc.width <= Int(maxBubbleWidth))
        #expect(longInc.height > 44)

        // Image block inside a PM bubble stays capped cleanly at maxBubbleWidth with positive height.
        let imageOut = measureRedBubbleSpan(in: outgoingRow("[img]https://example.com/pic.png[/img]"), rowWidth: rowWidth)
        #expect(imageOut.width > 120)
        #expect(imageOut.width <= Int(maxBubbleWidth))
        #expect(imageOut.height > 60)

        // Resolved max bubble width respects incoming avatar budget, zero-width fallback, and 340pt upper cap.
        #expect(
            PmBubbleMaxWidthLayout.resolvedMaxBubbleWidth(containerWidth: 0, mine: true)
                == InboxLayoutMetrics.pmBubbleFallbackMaxWidth
        )
        #expect(PmBubbleMaxWidthLayout.resolvedMaxBubbleWidth(containerWidth: 393, mine: false) == 283)
        #expect(PmBubbleMaxWidthLayout.resolvedMaxBubbleWidth(containerWidth: 393, mine: true) > 298)
        #expect(PmBubbleMaxWidthLayout.resolvedMaxBubbleWidth(containerWidth: 600, mine: true) == 340)
    }

    private struct SampleDraft: Equatable {
        var title: String
        var isPrivate: Bool
    }

    private struct SampleDraftFormView: View {
        @Binding var draft: SampleDraft

        var body: some View {
            VStack {
                Text(verbatim: draft.title)
                Text(verbatim: draft.isPrivate ? "private" : "public")
            }
        }
    }

    @Test
    @MainActor
    func safeOptionalBindingSurvivesNilTransitionWithoutTrappingOrResurrectingDraft() {
        var storage: SampleDraft? = SampleDraft(title: "初始标题", isPrivate: false)
        let source = Binding<SampleDraft?>(
            get: { storage },
            set: { storage = $0 }
        )
        let unwrapped = Binding.chogumiUnwrapped(
            source,
            fallback: SampleDraft(title: "回退标题", isPrivate: false)
        )

        // 1. Live non-nil read/write propagates bidirectionally through both root and projected keypaths.
        #expect(unwrapped.wrappedValue.title == "初始标题")
        unwrapped.title.wrappedValue = "已编辑标题"
        unwrapped.isPrivate.wrappedValue = true
        #expect(storage == SampleDraft(title: "已编辑标题", isPrivate: true))
        #expect(unwrapped.wrappedValue == SampleDraft(title: "已编辑标题", isPrivate: true))

        // 2. Simulating sheet dismissal (source cleared to nil):
        //    reading root & projected keypaths never traps and retains the latest edited snapshot.
        storage = nil
        #expect(unwrapped.wrappedValue == SampleDraft(title: "已编辑标题", isPrivate: true))
        #expect(unwrapped.title.wrappedValue == "已编辑标题")
        #expect(unwrapped.isPrivate.wrappedValue == true)

        // 3. Late writes during dismissal animation must NOT resurrect the cleared optional draft.
        unwrapped.title.wrappedValue = "退场失焦回调"
        #expect(storage == nil)
        #expect(unwrapped.title.wrappedValue == "已编辑标题")

        // 4. Re-rendering a SwiftUI view holding @Binding var draft after source == nil succeeds cleanly.
        let renderer = ImageRenderer(content: SampleDraftFormView(draft: unwrapped))
        renderer.scale = 1
        #expect(renderer.cgImage != nil)
    }

    @Test
    @MainActor
    func pmReadOnlyNoticeBarRendersInLightAndDarkColorSchemes() {
        #expect(ChogumiPmReadOnlyNoticeBar.noticeText == "此会话不支持回复")
        #expect(!ChogumiPmReadOnlyNoticeBar.noticeText.contains("·"))

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let view = ChogumiPmReadOnlyNoticeBar()
                .padding(.horizontal, ChogumiSpacing.sm)
                .padding(.vertical, ChogumiSpacing.xs)
                .frame(width: 393)
                .background(ChogumiColors.canvas)
                .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = renderer.cgImage
            #expect(image != nil)
            #expect((image?.width ?? 0) >= 700)
            #expect((image?.height ?? 0) >= Int((InboxLayoutMetrics.pmComposerFieldMinHeight + ChogumiSpacing.xs * 2) * 2))
        }
    }

    @Test
    func dollarsFirstDragCarriesOnlyTheScrolledDistanceAcrossLoading() {
        let placeholder = DollarsViewport(top: 180, height: 740, contentHeight: 1100)
        let rows = DollarsViewport(top: 0, height: 740, contentHeight: 2165)
        #expect(placeholder.distanceFromBottom == 180)
        #expect(rows.offsetFromBottom(placeholder.distanceFromBottom) == 1245)
        let bounce = DollarsViewport(top: 392, height: 740, contentHeight: 1100)
        #expect(bounce.distanceFromBottom == 0)
        #expect(rows.offsetFromBottom(bounce.distanceFromBottom) == rows.bottom)
        let short = DollarsViewport(top: 0, height: 740, contentHeight: 600)
        #expect(short.offsetFromBottom(placeholder.distanceFromBottom) == 0)
        #expect(DollarsViewport(top: -28, height: 740, contentHeight: 1100).distanceFromBottom == 360)
    }

    @Test
    func dollarsAttachmentCollapseAndOffsetWritebackDoNotTriggerMoreScrollRequests() {
        let preview = DollarsViewport(top: 2523, height: 438, contentHeight: 2961)
        let pending = DollarsViewport(top: 2545, height: 502, contentHeight: 3047)
        let writeback = DollarsViewport(top: 2605, height: 502, contentHeight: 3047)
        #expect(pending.bottomCorrection(after: preview) == nil)
        #expect(writeback.bottomCorrection(after: pending) == nil)
        #expect(pending.bottomCorrection(after: writeback) == nil)
        #expect(pending.nearBottom)
    }

    @Test
    func dollarsImageGrowthCorrectsTheBottomOnceAndHonorsShortLists() {
        let placeholder = DollarsViewport(top: 2736, height: 502, contentHeight: 3243)
        let photo = DollarsViewport(top: 2736, height: 502, contentHeight: 3482)
        let aligned = DollarsViewport(top: 2980, height: 502, contentHeight: 3482)
        #expect(placeholder.nearBottom)
        #expect(!photo.nearBottom)
        #expect(photo.bottomCorrection(after: placeholder) == 2980)
        #expect(photo.bottomCorrection(after: photo) == nil)
        #expect(aligned.bottomCorrection(after: photo) == nil)
        let short = DollarsViewport(top: 70, height: 502, contentHeight: 260)
        #expect(short.bottomCorrection(after: aligned) == nil)
    }

    @Test
    func dollarsComposerUsesTheMicrophoneOnlyWhenThereIsNothingToSend() {
        #expect(DollarsComposerAction(text: "", hasAttachment: false, uploading: false) == .record)
        #expect(DollarsComposerAction(text: "  \n", hasAttachment: false, uploading: false) == .record)
        #expect(DollarsComposerAction(text: "好", hasAttachment: false, uploading: false) == .send)
        #expect(DollarsComposerAction(text: "(musume_41)", hasAttachment: false, uploading: false) == .send)
        #expect(DollarsComposerAction(text: "", hasAttachment: true, uploading: false) == .send)
        #expect(DollarsComposerAction(text: "下一条", hasAttachment: true, uploading: true) == .uploading)
    }
}
