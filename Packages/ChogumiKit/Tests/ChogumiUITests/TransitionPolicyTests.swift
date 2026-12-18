import ChogumiModel
import ChogumiUI
import CoreGraphics
import SwiftUI
import XCTest

final class TransitionPolicyTests: XCTestCase {
    func testFullBleedCoverRegistersWithoutChangingInvalidRadiusFallback() {
        XCTAssertTrue(ChogumiTransitionPolicy.acceptsCardZoomSource(cornerRadius: nil))
        XCTAssertTrue(ChogumiTransitionPolicy.acceptsCardZoomSource(cornerRadius: ChogumiRadius.xl))
        for invalid: CGFloat in [0, -1, .infinity, .nan] {
            XCTAssertFalse(ChogumiTransitionPolicy.acceptsCardZoomSource(cornerRadius: invalid))
        }
    }

    func testVisibleTabRootReplacesStaleDetailAfterCoordinatorIsGone() {
        // 普通卡片 A 收起后，探索根页已可操作，但 SwiftUI 的路径仍残留 A。
        let trim = ChogumiPushZoomPopPolicy.stalePathTrimCount(
            currentPathCount: 1, dismissingTargetStackIndex: nil, fromTabRoot: true
        )
        XCTAssertEqual(trim, 0)
        XCTAssertNil(ChogumiPushZoomPopPolicy.stalePathTrimCount(
            currentPathCount: 0, dismissingTargetStackIndex: nil, fromTabRoot: true
        ))
        // 详情内继续点作品必须保留上一级，不能统一清栈。
        XCTAssertNil(ChogumiPushZoomPopPolicy.stalePathTrimCount(
            currentPathCount: 1, dismissingTargetStackIndex: nil, fromTabRoot: false
        ))
    }

    // MARK: - 1. 策略解析完整矩阵（7 种核心语义 + cardExpand 别名 x 有无源锚点 x 是否减弱动态）

    func testResolveMatrixCoversAllKindsSourcesAndMotionSettings() {
        XCTAssertEqual(ChogumiPageTransitionKind.allCases.count, 7)
        XCTAssertEqual(ChogumiPageTransitionKind.cardExpand, .push)
        XCTAssertEqual(ChogumiTransitionBehavior.allCases.count, 5)

        for kind in ChogumiPageTransitionKind.allCases {
            let expectedInteractivePop = (kind == .push || kind == .pop)
            let expectedPreservesOpacity = (kind != .topLevel)

            // 标准动态 + 无源锚点（含默认参数兼容性验证）
            let defaultNoSource = ChogumiTransitionPolicy.resolve(kind: kind, reducedMotion: false)
            let explicitNoSource = ChogumiTransitionPolicy.resolve(kind: kind, hasSource: false, reducedMotion: false)
            XCTAssertEqual(defaultNoSource, explicitNoSource)
            XCTAssertEqual(explicitNoSource.kind, kind)
            XCTAssertEqual(explicitNoSource.behavior, .systemDefault)
            XCTAssertEqual(explicitNoSource.duration, 0, accuracy: 0.0001)
            XCTAssertNil(explicitNoSource.resolvedAnimation)
            XCTAssertEqual(explicitNoSource.allowsInteractivePop, expectedInteractivePop)
            XCTAssertEqual(explicitNoSource.preservesSourceOpacity, expectedPreservesOpacity)

            // 标准动态 + 具备源锚点
            let withSource = ChogumiTransitionPolicy.resolve(kind: kind, hasSource: true, reducedMotion: false)
            XCTAssertEqual(withSource.kind, kind)
            XCTAssertEqual(withSource.duration, 0, accuracy: 0.0001)
            XCTAssertNil(withSource.resolvedAnimation)
            XCTAssertEqual(withSource.allowsInteractivePop, expectedInteractivePop)
            XCTAssertEqual(withSource.preservesSourceOpacity, expectedPreservesOpacity)
            switch kind {
            case .push, .anchoredSheet, .fullScreenCard:
                XCTAssertEqual(withSource.behavior, .zoom)
            case .mediaViewer:
                XCTAssertEqual(withSource.behavior, .heroOverlayZoom)
            case .pop, .topLevel, .sheet:
                XCTAssertEqual(withSource.behavior, .systemDefault)
            }

            // 减弱动态：无论有无源锚点，绝不返回 `.zoom` 或 `.heroOverlayZoom`
            for hasSource in [false, true] {
                let reduced = ChogumiTransitionPolicy.resolve(
                    kind: kind,
                    hasSource: hasSource,
                    reducedMotion: true
                )
                XCTAssertEqual(reduced.kind, kind)
                XCTAssertNotEqual(reduced.behavior, .zoom)
                XCTAssertNotEqual(reduced.behavior, .heroOverlayZoom)
                XCTAssertEqual(reduced.allowsInteractivePop, expectedInteractivePop)
                XCTAssertEqual(reduced.preservesSourceOpacity, expectedPreservesOpacity)

                switch kind {
                case .push, .pop, .anchoredSheet, .fullScreenCard:
                    XCTAssertEqual(reduced.behavior, .systemDefault)
                    XCTAssertEqual(reduced.duration, 0, accuracy: 0.0001)
                    XCTAssertNil(reduced.resolvedAnimation)
                case .sheet, .mediaViewer:
                    XCTAssertEqual(reduced.behavior, .reducedCrossFade)
                    XCTAssertEqual(reduced.duration, ChogumiMotion.reducedCrossFadeDuration, accuracy: 0.0001)
                    XCTAssertEqual(reduced.resolvedAnimation, ChogumiMotion.reducedCrossFade)
                case .topLevel:
                    XCTAssertEqual(reduced.behavior, .instant)
                    XCTAssertEqual(reduced.duration, 0, accuracy: 0.0001)
                    XCTAssertNil(reduced.resolvedAnimation)
                }
            }
        }
    }

    func testSpecSanitizesDurationAndMapsResolvedAnimation() {
        for behavior in ChogumiTransitionBehavior.allCases {
            let spec = ChogumiTransitionSpec(
                kind: .anchoredSheet,
                behavior: behavior,
                duration: 0.25,
                allowsInteractivePop: false,
                preservesSourceOpacity: true
            )
            if behavior == .reducedCrossFade {
                XCTAssertEqual(spec.resolvedAnimation, ChogumiMotion.reducedCrossFade)
            } else {
                XCTAssertNil(spec.resolvedAnimation)
            }
        }

        let negative = ChogumiTransitionSpec(
            kind: .sheet,
            behavior: .reducedCrossFade,
            duration: -1,
            allowsInteractivePop: false,
            preservesSourceOpacity: true
        )
        XCTAssertEqual(negative.duration, 0, accuracy: 0.0001)

        let nanDuration = ChogumiTransitionSpec(
            kind: .sheet,
            behavior: .reducedCrossFade,
            duration: .nan,
            allowsInteractivePop: false,
            preservesSourceOpacity: true
        )
        XCTAssertEqual(nanDuration.duration, 0, accuracy: 0.0001)

        let infiniteDuration = ChogumiTransitionSpec(
            kind: .sheet,
            behavior: .reducedCrossFade,
            duration: .infinity,
            allowsInteractivePop: false,
            preservesSourceOpacity: true
        )
        XCTAssertEqual(infiniteDuration.duration, 0, accuracy: 0.0001)
    }

