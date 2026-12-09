import ChogumiModel
@testable import ChogumiUI
import SwiftUI
import XCTest

final class B31SharedPrimitivesTests: XCTestCase {
    func testDayOffsetLabelMatchesAndroidSemantics() {
        XCTAssertEqual(dayOffsetLabel(daysUntil: 0), "今天")
        XCTAssertEqual(dayOffsetLabel(daysUntil: 1), "明天")
        XCTAssertEqual(dayOffsetLabel(daysUntil: 2), "2 天后")
        XCTAssertEqual(dayOffsetLabel(daysUntil: 7), "7 天后")
        XCTAssertEqual(dayOffsetLabel(daysUntil: 1024), "1024 天后")
        XCTAssertEqual(dayOffsetLabel(daysUntil: -1), "昨天")
        XCTAssertEqual(dayOffsetLabel(daysUntil: -3), "3 天前")
        XCTAssertEqual(ChogumiTextFormatting.dayOffsetLabel(daysUntil: 3), "3 天后")
    }

    func testEpisodeAndBookProgressLabelsOmitThousandsCommas() {
        XCTAssertEqual(episodeProgressLabel(1), "第 1 集")
        XCTAssertEqual(episodeProgressLabel(12.5), "第 12.5 集")
        XCTAssertEqual(episodeProgressLabel(1024), "第 1024 集")
        XCTAssertEqual(episodeProgressLabel(1150), "第 1150 集")
        XCTAssertEqual(episodeProgressLabel(.nan), "")

        XCTAssertEqual(bookProgressLabel(unit: .ep, value: 1200), "第 1200 话")
        XCTAssertEqual(bookProgressLabel(unit: .vol, value: 1050), "第 1050 卷")

        XCTAssertEqual(collectionProgressLabel(.known(unit: nil, current: 12, total: 24)), "看过 12 / 24 集")
        XCTAssertEqual(collectionProgressLabel(.known(unit: nil, current: 1050, total: 0)), "看过 1050 集")
        XCTAssertEqual(collectionProgressLabel(.known(unit: .ep, current: 5, total: 10)), "读过 5 / 10 话")
        XCTAssertEqual(collectionProgressLabel(.known(unit: .vol, current: 3, total: 0)), "读过 3 卷")
        XCTAssertNil(collectionProgressLabel(.loading))
        XCTAssertNil(collectionProgressLabel(.none))
    }

    func testRatingLevelNamesCoverAllTenTiers() {
        let expected = [
            1: "不忍直视",
            2: "很差",
            3: "差",
            4: "较差",
            5: "不过不失",
            6: "还行",
            7: "推荐",
            8: "力荐",
            9: "神作",
            10: "超神作",
        ]
        for (score, word) in expected {
            XCTAssertEqual(ratingLevelName(for: score), word)
        }
        XCTAssertEqual(ratingLevelName(for: 0), "")
        XCTAssertEqual(ratingLevelName(for: 11), "")
    }