    func testNormalizedSourceCornerRadiusFiltersInvalidValues() {
        XCTAssertNil(ChogumiTransitionPolicy.normalizedSourceCornerRadius(nil))
        XCTAssertNil(ChogumiTransitionPolicy.normalizedSourceCornerRadius(0))
        XCTAssertNil(ChogumiTransitionPolicy.normalizedSourceCornerRadius(-8))
        XCTAssertNil(ChogumiTransitionPolicy.normalizedSourceCornerRadius(.nan))
        XCTAssertNil(ChogumiTransitionPolicy.normalizedSourceCornerRadius(.infinity))
        XCTAssertNil(ChogumiTransitionPolicy.normalizedSourceCornerRadius(-.infinity))
        XCTAssertEqual(ChogumiTransitionPolicy.normalizedSourceCornerRadius(ChogumiRadius.md), 12)
        XCTAssertEqual(ChogumiTransitionPolicy.normalizedSourceCornerRadius(0.5), 0.5)
    }

    @MainActor
    func testInPlaceFadeTransitionRendersCleanly() {
        let probe = VStack(spacing: ChogumiSpacing.xs) {
            Color.clear
                .frame(width: 40, height: 24)
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
        }
        let renderer = ImageRenderer(content: probe.frame(width: 80, height: 60))
        renderer.scale = 1.0
        XCTAssertNotNil(renderer.cgImage)
    }

    // MARK: - 2. 强类型复合过渡源标识与防碰撞契约

    func testTransitionSourceIDFactoriesAndCollisionIsolation() {
        let trigger = ChogumiTransitionSourceID.sheetTrigger(surface: "explore", id: "filter")
        let detailTrigger = ChogumiTransitionSourceID.sheetTrigger(surface: "subjectDetail", id: "filter")
        let addTrigger = ChogumiTransitionSourceID.sheetTrigger(surface: "explore", id: "addModule")
        XCTAssertEqual(trigger.surface, "explore")
        XCTAssertEqual(trigger.section, "sheetTrigger")
        XCTAssertEqual(trigger.itemID, "filter")
        XCTAssertNotEqual(trigger, detailTrigger)
        XCTAssertNotEqual(trigger, addTrigger)

        let monolithSelf = ChogumiTransitionSourceID.careerMonolith(userKey: "sai")
        let monolithOther = ChogumiTransitionSourceID.careerMonolith(userKey: "other")
        XCTAssertEqual(monolithSelf.surface, "profile")
        XCTAssertEqual(monolithSelf.section, "careerMonolith")
        XCTAssertEqual(monolithSelf.itemID, "sai")
        XCTAssertNotEqual(monolithSelf, monolithOther)

        // 分隔符拼接注入不可造成字段边界碰撞
        let boundaryA = ChogumiTransitionSourceID(surface: "a:b", section: "c", itemID: "d")
        let boundaryB = ChogumiTransitionSourceID(surface: "a", section: "b:c", itemID: "d")
        XCTAssertNotEqual(boundaryA, boundaryB)

        // 全局图片查看器源标识在多表面与多帖 BBCode 间严格隔离
        let subjectCover = ChogumiTransitionSourceID.imageViewer(
            surface: "subjectDetail",
            section: "heroCover",
            itemID: "400602"
        )
        let monoPortrait = ChogumiTransitionSourceID.imageViewer(
            surface: "monoDetail",
            section: "heroPortrait",
            itemID: "character:400602"
        )
        let userAvatar = ChogumiTransitionSourceID.imageViewer(
            surface: "userProfile",
            section: "heroAvatar",
            itemID: "sai"
        )
        let groupIcon = ChogumiTransitionSourceID.imageViewer(
            surface: "groupDetail",
            section: "heroIcon",
            itemID: "boring"
        )
        let bbCodePostA = ChogumiTransitionSourceID.imageViewer(
            surface: "bbcode",
            section: "topic-post-101",
            itemID: "gallery:0"
        )
        let bbCodePostB = ChogumiTransitionSourceID.imageViewer(
            surface: "bbcode",
            section: "topic-post-102",
            itemID: "gallery:0"
        )
        let bbCodePostASecond = ChogumiTransitionSourceID.imageViewer(
            surface: "bbcode",
            section: "topic-post-101",
            itemID: "gallery:1"
        )
        XCTAssertEqual(subjectCover.surface, "subjectDetail")
        XCTAssertEqual(subjectCover.section, "heroCover")
        XCTAssertEqual(subjectCover.itemID, "400602")
        XCTAssertNotEqual(bbCodePostA, bbCodePostB)
        XCTAssertNotEqual(bbCodePostA, bbCodePostASecond)

        let uniqueSet: Set<ChogumiTransitionSourceID> = [
            trigger,
            detailTrigger,
            addTrigger,
            monolithSelf,
            monolithOther,
            boundaryA,
            boundaryB,
            subjectCover,
            monoPortrait,
            userAvatar,
            groupIcon,
            bbCodePostA,
            bbCodePostB,
            bbCodePostASecond,
        ]
        XCTAssertEqual(uniqueSet.count, 14)
    }

    func testHeroOverlayMetricsAndInitialSpringVelocity() {
        XCTAssertGreaterThan(ChogumiHeroOverlayTransitionMetrics.openDuration, 0)
        XCTAssertGreaterThan(ChogumiHeroOverlayTransitionMetrics.closeDuration, 0)
        XCTAssertEqual(
            ChogumiHeroOverlayTransitionMetrics.reducedMotionFadeDuration,
            ChogumiMotion.reducedCrossFadeDuration,
            accuracy: 1e-6
        )
        XCTAssertGreaterThan(ChogumiHeroOverlayTransitionMetrics.openChromeFadeStartFraction, 0)
        XCTAssertLessThan(ChogumiHeroOverlayTransitionMetrics.openChromeFadeStartFraction, 1)
        XCTAssertGreaterThan(ChogumiHeroOverlayTransitionMetrics.closeChromeFadeEndFraction, 0)
        XCTAssertLessThan(ChogumiHeroOverlayTransitionMetrics.closeChromeFadeEndFraction, 1)
        XCTAssertGreaterThan(ChogumiHeroOverlayTransitionMetrics.dragExitFallbackVerticalHeightRatio, 0)
        XCTAssertLessThan(ChogumiHeroOverlayTransitionMetrics.dragExitFallbackVerticalHeightRatio, 1)
        XCTAssertGreaterThan(ChogumiHeroOverlayTransitionMetrics.dragExitFallbackHorizontalMultiplier, 1)

        // 同向位移与速度：归一化正初速
        let toward = ChogumiHeroOverlayTransitionMetrics.initialSpringVelocity(
            gestureVelocity: CGPoint(x: 300, y: -600),
            distance: CGVector(dx: 100, dy: -200)
        )
        XCTAssertEqual(toward.dx, 3.0, accuracy: 1e-6)
        XCTAssertEqual(toward.dy, 3.0, accuracy: 1e-6)

        // 反向位移与速度：归一化负初速
        let away = ChogumiHeroOverlayTransitionMetrics.initialSpringVelocity(
            gestureVelocity: CGPoint(x: -250, y: 400),
            distance: CGVector(dx: 100, dy: -200)
        )
        XCTAssertEqual(away.dx, -2.5, accuracy: 1e-6)
        XCTAssertEqual(away.dy, -2.0, accuracy: 1e-6)

        // 零位移与极小位移保护：安全归零
        let zeroDist = ChogumiHeroOverlayTransitionMetrics.initialSpringVelocity(
            gestureVelocity: CGPoint(x: 1800, y: -2400),
            distance: CGVector(dx: 0, dy: 0.5)
        )
        XCTAssertEqual(zeroDist, CGVector.zero)

        // 超大速度按 maxInitialVelocity 对称钳制
        let clamped = ChogumiHeroOverlayTransitionMetrics.initialSpringVelocity(
            gestureVelocity: CGPoint(x: 5000, y: -5000),
            distance: CGVector(dx: 10, dy: 10)
        )
        XCTAssertEqual(clamped.dx, ChogumiHeroOverlayTransitionMetrics.maxInitialVelocity, accuracy: 1e-6)
        XCTAssertEqual(clamped.dy, -ChogumiHeroOverlayTransitionMetrics.maxInitialVelocity, accuracy: 1e-6)

        // 非有限输入安全归零
        let nonFinite = ChogumiHeroOverlayTransitionMetrics.initialSpringVelocity(
            gestureVelocity: CGPoint(x: CGFloat.nan, y: CGFloat.infinity),
            distance: CGVector(dx: 100, dy: CGFloat.infinity)
        )
        XCTAssertEqual(nonFinite, CGVector.zero)
    }

    // MARK: - 3. SwiftUI 锚定缩放修饰符编译与渲染冒烟测试

    @MainActor
    func testSwiftUITransitionHelpersCompileAndRenderCleanly() {
        let sourceID = ChogumiTransitionSourceID.careerMonolith(userKey: "sai")
        let sheetID = ChogumiTransitionSourceID.sheetTrigger(surface: "detail", id: "collect")

        let probe = TransitionHelpersSmokeView(sourceID: sourceID, sheetID: sheetID)
        let renderer = ImageRenderer(content: probe.frame(width: 240, height: 120))
        renderer.scale = 1.0
        XCTAssertNotNil(renderer.cgImage)
    }

    // MARK: - 4. 28pt 连续滚动顶栏标题收纳原语（ChogumiScrollTuckTitleMetrics / Model / Modifier）

    func testScrollTuckMetricsProgressAndRemainingDistanceAndEdgeGuards() {
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.bandHeight, 28, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.verticalTravel, 8, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.accessibilityVisibilityThreshold, 0.5, accuracy: 1e-6)

        // 各详情页既有显现阈值在静息 scrollOffsetY == 0 与下拉态均严格为 0，在 [threshold - 28, threshold] 内线性增至 1
        for threshold in [CGFloat(48), 74, 88, 180] {
            XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progress(scrollOffsetY: 0, threshold: threshold), 0, accuracy: 1e-6)
            XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progress(scrollOffsetY: -60, threshold: threshold), 0, accuracy: 1e-6)
            XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progress(scrollOffsetY: threshold - 28, threshold: threshold), 0, accuracy: 1e-6)
            XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progress(scrollOffsetY: threshold - 14, threshold: threshold), 0.5, accuracy: 1e-6)
            XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progress(scrollOffsetY: threshold - 7, threshold: threshold), 0.75, accuracy: 1e-6)
            XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progress(scrollOffsetY: threshold, threshold: threshold), 1, accuracy: 1e-6)
            XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progress(scrollOffsetY: threshold + 120, threshold: threshold), 1, accuracy: 1e-6)
        }

        // 几何剩余距离映射（如 SubjectDetailScreen 的 frame.maxY - threshold）
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progressFromRemainingDistance(40), 0, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progressFromRemainingDistance(28), 0, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progressFromRemainingDistance(21), 0.25, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progressFromRemainingDistance(14), 0.5, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progressFromRemainingDistance(0), 1, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progressFromRemainingDistance(-30), 1, accuracy: 1e-6)

        // NaN / 无穷大 / 非正 bandHeight 兜底保护
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progress(scrollOffsetY: .nan, threshold: 48), 0, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progress(scrollOffsetY: 48, threshold: .nan), 0, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progress(scrollOffsetY: 48, threshold: .infinity), 0, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progress(scrollOffsetY: -.infinity, threshold: 48), 0, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progress(scrollOffsetY: .infinity, threshold: 48), 1, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progressFromRemainingDistance(.nan), 0, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progressFromRemainingDistance(.infinity), 0, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progressFromRemainingDistance(-.infinity), 1, accuracy: 1e-6)

        // 非正或非有限 bandHeight 退化为确定性 0/1 阶跃
        for badBand in [CGFloat(0), -12, .nan, .infinity] {
            XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progress(scrollOffsetY: 47.9, threshold: 48, bandHeight: badBand), 0, accuracy: 1e-6)
            XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progress(scrollOffsetY: 48, threshold: 48, bandHeight: badBand), 1, accuracy: 1e-6)
            XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progressFromRemainingDistance(0.1, bandHeight: badBand), 0, accuracy: 1e-6)
            XCTAssertEqual(ChogumiScrollTuckTitleMetrics.progressFromRemainingDistance(0, bandHeight: badBand), 1, accuracy: 1e-6)
        }

        // 纵向位移与减弱动态效果归零校验
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.resolvedOffsetY(for: 0, reducedMotion: false), 8, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.resolvedOffsetY(for: 0.5, reducedMotion: false), 4, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.resolvedOffsetY(for: 1, reducedMotion: false), 0, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.resolvedOffsetY(for: -0.5, reducedMotion: false), 8, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.resolvedOffsetY(for: 1.5, reducedMotion: false), 0, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.resolvedOffsetY(for: .nan, reducedMotion: false), 8, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.resolvedOffsetY(for: 0, reducedMotion: true), 0, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.resolvedOffsetY(for: 0.5, reducedMotion: true), 0, accuracy: 1e-6)
        XCTAssertEqual(ChogumiScrollTuckTitleMetrics.resolvedOffsetY(for: 1, reducedMotion: true), 0, accuracy: 1e-6)
    }

    @MainActor
    func testScrollTuckModelQuantizationBoundarySnapAndModifierSmokeRender() {
        let model = ChogumiScrollTuckModel()
        XCTAssertEqual(model.progress, 0, accuracy: 1e-6)

        // 微小抖动（<= 0.002）不写入
        model.update(progress: 0.5)
        XCTAssertEqual(model.progress, 0.5, accuracy: 1e-6)
        model.update(progress: 0.5015)
        XCTAssertEqual(model.progress, 0.5, accuracy: 1e-6)
        model.update(progress: 0.5019)
        XCTAssertEqual(model.progress, 0.5, accuracy: 1e-6)

        // 超过 0.002 正常推进
        model.update(progress: 0.503)
        XCTAssertEqual(model.progress, 0.503, accuracy: 1e-6)

        // 抵达精确边界 0 / 1 即使步长 <= 0.002 也必须落位
        model.update(progress: 0.999)
        XCTAssertEqual(model.progress, 0.999, accuracy: 1e-6)
        model.update(progress: 1.0)
        XCTAssertEqual(model.progress, 1.0, accuracy: 1e-6)

        model.update(progress: 0.001)
        XCTAssertEqual(model.progress, 0.001, accuracy: 1e-6)
        model.update(progress: 0.0)
        XCTAssertEqual(model.progress, 0.0, accuracy: 1e-6)

        // 越界与 NaN 安全钳制
        model.update(progress: 2.5)
        XCTAssertEqual(model.progress, 1.0, accuracy: 1e-6)
        model.update(progress: .nan)
        XCTAssertEqual(model.progress, 0.0, accuracy: 1e-6)

        let renderer = ImageRenderer(
            content: VStack {
                Text(verbatim: "葬送的芙莉莲")
                    .font(ChogumiTypography.navigationTitle)
                    .chogumiScrollTuckTitle(model: model)
                Text(verbatim: "整理透视模块")
                    .font(ChogumiTypography.navigationTitle)
                    .chogumiScrollTuckTitle(model: model, forceVisible: true)
            }
            .frame(width: 200, height: 60)
        )
        renderer.scale = 1.0
        XCTAssertNotNil(renderer.cgImage)
    }

    // MARK: - 5. 首帧作品封面提示缓存（SubjectCoverHintCache）

    func testSubjectCoverHintCacheMergePreservationLRUEvictionInvalidIDAndClear() {
        let cache = SubjectCoverHintCache(capacity: 2)

        // 非法 ID（<= 0）与全空字段必须拒绝
        cache.record(subjectId: 0, coverURL: "https://lain.bgm.tv/pic/cover/l/0.jpg", displayName: "零")
        cache.record(subjectId: -5, coverURL: "https://lain.bgm.tv/pic/cover/l/neg.jpg", displayName: "负")
        cache.record(subjectId: 101, coverURL: "   ", displayName: "\n")
        XCTAssertNil(cache.hint(for: 0))
        XCTAssertNil(cache.hint(for: -5))
        XCTAssertNil(cache.hint(for: 101))

        // 合并保留：补录 displayName 不擦除既有 coverURL，反之亦然
        cache.record(subjectId: 101, coverURL: " https://lain.bgm.tv/pic/cover/l/101.jpg ", displayName: nil)
        cache.record(subjectId: 101, coverURL: nil, displayName: " 葬送的芙莉莲 ")
        XCTAssertEqual(
            cache.hint(for: 101),
            SubjectCoverHint(coverURL: "https://lain.bgm.tv/pic/cover/l/101.jpg", displayName: "葬送的芙莉莲")
        )
        cache.record(subjectId: 101, coverURL: "https://lain.bgm.tv/pic/cover/l/101_hd.jpg", displayName: "  ")
        XCTAssertEqual(
            cache.hint(for: 101),
            SubjectCoverHint(coverURL: "https://lain.bgm.tv/pic/cover/l/101_hd.jpg", displayName: "葬送的芙莉莲")
        )

        // LRU 淘汰：读取 101 刷新其热度后，写入 103 应淘汰最久未用的 102
        cache.record(subjectId: 102, coverURL: "https://lain.bgm.tv/pic/cover/l/102.jpg", displayName: "作品二")
        XCTAssertNotNil(cache.hint(for: 101))
        cache.record(subjectId: 103, coverURL: "https://lain.bgm.tv/pic/cover/l/103.jpg", displayName: "作品三")
        XCTAssertNotNil(cache.hint(for: 101))
        XCTAssertNil(cache.hint(for: 102))
        XCTAssertEqual(cache.hint(for: 103)?.displayName, "作品三")

        // clear 清空全部缓存
        cache.clear()
        XCTAssertNil(cache.hint(for: 101))
        XCTAssertNil(cache.hint(for: 103))
    }

    // MARK: - 6. 原生二级推入管线与玻璃动效令牌契约

    func testCorePushRoutesAlwaysUseSystemDefaultNavigationPipelineAndGlassMotionTokensResolveCleanly() {
        for hasSource in [false, true] {
            for reducedMotion in [false, true] {
                let spec = ChogumiTransitionPolicy.resolve(
                    kind: .cardExpand,
                    hasSource: hasSource,
                    reducedMotion: reducedMotion
                )
                let expectedBehavior: ChogumiTransitionBehavior = (hasSource && !reducedMotion) ? .zoom : .systemDefault
                XCTAssertEqual(spec.behavior, expectedBehavior)
                XCTAssertTrue(spec.allowsInteractivePop)
                XCTAssertTrue(spec.preservesSourceOpacity)
                XCTAssertNil(spec.resolvedAnimation)
            }
        }

        XCTAssertNotNil(ChogumiMotion.resolved(ChogumiMotion.glassExpandSpring, reducedMotion: false))
        XCTAssertEqual(
            ChogumiMotion.resolved(ChogumiMotion.glassExpandSpring, reducedMotion: true),
            ChogumiMotion.reducedCrossFade
        )
        XCTAssertNotNil(ChogumiMotion.resolved(ChogumiMotion.indicatorSpring, reducedMotion: false))
        XCTAssertEqual(
            ChogumiMotion.resolved(ChogumiMotion.indicatorSpring, reducedMotion: true),
            ChogumiMotion.reducedCrossFade
        )
    }

    @MainActor
    func testSubjectBottomThumbDockPreservesConstantHeightAndZoomSourceAcrossCollectedStateFlips() throws {
        let sourceID = ChogumiTransitionSourceID.sheetTrigger(surface: "subjectDetail", id: "collectionDock")
        let uncollected = SubjectThumbDockPresentation(
            subjectType: .anime,
            collectionLoad: .ready(nil, fromCache: true)
        )
        let collected = SubjectThumbDockPresentation(
            subjectType: .anime,
            collectionLoad: .ready(
                UserCollectionBo(subjectId: 400_602, subjectType: .anime, type: .doing, rate: 9),
                fromCache: true
            )
        )

        let uncollectedRenderer = ImageRenderer(
            content: ThumbDockZoomProbeView(presentation: uncollected, sourceID: sourceID)
                .frame(width: 390)
        )
        uncollectedRenderer.scale = 2.0
        let collectedRenderer = ImageRenderer(
            content: ThumbDockZoomProbeView(presentation: collected, sourceID: sourceID)
                .frame(width: 390)
        )
        collectedRenderer.scale = 2.0

        let uncollectedImg = try XCTUnwrap(uncollectedRenderer.cgImage)
        let collectedImg = try XCTUnwrap(collectedRenderer.cgImage)
        XCTAssertGreaterThan(uncollectedImg.height, 0)
        XCTAssertEqual(uncollectedImg.height, collectedImg.height)
    }

    // MARK: - 7. 零耦合分标签卡片缩放目标匹配、瞬态注册表与修饰符契约

    func testPushZoomTargetMatchingAndCardZoomSourceIDDepthAndInstanceIsolation() {
        let subjectA = ChogumiPushZoomTarget.subject(id: 400_602)
        let subjectB = ChogumiPushZoomTarget.subject(id: 326_895)
        let charA = ChogumiPushZoomTarget.mono(type: .character, id: 88_101)
        let personA = ChogumiPushZoomTarget.mono(type: .person, id: 88_101)
        let monoSeedA = ChogumiPushZoomTarget.monoSeed(id: 88_101)
        let invalidSubject = ChogumiPushZoomTarget.subject(id: 0)
        let invalidMonoSeed = ChogumiPushZoomTarget.monoSeed(id: -3)

        XCTAssertTrue(subjectA.isValid)
        XCTAssertTrue(charA.isValid)
        XCTAssertTrue(monoSeedA.isValid)
        XCTAssertFalse(invalidSubject.isValid)
        XCTAssertFalse(invalidMonoSeed.isValid)

        XCTAssertTrue(subjectA.matches(.subject(id: 400_602)))
        XCTAssertFalse(subjectA.matches(subjectB))
        XCTAssertFalse(subjectA.matches(charA))
        XCTAssertFalse(invalidSubject.matches(invalidSubject))

        // 通用人物网格种子与角色/人物详情双向匹配，但绝不误命中同 ID 作品或不同人物
        XCTAssertTrue(monoSeedA.matches(charA))
        XCTAssertTrue(monoSeedA.matches(personA))
        XCTAssertTrue(charA.matches(monoSeedA))
        XCTAssertFalse(charA.matches(personA))
        XCTAssertFalse(monoSeedA.matches(.subject(id: 88_101)))
        XCTAssertFalse(monoSeedA.matches(.mono(type: .character, id: 99_999)))

        let depth0Card1 = ChogumiTransitionSourceID.cardZoom(
            surface: "explore.posterRow",
            stackDepth: 0,
            target: subjectA,
            instanceToken: 1
        )
        let depth0Card2 = ChogumiTransitionSourceID.cardZoom(
            surface: "explore.posterRow",
            stackDepth: 0,
            target: subjectA,
            instanceToken: 2
        )
        let depth1Card1 = ChogumiTransitionSourceID.cardZoom(
            surface: "explore.posterRow",
            stackDepth: 1,
            target: subjectA,
            instanceToken: 1
        )
        let otherSurface = ChogumiTransitionSourceID.cardZoom(
            surface: "today.toWatch",
            stackDepth: 0,
            target: subjectA,
            instanceToken: 1
        )

        XCTAssertNotEqual(depth0Card1, depth0Card2)
        XCTAssertNotEqual(depth0Card1, depth1Card1)
        XCTAssertNotEqual(depth0Card1, otherSurface)
    }

    @MainActor
    func testPushZoomRegistryTouchDownConsumptionExpiryDepthNamespaceAndVoiceOverFallback() {
        let registry = ChogumiPushZoomRegistry()
        let subjectTarget = ChogumiPushZoomTarget.subject(id: 400_602)
        let sourceA = ChogumiTransitionSourceID.cardZoom(
            surface: "today.toWatch",
            stackDepth: 0,
            target: subjectTarget,
            instanceToken: 10
        )

        // 1. 一次触达仅可被消费一次，消费后立即清空
        registry.recordTouchDown(
            target: subjectTarget,
            sourceID: sourceA,
            stackDepth: 0,
            timestamp: 100.0
        )
        XCTAssertEqual(
            registry.consumeSource(
                for: subjectTarget,
                stackDepth: 0,
                now: 100.2,
                voiceOverRunningOverride: false
            ),
            sourceA
        )
        XCTAssertNil(
            registry.consumeSource(
                for: subjectTarget,
                stackDepth: 0,
                now: 100.25,
                voiceOverRunningOverride: false
            )
        )

        // 2. 超过 maxTouchAge 自动过期失效
        registry.recordTouchDown(
            target: subjectTarget,
            sourceID: sourceA,
            stackDepth: 0,
            timestamp: 200.0
        )
        XCTAssertNil(
            registry.consumeSource(
                for: subjectTarget,
                stackDepth: 0,
                now: 202.0,
                maxTouchAge: 1.5,
                voiceOverRunningOverride: false
            )
        )

        // 3. 栈深度不匹配（如递归压栈错层）必须拒绝
        registry.recordTouchDown(
            target: subjectTarget,
            sourceID: sourceA,
            stackDepth: 0,
            timestamp: 300.0
        )
        XCTAssertNil(
            registry.consumeSource(
                for: subjectTarget,
                stackDepth: 1,
                now: 300.1,
                voiceOverRunningOverride: false
            )
        )

        // 4. 目标不一致（轻触卡片 A 后点击纯文本跳转 B）立即丢弃并返回 nil
        registry.recordTouchDown(
            target: subjectTarget,
            sourceID: sourceA,
            stackDepth: 0,
            timestamp: 400.0
        )
        XCTAssertNil(
            registry.consumeSource(
                for: .subject(id: 999),
                stackDepth: 0,
                now: 400.1,
                voiceOverRunningOverride: false
            )
        )

        // 5. VoiceOver 双击激活无 touchesBegan 时，从同栈挂载卡片确定性解析
        let mountedToken = UUID()
        let monoSeed = ChogumiPushZoomTarget.monoSeed(id: 55_001)
        let monoSource = ChogumiTransitionSourceID.cardZoom(
            surface: "personGrid",
            stackDepth: 1,
            target: monoSeed,
            instanceToken: 99
        )
        registry.registerMountedCard(
            token: mountedToken,
            target: monoSeed,
            sourceID: monoSource,
            stackDepth: 1
        )
        XCTAssertNil(
            registry.consumeSource(
                for: .mono(type: .character, id: 55_001),
                stackDepth: 1,
                now: 500.0,
                voiceOverRunningOverride: false
            )
        )
        XCTAssertEqual(
            registry.consumeSource(
                for: .mono(type: .character, id: 55_001),
                stackDepth: 1,
                now: 500.0,
                voiceOverRunningOverride: true
            ),
            monoSource
        )

        registry.unregisterMountedCard(token: mountedToken)
        XCTAssertNil(
            registry.consumeSource(
                for: .mono(type: .character, id: 55_001),
                stackDepth: 1,
                now: 500.1,
                voiceOverRunningOverride: true
            )
        )
    }

    @MainActor
    func testPushZoomRegistryEnforcesStrictNamespaceIsolationCancelAndDuplicateVoiceOverGuard() throws {
        let registry = ChogumiPushZoomRegistry()
        var capturedNamespaces: (Namespace.ID, Namespace.ID)?
        let renderer = ImageRenderer(
            content: DualNamespaceCaptureView { tabA, tabB in
                capturedNamespaces = (tabA, tabB)
            }
        )
        renderer.scale = 1.0
        _ = renderer.cgImage
        let (tabANamespace, tabBNamespace) = try XCTUnwrap(capturedNamespaces)
        XCTAssertNotEqual(tabANamespace, tabBNamespace)

        let target = ChogumiPushZoomTarget.subject(id: 400_901)
        let sourceTabA = ChogumiTransitionSourceID.cardZoom(
            surface: "today.toWatch",
            stackDepth: 0,
            target: target,
            instanceToken: 101
        )
        let sourceTabADuplicate = ChogumiTransitionSourceID.cardZoom(
            surface: "today.schedule",
            stackDepth: 0,
            target: target,
            instanceToken: 102
        )

        // 1. 跨标签同 ID 同深度：在 Tab A 按下后，Tab B 消费必须返回 nil
        registry.recordTouchDown(
            target: target,
            sourceID: sourceTabA,
            stackDepth: 0,
            in: tabANamespace,
            timestamp: 10.0
        )
        XCTAssertNil(
            registry.consumeSource(
                for: target,
                stackDepth: 0,
                expectedNamespace: tabBNamespace,
                now: 10.1,
                voiceOverRunningOverride: false
            )
        )

        // 2. 同标签精确匹配 namespace 才放行；缺失 namespace 的候选在要求 expectedNamespace 时必须拒绝
        registry.recordTouchDown(
            target: target,
            sourceID: sourceTabA,
            stackDepth: 0,
            in: tabANamespace,
            timestamp: 20.0
        )
        XCTAssertEqual(
            registry.consumeSource(
                for: target,
                stackDepth: 0,
                expectedNamespace: tabANamespace,
                now: 20.1,
                voiceOverRunningOverride: false
            ),
            sourceTabA
        )
        registry.recordTouchDown(
            target: target,
            sourceID: sourceTabA,
            stackDepth: 0,
            in: nil,
            timestamp: 25.0
        )
        XCTAssertNil(
            registry.consumeSource(
                for: target,
                stackDepth: 0,
                expectedNamespace: tabANamespace,
                now: 25.1,
                voiceOverRunningOverride: false
            )
        )

        // 3. 触摸取消/拖移滚动仅清除匹配的候选，不影响后续新卡片触达
        registry.recordTouchDown(
            target: target,
            sourceID: sourceTabA,
            stackDepth: 0,
            in: tabANamespace,
            timestamp: 30.0
        )
        registry.clearTouchDown(matching: sourceTabADuplicate)
        XCTAssertEqual(
            registry.consumeSource(
                for: target,
                stackDepth: 0,
                expectedNamespace: tabANamespace,
                now: 30.1,
                voiceOverRunningOverride: false
            ),
            sourceTabA
        )
        registry.recordTouchDown(
            target: target,
            sourceID: sourceTabA,
            stackDepth: 0,
            in: tabANamespace,
            timestamp: 31.0
        )
        registry.clearTouchDown(matching: sourceTabA)
        XCTAssertNil(
            registry.consumeSource(
                for: target,
                stackDepth: 0,
                expectedNamespace: tabANamespace,
                now: 31.1,
                voiceOverRunningOverride: false
            )
        )

        // 4. VoiceOver 回退：同标签唯一匹配放行，跨标签拒绝，同栈多张重复卡片无焦点命中时回退原生
        let token1 = UUID()
        let token2 = UUID()
        registry.registerMountedCard(
            token: token1,
            target: target,
            sourceID: sourceTabA,
            stackDepth: 0,
            in: tabANamespace
        )
        XCTAssertNil(
            registry.consumeSource(
                for: target,
                stackDepth: 0,
                expectedNamespace: tabBNamespace,
                now: 40.0,
                voiceOverRunningOverride: true
            )
        )
        XCTAssertEqual(
            registry.consumeSource(
                for: target,
                stackDepth: 0,
                expectedNamespace: tabANamespace,
                now: 40.1,
                voiceOverRunningOverride: true
            ),
            sourceTabA
        )

        registry.registerMountedCard(
            token: token2,
            target: target,
            sourceID: sourceTabADuplicate,
            stackDepth: 0,
            in: tabANamespace
        )
        XCTAssertNil(
            registry.consumeSource(
                for: target,
                stackDepth: 0,
                expectedNamespace: tabANamespace,
                now: 40.2,
                voiceOverRunningOverride: true
            )
        )

        // 5. 今日五区块卡片源（today.continue / today.alsoDoing / today.friends）隔离与行内 +1 / 完成 `clearTouchDown()` 清除验证
        let continueTarget = ChogumiPushZoomTarget.subject(id: 400_902)
        let continueSource = ChogumiTransitionSourceID.cardZoom(
            surface: "today.continue",
            stackDepth: 0,
            target: continueTarget,
            instanceToken: 201
        )
        let alsoDoingSource = ChogumiTransitionSourceID.cardZoom(
            surface: "today.alsoDoing",
            stackDepth: 0,
            target: .subject(id: 400_903),
            instanceToken: 202
        )
        let friendsSource = ChogumiTransitionSourceID.cardZoom(
            surface: "today.friends",
            stackDepth: 0,
            target: .subject(id: 400_904),
            instanceToken: 203
        )
        XCTAssertNotEqual(continueSource, alsoDoingSource)
        XCTAssertNotEqual(alsoDoingSource, friendsSource)

        // 按在「继续」整行卡片内的 +1 胶囊时，`TouchDownRecognizer` 会先记录整卡按下，紧接着 `advanceEpisode()` / `markFinished()` 调用无参 `clearTouchDown()` 必须立即解除候选。
        registry.recordTouchDown(
            target: continueTarget,
            sourceID: continueSource,
            stackDepth: 0,
            in: tabANamespace,
            timestamp: 50.0
        )
        registry.clearTouchDown()
        XCTAssertNil(
            registry.consumeSource(
                for: continueTarget,
                stackDepth: 0,
                expectedNamespace: tabANamespace,
                now: 50.1,
                voiceOverRunningOverride: false
            )
        )

        // 正常点击「继续」「也在进行」「好友在看」卡片主体时，各自精确配对同栈源 ID。
        for (idx, pair) in [
            (continueTarget, continueSource),
            (.subject(id: 400_903), alsoDoingSource),
            (.subject(id: 400_904), friendsSource),
        ].enumerated() {
            let t = 60.0 + Double(idx)
            registry.recordTouchDown(
                target: pair.0,
                sourceID: pair.1,
                stackDepth: 0,
                in: tabANamespace,
                timestamp: t
            )
            XCTAssertEqual(
                registry.consumeSource(
                    for: pair.0,
                    stackDepth: 0,
                    expectedNamespace: tabANamespace,
                    now: t + 0.05,
                    voiceOverRunningOverride: false
                ),
                pair.1
            )
        }
    }

    @MainActor
    func testStageCrossfadeTokenAndCardZoomModifiersSmokeRender() {
        XCTAssertEqual(ChogumiMotion.stageCrossfade, ChogumiMotion.episodeSurfaceCrossfade)
        XCTAssertEqual(
            ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: true),
            ChogumiMotion.reducedCrossFade
        )

        let renderer = ImageRenderer(
            content: CardZoomModifiersSmokeView()
                .frame(width: 240, height: 180)
        )
        renderer.scale = 1.0
        XCTAssertNotNil(renderer.cgImage)
    }

    @MainActor
    func testTransparentCardZoomSourceAndPosterAnchorDoNotPaintStaticWhiteBox() throws {
        let backdrop = Color(red: 41.0 / 255.0, green: 18.0 / 255.0, blue: 22.0 / 255.0)
        let renderer = ImageRenderer(
            content: TransparentZoomBackdropProbeView(backdrop: backdrop)
                .frame(width: 220, height: 180)
                .environment(\.colorScheme, .light)
        )
        renderer.scale = 1.0
        let cgImage = try XCTUnwrap(renderer.cgImage)
        let width = cgImage.width
        let height = cgImage.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let ctx = try XCTUnwrap(
            CGContext(
                data: &pixels,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )
        )
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        func pixelRGB(x: Int, y: Int) -> (Int, Int, Int) {
            let offset = (y * width + x) * 4
            return (Int(pixels[offset]), Int(pixels[offset + 1]), Int(pixels[offset + 2]))
        }

        // Left card: `.chogumiCardZoomSource` with default `background: nil` over dark burgundy backdrop.
        // Center of transparent card must match backdrop (not white `#FFFFFF`).
        let leftSample = pixelRGB(x: 55, y: 90)
        XCTAssertLessThanOrEqual(abs(leftSample.0 - 41), 8, "Unexpected static background R: \(leftSample)")
        XCTAssertLessThanOrEqual(abs(leftSample.1 - 18), 8, "Unexpected static background G: \(leftSample)")
        XCTAssertLessThanOrEqual(abs(leftSample.2 - 22), 8, "Unexpected static background B: \(leftSample)")

        // Right card: `.chogumiCardZoomTouchScope` outside + `.chogumiCardZoomPosterAnchor` only on upper poster.
        // Lower transparent title strip (y = 155) must match dark burgundy backdrop.
        let rightTitleSample = pixelRGB(x: 165, y: 155)
        XCTAssertLessThanOrEqual(abs(rightTitleSample.0 - 41), 8, "Unexpected title box R: \(rightTitleSample)")
        XCTAssertLessThanOrEqual(abs(rightTitleSample.1 - 18), 8, "Unexpected title box G: \(rightTitleSample)")
        XCTAssertLessThanOrEqual(abs(rightTitleSample.2 - 22), 8, "Unexpected title box B: \(rightTitleSample)")
    }

    // MARK: - 8. 取消推入 / 退栈尾段被动穿透与过期栈槽位裁切策略

    func testPushZoomPopPolicyDismissingTargetMatrixAndStalePathTrimCount() {
        // 1. 退栈方向判定（isPopTransition）
        XCTAssertTrue(ChogumiPushZoomPopPolicy.isPopTransition(fromIndex: nil, toIndex: 0))
        XCTAssertTrue(ChogumiPushZoomPopPolicy.isPopTransition(fromIndex: nil, toIndex: 1))
        XCTAssertTrue(ChogumiPushZoomPopPolicy.isPopTransition(fromIndex: 1, toIndex: 0))
        XCTAssertTrue(ChogumiPushZoomPopPolicy.isPopTransition(fromIndex: 2, toIndex: 1))
        XCTAssertFalse(ChogumiPushZoomPopPolicy.isPopTransition(fromIndex: 0, toIndex: 1))
        XCTAssertFalse(ChogumiPushZoomPopPolicy.isPopTransition(fromIndex: 1, toIndex: 1))
        XCTAssertFalse(ChogumiPushZoomPopPolicy.isPopTransition(fromIndex: 1, toIndex: nil))
        XCTAssertFalse(ChogumiPushZoomPopPolicy.isPopTransition(fromIndex: nil, toIndex: nil))
        XCTAssertFalse(ChogumiPushZoomPopPolicy.isPopTransition(fromIndex: -1, toIndex: 0))
        XCTAssertFalse(ChogumiPushZoomPopPolicy.isPopTransition(fromIndex: 1, toIndex: -1))

        // 2. iOS 27.0.1 取消推入尾段（tc=can）：回归目标为 fromVC
        let cancelledPushRoot = ChogumiPushZoomPopPolicy.dismissingTransitionTarget(
            isInteractive: false,
            isCancelled: true,
            fromIndex: 0,
            toIndex: 1
        )
        XCTAssertEqual(cancelledPushRoot, .fromViewController(targetStackIndex: 0))
        XCTAssertEqual(cancelledPushRoot?.targetStackIndex, 0)
        XCTAssertEqual(cancelledPushRoot?.isCancelledPush, true)

        let cancelledPushNested = ChogumiPushZoomPopPolicy.dismissingTransitionTarget(
            isInteractive: false,
            isCancelled: true,
            fromIndex: 1,
            toIndex: 2
        )
        XCTAssertEqual(cancelledPushNested, .fromViewController(targetStackIndex: 1))
        XCTAssertEqual(cancelledPushNested?.isCancelledPush, true)

        let cancelledPushRemovedTo = ChogumiPushZoomPopPolicy.dismissingTransitionTarget(
            isInteractive: false,
            isCancelled: true,
            fromIndex: 0,
            toIndex: nil
        )
        XCTAssertEqual(cancelledPushRemovedTo, .fromViewController(targetStackIndex: 0))
        XCTAssertEqual(cancelledPushRemovedTo?.isCancelledPush, true)

        // 3. 常规已提交退栈尾段：回归目标为 toVC
        let committedPopRemovedFrom = ChogumiPushZoomPopPolicy.dismissingTransitionTarget(
            isInteractive: false,
            isCancelled: false,
            fromIndex: nil,
            toIndex: 0
        )
        XCTAssertEqual(committedPopRemovedFrom, .toViewController(targetStackIndex: 0))
        XCTAssertEqual(committedPopRemovedFrom?.targetStackIndex, 0)
        XCTAssertEqual(committedPopRemovedFrom?.isCancelledPush, false)

        let committedPopInStack = ChogumiPushZoomPopPolicy.dismissingTransitionTarget(
            isInteractive: false,
            isCancelled: false,
            fromIndex: 2,
            toIndex: 1
        )
        XCTAssertEqual(committedPopInStack, .toViewController(targetStackIndex: 1))

        // 4. 交互拖动中、模态弹层、正常推入与已取消退栈一律返回 nil（绝不干扰）
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.dismissingTransitionTarget(
                isInteractive: true,
                isCancelled: true,
                fromIndex: 0,
                toIndex: 1
            )
        )
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.dismissingTransitionTarget(
                isInteractive: true,
                isCancelled: false,
                fromIndex: nil,
                toIndex: 0
            )
        )
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.dismissingTransitionTarget(
                isInteractive: false,
                isCancelled: true,
                fromIndex: 0,
                toIndex: 1,
                isModalPresentation: true
            )
        )
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.dismissingTransitionTarget(
                isInteractive: false,
                isCancelled: false,
                fromIndex: nil,
                toIndex: 0,
                isModalPresentation: true
            )
        )
        // 正常推入
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.dismissingTransitionTarget(
                isInteractive: false,
                isCancelled: false,
                fromIndex: 0,
                toIndex: 1
            )
        )
        // 取消退栈（松手回弹留在详情页）
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.dismissingTransitionTarget(
                isInteractive: false,
                isCancelled: true,
                fromIndex: 1,
                toIndex: 0
            )
        )
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.dismissingTransitionTarget(
                isInteractive: false,
                isCancelled: true,
                fromIndex: nil,
                toIndex: 0
            )
        )
        // 同索引 / 非法负索引
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.dismissingTransitionTarget(
                isInteractive: false,
                isCancelled: true,
                fromIndex: 1,
                toIndex: 1
            )
        )
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.dismissingTransitionTarget(
                isInteractive: false,
                isCancelled: true,
                fromIndex: -1,
                toIndex: 1
            )
        )

        // 5. 过期栈槽位裁切计算
        XCTAssertEqual(
            ChogumiPushZoomPopPolicy.stalePathTrimCount(currentPathCount: 1, dismissingTargetStackIndex: 0),
            0
        )
        XCTAssertEqual(
            ChogumiPushZoomPopPolicy.stalePathTrimCount(currentPathCount: 2, dismissingTargetStackIndex: 1),
            1
        )
        XCTAssertEqual(
            ChogumiPushZoomPopPolicy.stalePathTrimCount(currentPathCount: 2, dismissingTargetStackIndex: 0),
            0
        )
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.stalePathTrimCount(currentPathCount: 0, dismissingTargetStackIndex: 0)
        )
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.stalePathTrimCount(currentPathCount: 1, dismissingTargetStackIndex: 1)
        )
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.stalePathTrimCount(currentPathCount: 1, dismissingTargetStackIndex: 2)
        )
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.stalePathTrimCount(currentPathCount: 1, dismissingTargetStackIndex: -1)
        )
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.stalePathTrimCount(currentPathCount: -1, dismissingTargetStackIndex: 0)
        )

        // 6. 详情页顶栏配色仅在已取色、未退场且标题收纳进入可见区（>= 0.5）时生效，顶部与退场期恒返回 nil 以防污染根页波轮
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.resolvedDetailNavigationBarColorScheme(
                hasResolvedPalette: true,
                titleTuckProgress: 0.0,
                isDisappearing: false,
                effectiveColorScheme: .dark
            )
        )
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.resolvedDetailNavigationBarColorScheme(
                hasResolvedPalette: true,
                titleTuckProgress: 0.49,
                isDisappearing: false,
                effectiveColorScheme: .dark
            )
        )
        XCTAssertEqual(
            ChogumiPushZoomPopPolicy.resolvedDetailNavigationBarColorScheme(
                hasResolvedPalette: true,
                titleTuckProgress: 0.50,
                isDisappearing: false,
                effectiveColorScheme: .dark
            ),
            .dark
        )
        XCTAssertEqual(
            ChogumiPushZoomPopPolicy.resolvedDetailNavigationBarColorScheme(
                hasResolvedPalette: true,
                titleTuckProgress: 1.0,
                isDisappearing: false,
                effectiveColorScheme: .light
            ),
            .light
        )
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.resolvedDetailNavigationBarColorScheme(
                hasResolvedPalette: true,
                titleTuckProgress: 1.0,
                isDisappearing: true,
                effectiveColorScheme: .dark
            )
        )
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.resolvedDetailNavigationBarColorScheme(
                hasResolvedPalette: false,
                titleTuckProgress: 1.0,
                isDisappearing: false,
                effectiveColorScheme: .dark
            )
        )
        XCTAssertNil(
            ChogumiPushZoomPopPolicy.resolvedDetailNavigationBarColorScheme(
                hasResolvedPalette: true,
                titleTuckProgress: .nan,
                isDisappearing: false,
                effectiveColorScheme: .dark
            )
        )
    }

    #if canImport(UIKit)
    @MainActor
    func testActiveTransitionCoordinatorReturnsNilWhenIdle() {
        let nav = UINavigationController(rootViewController: UIViewController())
        XCTAssertNil(ChogumiNavigationTransitionInspector.activeTransitionCoordinator(in: nav))
        XCTAssertNil(ChogumiNavigationTransitionInspector.activeDismissingTransition(in: nav))
    }
    #endif
}