    func testProgressActionPillPresentationAcrossStatesVariantsAndPending() {
        let ep12 = EpisodeBo(
            id: 12,
            subjectId: 100,
            type: EpisodeType.normal,
            name: "Ep 12",
            nameCn: "",
            sort: 12,
            ep: 12,
            airdate: "2026-11-25"
        )
        let ep1024 = EpisodeBo(
            id: 1024,
            subjectId: 100,
            type: EpisodeType.normal,
            name: "Ep 1024",
            nameCn: "",
            sort: 1024,
            ep: 1024,
            airdate: "2026-11-25"
        )

        // Empty & Loading
        let empty = ProgressActionPill.presentation(for: .empty, pending: nil, subjectType: .anime, variant: .progressList)
        XCTAssertTrue(empty.isHidden)
        XCTAssertFalse(empty.isInteractive)

        let loading = ProgressActionPill.presentation(for: .loading, pending: nil, subjectType: .anime, variant: .toWatch)
        XCTAssertFalse(loading.isHidden)
        XCTAssertTrue(loading.isSkeleton)
        XCTAssertFalse(loading.isInteractive)

        // Next episode across variants + >1000 verbatim formatting
        let toWatchNext = ProgressActionPill.presentation(
            for: .next(episode: ep1024, position: 1024),
            pending: nil,
            subjectType: .anime,
            variant: .toWatch
        )
        XCTAssertEqual(toWatchNext.text, "+ 第 1024 集")
        XCTAssertEqual(toWatchNext.tone, .accentSoft)
        XCTAssertTrue(toWatchNext.isInteractive)
        XCTAssertNil(toWatchNext.pendingBadgeText)

        let listNext = ProgressActionPill.presentation(
            for: .next(episode: ep12, position: 12),
            pending: EpPendingVisual(count: 3, commitAtNanos: 100),
            subjectType: .anime,
            variant: .progressList
        )
        XCTAssertEqual(listNext.text, "+ 第 12 集")
        XCTAssertEqual(listNext.pendingBadgeText, "+3")
        XCTAssertEqual(listNext.tone, .pendingAccent)
        XCTAssertTrue(listNext.accessibilityLabel.contains("待提交 +3"))

        let gridNext = ProgressActionPill.presentation(
            for: .next(episode: ep12, position: 12),
            pending: nil,
            subjectType: .anime,
            variant: .gridCompact
        )
        XCTAssertEqual(gridNext.text, "+1")
        XCTAssertNil(gridNext.pendingBadgeText)

        let gridNextPending = ProgressActionPill.presentation(
            for: .next(episode: ep12, position: 12),
            pending: EpPendingVisual(count: 2, commitAtNanos: 100),
            subjectType: .anime,
            variant: .gridCompact
        )
        XCTAssertEqual(gridNextPending.text, "+2")
        XCTAssertNil(gridNextPending.pendingBadgeText)
        XCTAssertEqual(gridNextPending.tone, .pendingAccent)
        XCTAssertTrue(gridNextPending.accessibilityLabel.contains("待提交 +2"))

        // Book next
        let bookChapter = ProgressActionPill.presentation(
            for: .bookNext(current: 7, unit: .ep),
            pending: nil,
            subjectType: .book,
            variant: .toWatch
        )
        XCTAssertEqual(bookChapter.text, "+ 话 8")
        XCTAssertEqual(bookChapter.accessibilityLabel, "标记第 8 话为已读")

        let bookVol = ProgressActionPill.presentation(
            for: .bookNext(current: 2, unit: .vol),
            pending: nil,
            subjectType: .book,
            variant: .todayCompact
        )
        XCTAssertEqual(bookVol.text, "+ 卷 3")

        let bookGridPending = ProgressActionPill.presentation(
            for: .bookNext(current: 2, unit: .vol),
            pending: EpPendingVisual(count: 3, commitAtNanos: 100),
            subjectType: .book,
            variant: .gridCompact
        )
        XCTAssertEqual(bookGridPending.text, "+3")
        XCTAssertNil(bookGridPending.pendingBadgeText)
        XCTAssertEqual(bookGridPending.tone, .pendingAccent)

        // Waiting
        let waiting = ProgressActionPill.presentation(
            for: .waiting(episode: ep12, daysUntil: 3, position: 12, intervalDays: 7),
            pending: nil,
            subjectType: .anime,
            variant: .progressList
        )
        XCTAssertFalse(waiting.isInteractive)
        XCTAssertEqual(waiting.text, "3 天后")
        XCTAssertEqual(waiting.leadingSystemImage, "clock")
        XCTAssertEqual(waiting.tone, .waitingMuted)

        let waitingGrid = ProgressActionPill.presentation(
            for: .waiting(episode: ep12, daysUntil: 1129, position: 12, intervalDays: 7),
            pending: nil,
            subjectType: .anime,
            variant: .gridCompact
        )
        XCTAssertTrue(waitingGrid.isHidden)
        XCTAssertNil(waitingGrid.text)
        XCTAssertNil(waitingGrid.leadingSystemImage)

        let waitingGridPending = ProgressActionPill.presentation(
            for: .waiting(episode: ep12, daysUntil: 1129, position: 12, intervalDays: 7),
            pending: EpPendingVisual(count: 1, commitAtNanos: 200),
            subjectType: .anime,
            variant: .gridCompact
        )
        XCTAssertFalse(waitingGridPending.isHidden)
        XCTAssertEqual(waitingGridPending.text, "+1")
        XCTAssertEqual(waitingGridPending.leadingSystemImage, "clock")
        XCTAssertNil(waitingGridPending.pendingBadgeText)
        XCTAssertEqual(waitingGridPending.tone, .pendingAccent)

        // Direct episode jump/rollback (showsIncrementBadge == false) suppresses +N badge across Today/Progress
        let suppressedPending = EpPendingVisual(count: 2, commitAtNanos: 200, showsIncrementBadge: false)
        let listSuppressed = ProgressActionPill.presentation(
            for: .next(episode: ep12, position: 12),
            pending: suppressedPending,
            subjectType: .anime,
            variant: .progressList
        )
        XCTAssertNil(listSuppressed.pendingBadgeText)
        XCTAssertEqual(listSuppressed.tone, .accentSolid)
        XCTAssertFalse(listSuppressed.accessibilityLabel.contains("待提交"))

        let gridSuppressed = ProgressActionPill.presentation(
            for: .next(episode: ep12, position: 12),
            pending: suppressedPending,
            subjectType: .anime,
            variant: .gridCompact
        )
        XCTAssertEqual(gridSuppressed.text, "+1")
        XCTAssertEqual(gridSuppressed.tone, .accentSoft)

        let waitingGridSuppressed = ProgressActionPill.presentation(
            for: .waiting(episode: ep12, daysUntil: 1129, position: 12, intervalDays: 7),
            pending: suppressedPending,
            subjectType: .anime,
            variant: .gridCompact
        )
        XCTAssertTrue(waitingGridSuppressed.isHidden)

        // Finished verb-aware across subject types
        let finishedAnime = ProgressActionPill.presentation(
            for: .finished,
            pending: nil,
            subjectType: .anime,
            variant: .progressList
        )
        XCTAssertEqual(finishedAnime.text, "标为看过")
        XCTAssertEqual(finishedAnime.tone, .finishedPositive)
        XCTAssertTrue(finishedAnime.isInteractive)

        let finishedBook = ProgressActionPill.presentation(
            for: .finished,
            pending: nil,
            subjectType: .book,
            variant: .toWatch
        )
        XCTAssertEqual(finishedBook.text, "标为读过")

        let finishedGrid = ProgressActionPill.presentation(
            for: .finished,
            pending: nil,
            subjectType: .anime,
            variant: .gridCompact
        )
        XCTAssertNil(finishedGrid.text)
        XCTAssertEqual(finishedGrid.leadingSystemImage, "checkmark")
        XCTAssertNil(finishedGrid.pendingBadgeText)

        let finishedGridPending = ProgressActionPill.presentation(
            for: .finished,
            pending: EpPendingVisual(count: 2, commitAtNanos: 200),
            subjectType: .anime,
            variant: .gridCompact
        )
        XCTAssertEqual(finishedGridPending.text, "+2")
        XCTAssertEqual(finishedGridPending.leadingSystemImage, "checkmark")
        XCTAssertNil(finishedGridPending.pendingBadgeText)
        XCTAssertEqual(finishedGridPending.tone, .pendingAccent)
    }