private struct DualNamespaceCaptureView: View {
    let onCapture: (Namespace.ID, Namespace.ID) -> Void
    @Namespace private var tabA
    @Namespace private var tabB

    var body: some View {
        let _ = onCapture(tabA, tabB)
        Color.clear.frame(width: 1, height: 1)
    }
}

private struct TransparentZoomBackdropProbeView: View {
    let backdrop: Color
    @Namespace private var tabNamespace

    var body: some View {
        ZStack {
            backdrop
            HStack(spacing: 12) {
                Color.clear
                    .frame(width: 96, height: 150)
                    .chogumiCardZoomSource(
                        target: .subject(id: 500_001),
                        surface: "probe.transparentSource",
                        cornerRadius: ChogumiRadius.md
                    )

                VStack(spacing: 8) {
                    Color.blue
                        .frame(width: 96, height: 120)
                        .clipShape(RoundedRectangle(cornerRadius: ChogumiRadius.md, style: .continuous))
                        .chogumiCardZoomPosterAnchor(cornerRadius: ChogumiRadius.md)
                    Color.clear
                        .frame(width: 96, height: 32)
                }
                .chogumiCardZoomTouchScope(
                    target: .subject(id: 500_002),
                    surface: "probe.posterAnchor"
                )
            }
        }
        .environment(\.chogumiTabZoomNamespace, tabNamespace)
        .environment(\.chogumiZoomStackDepth, 0)
    }
}

private struct CardZoomModifiersSmokeView: View {
    @Namespace private var tabNamespace

    var body: some View {
        let destSourceID = ChogumiTransitionSourceID.cardZoom(
            surface: "today.toWatch",
            stackDepth: 0,
            target: .subject(id: 400_602),
            instanceToken: 1
        )
        HStack(spacing: ChogumiSpacing.sm) {
            VStack(spacing: ChogumiSpacing.xxs) {
                Color.clear.frame(width: 96, height: 136)
            }
            .chogumiCardZoomSource(
                target: .subject(id: 400_602),
                surface: "today.toWatch",
                cornerRadius: ChogumiRadius.md
            )
            .environment(\.chogumiTabZoomNamespace, tabNamespace)
            .environment(\.chogumiZoomStackDepth, 0)

            VStack(spacing: ChogumiSpacing.xxs) {
                Color.clear.frame(width: 96, height: 136)
            }
            .chogumiCardZoomSource(
                target: .monoSeed(id: 88_101),
                surface: "personGrid",
                cornerRadius: ChogumiRadius.md,
                background: ChogumiColors.canvas
            )
            .chogumiPushZoomDestination(sourceID: destSourceID, in: tabNamespace)
        }
    }
}

private struct ThumbDockZoomProbeView: View {
    let presentation: SubjectThumbDockPresentation
    let sourceID: ChogumiTransitionSourceID
    @Namespace private var namespace