    func testWheelCapsulePickerSteppingAndNeighbors() {
        let states = CollectionType.progressDisplayOrder
        XCTAssertEqual(states, [.wish, .doing, .done, .onHold, .dropped])

        // Circular wrap around
        XCTAssertEqual(
            WheelCapsulePicker<CollectionType>.steppedItem(from: .wish, by: -1, in: states, wrapsAround: true),
            .dropped
        )
        XCTAssertEqual(
            WheelCapsulePicker<CollectionType>.steppedItem(from: .dropped, by: 1, in: states, wrapsAround: true),
            .wish
        )
        XCTAssertEqual(
            WheelCapsulePicker<CollectionType>.steppedItem(from: .doing, by: 1, in: states, wrapsAround: true),
            .done
        )

        let wrappedNeighbors = WheelCapsulePicker<CollectionType>.neighborItems(
            around: .wish,
            in: states,
            wrapsAround: true
        )
        XCTAssertEqual(wrappedNeighbors.previous, .dropped)
        XCTAssertEqual(wrappedNeighbors.current, .wish)
        XCTAssertEqual(wrappedNeighbors.next, .doing)

        // Two-item cyclic wrap-around (e.g. Search `[.rank, .collects]` on decade/range filters)
        let twoItemSorts: [SearchSort] = [.rank, .collects]
        let rankNeighbors = WheelCapsulePicker<SearchSort>.neighborItems(
            around: .rank,
            in: twoItemSorts,
            wrapsAround: true
        )
        XCTAssertEqual(rankNeighbors.previous, .collects)
        XCTAssertEqual(rankNeighbors.current, .rank)
        XCTAssertEqual(rankNeighbors.next, .collects)

        // Non-wrapping clamps at boundaries
        XCTAssertEqual(
            WheelCapsulePicker<CollectionType>.steppedItem(from: .wish, by: -1, in: states, wrapsAround: false),
            .wish
        )
        XCTAssertEqual(
            WheelCapsulePicker<CollectionType>.steppedItem(from: .dropped, by: 1, in: states, wrapsAround: false),
            .dropped
        )
        let boundedNeighbors = WheelCapsulePicker<CollectionType>.neighborItems(
            around: .wish,
            in: states,
            wrapsAround: false
        )
        XCTAssertNil(boundedNeighbors.previous)
        XCTAssertEqual(boundedNeighbors.current, .wish)
        XCTAssertEqual(boundedNeighbors.next, .doing)

        // Single-item & empty-list safety
        let single = WheelCapsulePicker<Int>.neighborItems(around: 99, in: [42], wrapsAround: true)
        XCTAssertNil(single.previous)
        XCTAssertEqual(single.current, 42)
        XCTAssertNil(single.next)

        let empty = WheelCapsulePicker<Int>.neighborItems(around: 1, in: [], wrapsAround: true)
        XCTAssertNil(empty.previous)
        XCTAssertNil(empty.current)
        XCTAssertNil(empty.next)
    }

    @MainActor
    func testWheelCapsulePickerMaintainsConstantTrackWidthAcrossSelections() throws {
        let states = CollectionType.progressDisplayOrder
        let edgeRenderer = ImageRenderer(
            content: WheelCapsulePicker(
                items: states,
                selection: .constant(.wish),
                wrapsAround: false,
                accessibilityTitle: "收藏状态"
            ) { $0.displayLabel(for: .anime) }
        )
        edgeRenderer.scale = 1.0

        let middleRenderer = ImageRenderer(
            content: WheelCapsulePicker(
                items: states,
                selection: .constant(.doing),
                wrapsAround: false,
                accessibilityTitle: "收藏状态"
            ) { $0.displayLabel(for: .anime) }
        )
        middleRenderer.scale = 1.0

        let edgeImage = try XCTUnwrap(edgeRenderer.cgImage)
        let middleImage = try XCTUnwrap(middleRenderer.cgImage)
        XCTAssertEqual(edgeImage.width, middleImage.width)

        let externalShiftedRenderer = ImageRenderer(
            content: WheelCapsulePicker(
                items: states,
                selection: .constant(.doing),
                wrapsAround: true,
                externalStepProgress: 0.45,
                accessibilityTitle: "收藏状态"
            ) { $0.displayLabel(for: .anime) }
        )
        externalShiftedRenderer.scale = 1.0
        let shiftedImage = try XCTUnwrap(externalShiftedRenderer.cgImage)
        XCTAssertEqual(shiftedImage.width, middleImage.width)
    }