    var body: some View {
        SubjectBottomThumbDockView(
            presentation: presentation,
            transitionSourceID: sourceID,
            transitionNamespace: namespace,
            onTapCollection: {}
        )
    }
}

private struct TransitionHelpersSmokeView: View {
    let sourceID: ChogumiTransitionSourceID
    let sheetID: ChogumiTransitionSourceID

    @Namespace private var cardNamespace
    @Namespace private var sheetNamespace

    var body: some View {
        VStack(spacing: ChogumiSpacing.xs) {
            Color.clear
                .frame(width: 40, height: 54)
                .chogumiZoomSource(id: sourceID, in: cardNamespace, cornerRadius: ChogumiRadius.md)
            Color.clear
                .frame(width: 40, height: 54)
                .chogumiZoomSource(id: sourceID, in: cardNamespace, cornerRadius: nil)
            Color.clear
                .frame(width: 40, height: 54)
                .chogumiZoomSource(id: nil, in: cardNamespace, cornerRadius: 0)
            Color.clear
                .frame(width: 40, height: 54)
                .chogumiAnchoredSheetTransition(
                    sourceID: sourceID,
                    in: cardNamespace,
                    kind: .fullScreenCard
                )
            Color.clear
                .frame(width: 40, height: 54)
                .chogumiAnchoredSheetTransition(
                    sourceID: sheetID,
                    in: sheetNamespace,
                    kind: .anchoredSheet
                )
        }
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button("Open", systemImage: "plus") {}
            }
            .chogumiSheetZoomSource(id: sheetID, in: sheetNamespace)
        }
    }
}