    @MainActor
    func testWheelCapsulePickerAdaptsToNarrowRowWithoutOverflowWhileKeepingConstantWidth() throws {
        let tagBrowseSorts: [SearchSort] = [.trends, .rank, .collects, .date]

        func makeConstrainedControlRow(selectedSort: SearchSort) -> some View {
            HStack(spacing: ChogumiSpacing.xxs) {
                Circle()
                    .fill(ChogumiColors.surface)
                    .frame(
                        width: ChogumiControlMetrics.circularIconSide,
                        height: ChogumiControlMetrics.circularIconSide
                    )

                Spacer(minLength: ChogumiSpacing.xxs)

                WheelCapsulePicker(
                    items: tagBrowseSorts,
                    selection: .constant(selectedSort),
                    accessibilityTitle: "排序方式"
                ) { sort in
                    sort.displayLabel(isTagBrowse: true)
                }

                Spacer(minLength: ChogumiSpacing.xxs)

                HStack(spacing: ChogumiSpacing.xxs) {
                    Circle()
                        .fill(ChogumiColors.surface)
                        .frame(
                            width: ChogumiControlMetrics.circularIconSide,
                            height: ChogumiControlMetrics.circularIconSide
                        )
                    Circle()
                        .fill(ChogumiColors.surface)
                        .frame(
                            width: ChogumiControlMetrics.circularIconSide,
                            height: ChogumiControlMetrics.circularIconSide
                        )
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
        }

        for containerWidth in [320, 375] {
            let rankRenderer = ImageRenderer(content: makeConstrainedControlRow(selectedSort: .rank))
            rankRenderer.scale = 1.0
            rankRenderer.proposedSize = ProposedViewSize(width: CGFloat(containerWidth), height: 60)
            let rankImage = try XCTUnwrap(rankRenderer.cgImage)

            let collectsRenderer = ImageRenderer(content: makeConstrainedControlRow(selectedSort: .collects))
            collectsRenderer.scale = 1.0
            collectsRenderer.proposedSize = ProposedViewSize(width: CGFloat(containerWidth), height: 60)
            let collectsImage = try XCTUnwrap(collectsRenderer.cgImage)

            XCTAssertLessThanOrEqual(
                collectsImage.width,
                containerWidth,
                "Expected search control row with 3-char '标注数' wheel to fit within \(containerWidth)pt, got \(collectsImage.width)pt"
            )
            XCTAssertEqual(rankImage.width, collectsImage.width)
        }
    }

    func testWheelCapsulePickerShortestDeltaSwipeMathAndEdgeSwipePartition() {
        // 1. 环形与非环形最短有符号步长
        XCTAssertEqual(
            WheelCapsulePicker<CollectionType>.shortestSignedDelta(from: 4, to: 0, count: 5, wrapsAround: true),
            1
        )
        XCTAssertEqual(
            WheelCapsulePicker<CollectionType>.shortestSignedDelta(from: 0, to: 4, count: 5, wrapsAround: true),
            -1
        )
        XCTAssertEqual(
            WheelCapsulePicker<CollectionType>.shortestSignedDelta(from: 1, to: 3, count: 5, wrapsAround: true),
            2
        )
        XCTAssertEqual(
            WheelCapsulePicker<CollectionType>.shortestSignedDelta(from: 3, to: 1, count: 5, wrapsAround: true),
            -2
        )
        XCTAssertEqual(
            WheelCapsulePicker<CollectionType>.shortestSignedDelta(from: 4, to: 0, count: 5, wrapsAround: false),
            -4
        )
        XCTAssertEqual(
            WheelCapsulePicker<CollectionType>.shortestSignedDelta(from: 0, to: 4, count: 5, wrapsAround: false),
            4
        )
        XCTAssertEqual(
            WheelCapsulePicker<CollectionType>.shortestSignedDelta(from: 0, to: 0, count: 1, wrapsAround: true),
            0
        )
        XCTAssertEqual(
            WheelCapsulePicker<SearchSort>.shortestSignedDelta(
                from: 0,
                to: 1,
                count: 2,
                wrapsAround: true,
                preferredDirection: -1
            ),
            -1
        )
        XCTAssertEqual(
            WheelCapsulePicker<SearchSort>.shortestSignedDelta(
                from: 0,
                to: 1,
                count: 2,
                wrapsAround: true,
                preferredDirection: 1
            ),
            1
        )

        // 2. 跟手进度映射、超界橡皮筋收敛与边界阻力
        let halfLeft = WheelCapsulePicker<CollectionType>.interactiveStepProgress(
            forTranslationX: -68,
            fullStepDistance: 136
        )
        XCTAssertEqual(halfLeft, 0.5, accuracy: 0.0001)

        let overDragged = WheelCapsulePicker<CollectionType>.interactiveStepProgress(
            forTranslationX: -500,
            fullStepDistance: 136
        )
        XCTAssertGreaterThan(overDragged, 1.0)
        XCTAssertLessThanOrEqual(overDragged, 1.2)

        let boundedEdge = WheelCapsulePicker<CollectionType>.interactiveStepProgress(
            forTranslationX: 136,
            fullStepDistance: 136,
            canStepPrevious: false,
            canStepNext: true
        )
        XCTAssertEqual(boundedEdge, -0.22, accuracy: 0.0001)

        // 3. 松手位移/速度阈值与取消保护
        XCTAssertEqual(
            WheelCapsulePicker<CollectionType>.interactiveStepDelta(
                forTranslationX: -52,
                velocityX: -100,
                distanceThreshold: 48,
                velocityThreshold: 420
            ),
            1
        )
        XCTAssertEqual(
            WheelCapsulePicker<CollectionType>.interactiveStepDelta(
                forTranslationX: 16,
                velocityX: 520,
                distanceThreshold: 48,
                velocityThreshold: 420
            ),
            -1
        )
        XCTAssertEqual(
            WheelCapsulePicker<CollectionType>.interactiveStepDelta(
                forTranslationX: -80,
                velocityX: -600,
                isCancelled: true,
                distanceThreshold: 48,
                velocityThreshold: 420
            ),
            0
        )
        XCTAssertEqual(
            WheelCapsulePicker<CollectionType>.interactiveStepDelta(
                forTranslationX: -20,
                velocityX: -180,
                distanceThreshold: 48,
                velocityThreshold: 420
            ),
            0
        )

        // 4. 左边缘侧栏拉开（<= 28pt）与页面中部横向手势（> 28pt）严格互补
        for x: CGFloat in [0, 14, 28] {
            XCTAssertTrue(
                ChogumiEdgeSwipePolicy.shouldReceiveEdgeOpenTouch(
                    isSwipeEnabled: true,
                    containerWidth: 402,
                    isOpen: false,
                    currentProgress: 0,
                    locationX: x
                )
            )
            XCTAssertFalse(
                ChogumiEdgeSwipePolicy.shouldReceiveContentHorizontalTouch(isEnabled: true, locationX: x)
            )
        }
        for x: CGFloat in [28.1, 120, 360] {
            XCTAssertFalse(
                ChogumiEdgeSwipePolicy.shouldReceiveEdgeOpenTouch(
                    isSwipeEnabled: true,
                    containerWidth: 402,
                    isOpen: false,
                    currentProgress: 0,
                    locationX: x
                )
            )
            XCTAssertTrue(
                ChogumiEdgeSwipePolicy.shouldReceiveContentHorizontalTouch(isEnabled: true, locationX: x)
            )
        }
        // 侧栏已展开或处于开合动画中途时，全宽允许拖拽关闭或接管
        XCTAssertTrue(
            ChogumiEdgeSwipePolicy.shouldReceiveEdgeOpenTouch(
                isSwipeEnabled: true,
                containerWidth: 402,
                isOpen: true,
                currentProgress: 1,
                locationX: 260
            )
        )
        XCTAssertTrue(
            ChogumiEdgeSwipePolicy.shouldReceiveEdgeOpenTouch(
                isSwipeEnabled: true,
                containerWidth: 402,
                isOpen: false,
                currentProgress: 0.4,
                locationX: 220
            )
        )
    }

    @MainActor
    func testProgressActionPillWithPendingDoesNotExpandAcrossWideContainer() throws {
        let ep12 = EpisodeBo(
            id: 12,
            subjectId: 100,
            type: EpisodeType.normal,
            name: "Ep 12",
            nameCn: "",
            sort: 12,
            ep: 12,
            airdate: "2026-11-25"
        )
        let pending = EpPendingVisual(
            count: 2,
            commitAtNanos: CommitClock.nowNanos() + CommitClock.epCommitDelayNanos
        )

        for variant in [
            ProgressActionPill.Variant.progressList,
            .todayCompact,
            .gridCompact,
            .toWatch,
        ] {
            let renderer = ImageRenderer(
                content: ProgressActionPill(
                    state: .next(episode: ep12, position: 12),
                    pending: pending,
                    subjectType: .anime,
                    variant: variant,
                    hitAlignment: .bottomTrailing,
                    onAdvance: {},
                    onMarkFinished: {}
                )
            )
            renderer.scale = 1.0
            renderer.proposedSize = ProposedViewSize(width: 360, height: 64)
            let image = try XCTUnwrap(renderer.cgImage, "Expected rendered image for \(variant)")
            XCTAssertLessThanOrEqual(
                image.width,
                110,
                "Expected \(variant) pill width <= 110pt when pending != nil, got \(image.width)pt"
            )
        }

        let waitingGridRenderer = ImageRenderer(
            content: ProgressActionPill(
                state: .waiting(episode: ep12, daysUntil: 1129, position: 12, intervalDays: 7),
                pending: pending,
                subjectType: .anime,
                variant: .gridCompact,
                hitAlignment: .bottomTrailing,
                onAdvance: {},
                onMarkFinished: {}
            )
        )
        waitingGridRenderer.scale = 1.0
        waitingGridRenderer.proposedSize = ProposedViewSize(width: 360, height: 64)
        let waitingGridImage = try XCTUnwrap(waitingGridRenderer.cgImage)
        XCTAssertLessThanOrEqual(waitingGridImage.width, 48)
    }

    @MainActor
    func testCountBadgeAndStackedAvatarClusterCompileCleanly() {
        _ = ChogumiCountBadge(text: "2")
        _ = ChogumiCoverUnwatchedBadge(text: "2")
        _ = StackedAvatarCluster(items: [
            StackedAvatarItem(id: "u1", url: nil, fallbackInitial: "M", seed: 1),
            StackedAvatarItem(id: "u2", url: nil, fallbackInitial: "K", seed: 2),
            StackedAvatarItem(id: "u3", url: nil, fallbackInitial: "S", seed: 3),
            StackedAvatarItem(id: "u4", url: nil, fallbackInitial: "A", seed: 4),
        ])
    }

    func testCollectionEditDraftStateBaselineGateAndIndependentDirtyFlags() {
        let episodes = (1...24).map { index in
            EpisodeBo(
                id: 1000 + index,
                subjectId: 42,
                type: EpisodeType.normal,
                name: "EP \(index)",
                nameCn: "",
                sort: Double(index),
                ep: Double(index),
                airdate: "2026-11-01"
            )
        }
        var watchedTwelve: [Int: EpisodeStatus] = [:]
        for index in 1...12 {
            watchedTwelve[1000 + index] = .done
        }

        // 1. 即使已有 fallbackSubject（hasSubjectBaseline == true），收藏基线处于 .pending 或 .failed 时仍禁止保存
        var draft = CollectionEditDraftState(hasSubjectBaseline: true, collectionLoad: .pending)
        XCTAssertFalse(draft.hasCollectionBaseline)
        XCTAssertFalse(draft.hasBaseline)
        XCTAssertFalse(draft.canSave(isBusy: false))

        draft.collectionLoad = .failed(.offline)
        XCTAssertFalse(draft.hasCollectionBaseline)
        XCTAssertFalse(draft.canSave(isBusy: false))

        // 2. 服务端返回已收藏记录后基线就绪；在逐集观看状态尚未加载完成前修改评分与短评，不得污染逐集脏标记或触发清空
        let existing = UserCollectionBo(
            subjectId: 42,
            subjectType: .anime,
            type: .doing,
            rate: 7,
            epStatus: 12,
            comment: "初看",
            isPrivate: false
        )
        draft.collectionLoad = .ready(existing, fromCache: false)
        draft.applyCollectionBaseline(existing)
        XCTAssertTrue(draft.hasCollectionBaseline)
        XCTAssertTrue(draft.hasBaseline)
        XCTAssertTrue(draft.canSave(isBusy: false))
        XCTAssertFalse(draft.canSave(isBusy: true))
        XCTAssertEqual(draft.score, 7)

        draft.setScore(9)
        draft.setComment("神回")
        XCTAssertTrue(draft.hasEditedCollectionFields)
        XCTAssertFalse(draft.hasEditedEpisodeProgress)
        // 逐集基线尚未到位时保存，episodeTarget 必须为 nil（绝不误写 .empty）
        XCTAssertNil(draft.episodeTarget(progressUnit: .episode, mainEpisodes: episodes))

        // 3. 逐集观看状态随后返回（已看 12 集）：episodeIndex 仍应自动同步到 12，保存时 episodeTarget 为 nil
        draft.applyEpisodeBaseline(episodes: episodes, watchStates: watchedTwelve)
        XCTAssertEqual(draft.initialEpisodeIndex, 12)
        XCTAssertEqual(draft.episodeIndex, 12)
        XCTAssertEqual(draft.score, 9)
        XCTAssertEqual(draft.comment, "神回")
        XCTAssertNil(draft.episodeTarget(progressUnit: .episode, mainEpisodes: episodes))

        // 4. 用户主动步进正片进度后才产出对应 EpisodeProgressTarget（含显式归零 .empty）
        draft.setEpisodeIndex(13)
        XCTAssertTrue(draft.hasEditedEpisodeProgress)
        XCTAssertEqual(
            draft.episodeTarget(progressUnit: .episode, mainEpisodes: episodes),
            EpisodeProgressTarget.of(episodes[12])
        )

        draft.setEpisodeIndex(0)
        XCTAssertEqual(draft.episodeTarget(progressUnit: .episode, mainEpisodes: episodes), .empty)

        // 5. HTTP 404 确认未收藏（.ready(nil)）同样属于有效基线，允许新建保存
        let uncollected = CollectionEditDraftState(
            hasSubjectBaseline: true,
            collectionLoad: .ready(nil, fromCache: false)
        )
        XCTAssertTrue(uncollected.hasCollectionBaseline)
        XCTAssertNil(uncollected.existingCollection)
        XCTAssertTrue(uncollected.canSave(isBusy: false))
    }

    func testChogumiWheelSwipeMathCoversStepThresholdsTwoItemPlacementAndCircularSlots() {
        // 1. 位移阈值、速度阈值、取消保护与反向甩回防误触
        XCTAssertEqual(
            ChogumiWheelSwipeMath.resolveStepDelta(
                translationX: -110,
                velocityX: -80,
                pageWidth: 400,
                isCancelled: false
            ),
            1
        )
        XCTAssertEqual(
            ChogumiWheelSwipeMath.resolveStepDelta(
                translationX: 110,
                velocityX: 80,
                pageWidth: 400,
                isCancelled: false
            ),
            -1
        )
        XCTAssertEqual(
            ChogumiWheelSwipeMath.resolveStepDelta(
                translationX: -12,
                velocityX: -520,
                pageWidth: 400,
                isCancelled: false
            ),
            1
        )
        // 右拖一段后突然左甩回，受 reverseCancelSlack 保护应取消而非翻页
        XCTAssertEqual(
            ChogumiWheelSwipeMath.resolveStepDelta(
                translationX: 24,
                velocityX: -520,
                pageWidth: 400,
                isCancelled: false
            ),
            0
        )
        XCTAssertEqual(
            ChogumiWheelSwipeMath.resolveStepDelta(
                translationX: -150,
                velocityX: -700,
                pageWidth: 400,
                isCancelled: true
            ),
            0
        )

        // 2. 五项循环槽位：-1 / 0 / +1 全部就绪（含首尾环绕）
        let fiveSlots = ChogumiWheelSwipeMath.visibleSlots(
            for: CollectionType.wish,
            in: CollectionType.progressDisplayOrder,
            wrapsAround: true,
            pageWidth: 400,
            dragOffsetX: 0,
            reduceMotion: false
        )
        XCTAssertEqual(
            fiveSlots,
            [
                ChogumiWheelPagerSlot(item: .wish, slotIndex: 0),
                ChogumiWheelPagerSlot(item: .dropped, slotIndex: -1),
                ChogumiWheelPagerSlot(item: .doing, slotIndex: 1),
            ]
        )

        // 3. 两项排序（例如全站关键词搜索或受限排序）：按拖向动态将唯一邻页置于 +1 或 -1
        let twoItems: [SearchSort] = [.trends, .collects]
        let dragLeftSlots = ChogumiWheelSwipeMath.visibleSlots(
            for: .trends,
            in: twoItems,
            wrapsAround: true,
            pageWidth: 400,
            dragOffsetX: -30,
            reduceMotion: false
        )
        XCTAssertEqual(
            dragLeftSlots,
            [
                ChogumiWheelPagerSlot(item: .trends, slotIndex: 0),
                ChogumiWheelPagerSlot(item: .collects, slotIndex: 1),
            ]
        )
        let dragRightSlots = ChogumiWheelSwipeMath.visibleSlots(
            for: .trends,
            in: twoItems,
            wrapsAround: true,
            pageWidth: 400,
            dragOffsetX: 30,
            reduceMotion: false
        )
        XCTAssertEqual(
            dragRightSlots,
            [
                ChogumiWheelPagerSlot(item: .trends, slotIndex: 0),
                ChogumiWheelPagerSlot(item: .collects, slotIndex: -1),
            ]
        )

        // 4. 减弱动态效果或单项时仅挂载当前页 0 槽
        let reducedSlots = ChogumiWheelSwipeMath.visibleSlots(
            for: SearchSort.trends,
            in: SearchSort.allCases,
            wrapsAround: true,
            pageWidth: 400,
            dragOffsetX: -40,
            reduceMotion: true
        )
        XCTAssertEqual(reducedSlots, [ChogumiWheelPagerSlot(item: .trends, slotIndex: 0)])

        // 5. 槽位静态排位（slotBaseOffsetX）与整轨跟手位移（trackOffsetX）严格解耦，
        // 覆盖 7 日周日->周五跨两步重排（周六 -1 -> +1）、3 项循环切页与非有限/减弱动态兜底
        XCTAssertEqual(ChogumiWheelSwipeMath.slotBaseOffsetX(slotIndex: -1, pageWidth: 400, reduceMotion: false), -400)
        XCTAssertEqual(ChogumiWheelSwipeMath.slotBaseOffsetX(slotIndex: 0, pageWidth: 400, reduceMotion: false), 0)
        XCTAssertEqual(ChogumiWheelSwipeMath.slotBaseOffsetX(slotIndex: 1, pageWidth: 400, reduceMotion: false), 400)
        XCTAssertEqual(ChogumiWheelSwipeMath.slotBaseOffsetX(slotIndex: 1, pageWidth: 400, reduceMotion: true), 0)
        XCTAssertEqual(ChogumiWheelSwipeMath.slotBaseOffsetX(slotIndex: 1, pageWidth: .nan, reduceMotion: false), 0)
        XCTAssertEqual(ChogumiWheelSwipeMath.slotBaseOffsetX(slotIndex: 1, pageWidth: -10, reduceMotion: false), 0)

        XCTAssertEqual(ChogumiWheelSwipeMath.trackOffsetX(dragOffsetX: -120, reduceMotion: false), -120)
        XCTAssertEqual(ChogumiWheelSwipeMath.trackOffsetX(dragOffsetX: -120, reduceMotion: true), 0)
        XCTAssertEqual(ChogumiWheelSwipeMath.trackOffsetX(dragOffsetX: .infinity, reduceMotion: false), 0)

        // 7 日周日（7）跨两步点选周五（5）：周六（6）静态排位从 -W 切换至 +W，轨道静止在 0，
        // 全部已挂载槽位按静态排位两两互斥且离屏槽完全落在 [0, W] 视口之外
        let weekdays = Array(1...7)
        let sundaySlots = ChogumiWheelSwipeMath.visibleSlots(
            for: 7,
            in: weekdays,
            wrapsAround: true,
            pageWidth: 400,
            dragOffsetX: 0,
            reduceMotion: false
        )
        let fridaySlots = ChogumiWheelSwipeMath.visibleSlots(
            for: 5,
            in: weekdays,
            wrapsAround: true,
            pageWidth: 400,
            dragOffsetX: 0,
            reduceMotion: false
        )
        let satBefore = sundaySlots.first(where: { $0.item == 6 })
        let satAfter = fridaySlots.first(where: { $0.item == 6 })
        XCTAssertEqual(satBefore?.slotIndex, -1)
        XCTAssertEqual(satAfter?.slotIndex, 1)
        XCTAssertEqual(
            ChogumiWheelSwipeMath.slotBaseOffsetX(slotIndex: satBefore?.slotIndex ?? 0, pageWidth: 400, reduceMotion: false),
            -400
        )
        XCTAssertEqual(
            ChogumiWheelSwipeMath.slotBaseOffsetX(slotIndex: satAfter?.slotIndex ?? 0, pageWidth: 400, reduceMotion: false),
            400
        )
        let distinctFridayBases = Set(
            fridaySlots.map {
                ChogumiWheelSwipeMath.slotBaseOffsetX(slotIndex: $0.slotIndex, pageWidth: 400, reduceMotion: false)
            }
        )
        XCTAssertEqual(distinctFridayBases, [-400, 0, 400])
    }
}
