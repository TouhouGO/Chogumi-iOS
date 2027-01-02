import ChogumiModel
@testable import ChogumiUI
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
import UniformTypeIdentifiers
import XCTest

final class ShellPrimitivesTests: XCTestCase {
    // MARK: - CoverWallLayoutEngine

    func testCoverWallLayoutEngineWrapGeometryAndDayNightTones() {
        let engine = CoverWallLayoutEngine(
            columnCount: 3,
            columnSpacing: 12,
            tileSpacing: 12,
            tileAspectRatio: 1.5,
            columnSpeeds: [20, -15, 10],
            columnInitialPhases: [-20, -60, -100]
        )

        let tileSize = engine.tileSize(forContainerWidth: 360)
        // (360 - 2 * 12) / 3 = 112
        XCTAssertEqual(tileSize.width, 112, accuracy: 0.001)
        XCTAssertEqual(tileSize.height, 168, accuracy: 0.001)
        XCTAssertEqual(engine.tileSize(forContainerWidth: 0), .zero)
        XCTAssertEqual(engine.tileSize(forContainerWidth: 360, horizontalPadding: 12).width, 104, accuracy: 0.001)

        let loop = engine.columnLoopLength(itemsPerColumn: 4, tileHeight: tileSize.height)
        XCTAssertEqual(loop, 4 * (168 + 12), accuracy: 0.001)
        XCTAssertEqual(engine.cycleCount(forContainerHeight: 400, loopLength: loop), 2)
        XCTAssertEqual(engine.cycleCount(forContainerHeight: 1500, loopLength: loop), 4)

        // 周期包装严守 (-loop, 0] 闭开区间，处理正负大数与非有限数。
        XCTAssertEqual(CoverWallLayoutEngine.wrappedOffset(rawOffset: 0, loopLength: 720), 0, accuracy: 0.001)
        XCTAssertEqual(CoverWallLayoutEngine.wrappedOffset(rawOffset: -720, loopLength: 720), 0, accuracy: 0.001)
        XCTAssertEqual(CoverWallLayoutEngine.wrappedOffset(rawOffset: 100, loopLength: 720), -620, accuracy: 0.001)
        XCTAssertEqual(CoverWallLayoutEngine.wrappedOffset(rawOffset: -800, loopLength: 720), -80, accuracy: 0.001)
        XCTAssertEqual(CoverWallLayoutEngine.wrappedOffset(rawOffset: .nan, loopLength: 720), 0)
        XCTAssertEqual(CoverWallLayoutEngine.wrappedOffset(rawOffset: 100, loopLength: 0), 0)

        for t in stride(from: -100.0, through: 250.0, by: 17.5) {
            for col in 0..<3 {
                let offset = engine.columnOffset(
                    columnIndex: col,
                    elapsedSeconds: t,
                    loopLength: loop,
                    reducedMotion: false
                )
                XCTAssertLessThanOrEqual(offset, 0)
                XCTAssertGreaterThan(offset, -loop)
            }
        }

        // 减弱动态效果开启时冻结漂移，不同时间戳保持相同初相。
        let reducedA = engine.columnOffset(columnIndex: 1, elapsedSeconds: 0, loopLength: loop, reducedMotion: true)
        let reducedB = engine.columnOffset(columnIndex: 1, elapsedSeconds: 42, loopLength: loop, reducedMotion: true)
        XCTAssertEqual(reducedA, reducedB, accuracy: 0.001)

        // 跨列分配确定且落在有效下标范围。
        for row in 0..<6 {
            for col in 0..<3 {
                let idx = engine.itemIndex(row: row, columnIndex: col, itemCount: 10)
                XCTAssertNotNil(idx)
                XCTAssertTrue((0..<10).contains(idx ?? -1))
            }
        }
        XCTAssertNil(engine.itemIndex(row: 0, columnIndex: 0, itemCount: 0))

        // 日夜占位色阶匹配 ChogumiColors（深色呈中性炭黑灰阶，严禁深蓝偏色）。
        var lightEnv = EnvironmentValues()
        lightEnv.colorScheme = .light
        var darkEnv = EnvironmentValues()
        darkEnv.colorScheme = .dark

        for idx in 0..<6 {
            let tone = CoverWallLayoutEngine.placeholderTone(at: idx)
            XCTAssertGreaterThan(tone.light.red, 0.80)
            XCTAssertGreaterThan(tone.dark.red, 0.05)
            XCTAssertLessThan(tone.dark.blue, 0.20)
            XCTAssertLessThanOrEqual(abs(tone.dark.blue - tone.dark.red), 0.025)
        }

        let resolvedTile = engine.placeholderColor(column: 1, row: 2)
        XCTAssertNotEqual(resolvedTile.resolve(in: lightEnv), resolvedTile.resolve(in: darkEnv))
    }

    // MARK: - ExpandingGlassClusterLayout & ProgressiveDefocusMetrics

    func testExpandingGlassClusterConcentricCornersOriginAndReverseStagger() {
        XCTAssertEqual(ExpandingGlassClusterLayout.primaryCornerRadius(isExpanded: false), 24)
        XCTAssertEqual(ExpandingGlassClusterLayout.primaryCornerRadius(isExpanded: true), 32)
        XCTAssertEqual(ExpandingGlassClusterLayout.primaryInnerCornerRadius(isExpanded: true, padding: 16), 16)
        XCTAssertEqual(ExpandingGlassClusterLayout.primaryInnerCornerRadius(isExpanded: true, padding: 28), 4)
        XCTAssertEqual(ExpandingGlassClusterLayout.secondaryAnchor, .bottomLeading)

        // 倒序揭示：最后一项（紧邻底部触发器）最早显示，顶部第一项延时最长。
        XCTAssertEqual(ExpandingGlassClusterLayout.reverseStaggerIndex(itemIndex: 2, totalCount: 3), 0)
        XCTAssertEqual(ExpandingGlassClusterLayout.reverseStaggerIndex(itemIndex: 1, totalCount: 3), 1)
        XCTAssertEqual(ExpandingGlassClusterLayout.reverseStaggerIndex(itemIndex: 0, totalCount: 3), 2)

        let bottomDelay = ExpandingGlassClusterLayout.reverseStaggerDelay(itemIndex: 2, totalCount: 3, reducedMotion: false)
        let topDelay = ExpandingGlassClusterLayout.reverseStaggerDelay(itemIndex: 0, totalCount: 3, reducedMotion: false)
        XCTAssertEqual(bottomDelay, 0, accuracy: 0.0001)
        XCTAssertGreaterThan(topDelay, bottomDelay)

        // 减弱动态效果开启时：全部错峰延时归零，且禁用弹窗缩放。
        for i in 0..<4 {
            XCTAssertEqual(
                ExpandingGlassClusterLayout.reverseStaggerDelay(itemIndex: i, totalCount: 4, reducedMotion: true),
                0,
                accuracy: 0.0001
            )
        }
        XCTAssertEqual(ExpandingGlassClusterLayout.secondaryScale(isExpanded: false, reducedMotion: false), 0.96, accuracy: 0.0001)
        XCTAssertEqual(ExpandingGlassClusterLayout.secondaryScale(isExpanded: true, reducedMotion: false), 1.0, accuracy: 0.0001)
        XCTAssertEqual(ExpandingGlassClusterLayout.secondaryScale(isExpanded: false, reducedMotion: true), 1.0, accuracy: 0.0001)
    }

    func testCoverWallContinuesAcrossLoginStagesAndPreservesPhaseAcrossPause() {
        // 1. 展开主登录面板、弹出次级菜单、聚焦输入框、点击登录提交在途均不得暂停背景海报墙漂移。
        XCTAssertFalse(
            CoverWallMotionPolicy.shouldPauseDrift(
                reducedMotion: false,
                isSceneActive: true,
                isPanelExpanded: false,
                isSubmitting: false
            )
        )
        XCTAssertFalse(
            CoverWallMotionPolicy.shouldPauseDrift(
                reducedMotion: false,
                isSceneActive: true,
                isPanelExpanded: true,
                isSecondaryMenuExpanded: false,
                isSubmitting: false,
                hasFocusedInput: true
            ),
            "展开登录面板或聚焦输入框时不得暂停背景封面墙动画"
        )
        XCTAssertFalse(
            CoverWallMotionPolicy.shouldPauseDrift(
                reducedMotion: false,
                isSceneActive: true,
                isPanelExpanded: true,
                isSubmitting: true,
                hasFocusedInput: false
            ),
            "点击登录提交在途期间不得暂停背景封面墙动画"
        )
        XCTAssertFalse(
            CoverWallMotionPolicy.shouldPauseDrift(
                reducedMotion: false,
                isSceneActive: true,
                isSecondaryMenuExpanded: true
            )
        )

        // 2. 开启系统「减弱动态效果」或场景退入后台时必须立即暂停漂移。
        XCTAssertTrue(CoverWallMotionPolicy.shouldPauseDrift(reducedMotion: true, isSceneActive: true))
        XCTAssertTrue(CoverWallMotionPolicy.shouldPauseDrift(reducedMotion: false, isSceneActive: false))
        XCTAssertTrue(CoverWallMotionPolicy.shouldPauseDrift(reducedMotion: false, isSceneActive: true, isExternallyPaused: true))

        // 3. CoverWallClock 在首帧（无需等待 .onAppear）即绑定起始锚点推进，且后台挂起恢复后无损承接累计相位零跳变。
        let t0 = Date(timeIntervalSince1970: 1_000)
        var clock = CoverWallClock(initiallyPaused: false, now: t0)
        XCTAssertNotNil(clock.runAnchorDate, "非暂停态初始化必须在首帧即绑定起始时间锚点")
        XCTAssertEqual(clock.elapsedSeconds(at: t0.addingTimeInterval(3.5), isPaused: false), 3.5, accuracy: 0.0001)

        // 切入后台暂停于 t0 + 3.5s
        clock.setPaused(true, now: t0.addingTimeInterval(3.5))
        XCTAssertNil(clock.runAnchorDate)
        XCTAssertEqual(clock.elapsedSeconds(at: t0.addingTimeInterval(20.0), isPaused: true), 3.5, accuracy: 0.0001)

        // 于 t0 + 20.0s 回到前台恢复：从 3.5s 连续推进，不重置回 0 也不跳变 +16.5s
        clock.setPaused(false, now: t0.addingTimeInterval(20.0))
        XCTAssertEqual(clock.elapsedSeconds(at: t0.addingTimeInterval(20.0), isPaused: false), 3.5, accuracy: 0.0001)
        XCTAssertEqual(clock.elapsedSeconds(at: t0.addingTimeInterval(22.25), isPaused: false), 5.75, accuracy: 0.0001)
    }

    @MainActor
    func testFullScreenCoverSlideUsesPhysicalViewportHeightAndClipsOverscanWithoutBleed() throws {
        // 物理全屏高度 956pt（安全区内容高度仅 860pt）：
        // progress = 0 时必须下移完整 956pt（而非仅 860pt 露出顶部 96pt 越界海报墙）；
        // progress = 0.5 时精确居中于 478pt；progress = 1 时落定于 0pt。
        XCTAssertEqual(
            CoverWallMotionPolicy.coverSlideOffsetY(progress: 0, viewportHeight: 956, fallbackHeight: 860),
            956,
            accuracy: 0.001,
            "登录页起止帧必须按完整物理视口高度位移，杜绝底部残留安全区与倾角越界海报"
        )
        XCTAssertEqual(
            CoverWallMotionPolicy.coverSlideOffsetY(progress: 0.5, viewportHeight: 956, fallbackHeight: 860),
            478,
            accuracy: 0.001
        )
        XCTAssertEqual(
            CoverWallMotionPolicy.coverSlideOffsetY(progress: 1, viewportHeight: 956, fallbackHeight: 860),
            0,
            accuracy: 0.001
        )
        XCTAssertEqual(
            CoverWallMotionPolicy.coverSlideOffsetY(progress: 0, viewportHeight: 0, fallbackHeight: 860),
            860,
            accuracy: 0.001
        )

        // ImageRenderer 逐行像素核验：含 -8 度旋转溢出海报的登录层经 .clipped() 与 FullScreenCoverSlideModifier 驱动后，
        // 在 progress = 0 全屏 0 像素泄漏，在 progress = 0.5 上半屏 y < 120 全屏 0 像素泄漏且画布与海报同步对齐 y = 120。
        func renderCoverAtProgress(_ progress: CGFloat) throws -> [UInt8] {
            let viewportW: CGFloat = 120
            let viewportH: CGFloat = 240
            let scene = ZStack(alignment: .topLeading) {
                Color(red: 0, green: 0, blue: 1) // 底层主壳纯蓝

                ZStack {
                    Color(red: 1, green: 0, blue: 0) // 登录底板纯红
                    GeometryReader { proxy in
                        Color(red: 0, green: 1, blue: 0) // 模拟 -8 度溢出海报墙纯绿
                            .frame(width: proxy.size.width + 48, height: proxy.size.height + 96)
                            .rotationEffect(.degrees(-8))
                            .position(x: proxy.size.width * 0.5, y: proxy.size.height * 0.5)
                    }
                    .clipped()
                }
                .frame(width: viewportW, height: viewportH)
                .modifier(FullScreenCoverSlideModifier(progress: progress, viewportHeight: viewportH))
            }
            .frame(width: viewportW, height: viewportH)
            .clipped()

            let renderer = ImageRenderer(content: scene)
            renderer.scale = 1.0
            let cgImage = try XCTUnwrap(renderer.cgImage)
            let w = cgImage.width
            let h = cgImage.height
            var pixels = [UInt8](repeating: 0, count: w * h * 4)
            let ctx = try XCTUnwrap(
                CGContext(
                    data: &pixels,
                    width: w,
                    height: h,
                    bitsPerComponent: 8,
                    bytesPerRow: w * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            )
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return pixels
        }

        let startPixels = try renderCoverAtProgress(0.0)
        for y in 0..<240 {
            let idx = (y * 120 + 60) * 4
            XCTAssertLessThan(startPixels[idx], 16, "progress=0 时 y=\(y) 处不得残留红底框")
            XCTAssertLessThan(startPixels[idx + 1], 16, "progress=0 时 y=\(y) 处不得提前露出溢出绿海报")
            XCTAssertGreaterThan(startPixels[idx + 2], 220, "progress=0 时全屏应完整展示底层蓝主壳")
        }

        let halfPixels = try renderCoverAtProgress(0.5)
        for y in 0..<119 {
            let idx = (y * 120 + 60) * 4
            XCTAssertLessThan(halfPixels[idx + 1], 16, "progress=0.5 时上半屏 y=\(y) 不得伸出倾角溢出海报")
            XCTAssertGreaterThan(halfPixels[idx + 2], 220)
        }
        let lowerIdx = (122 * 120 + 60) * 4
        XCTAssertGreaterThan(halfPixels[lowerIdx + 1], 200, "progress=0.5 时下半屏 y=122 处海报墙须与容器同步到位")
    }

    @MainActor
    func testFullScreenCoverSlideMatchesRestingSafeAreaLayoutZeroPixelDelta() throws {
        // 复现真机 1320×2868 录屏（f054 -> f055 与 f084 -> f085）单帧跳变与顶栏闪烁根因：
        // 外层容器带有真实系统安全区（top: 62pt, bottom: 34pt）时，过渡末帧（挂载 FullScreenCoverSlideModifier(progress: 1)）
        // 与过渡结束静息帧（SwiftUI 卸载过渡修饰器）必须在顶部 62pt 安全区及内层海报条坐标上保持 0 像素差异，严禁发生 62pt 瞬间抬升或黑条闪烁。
        let fullRect = CGRect(x: 0, y: 0, width: 120, height: 240)
        let safeRect = CGRect(x: 0, y: 62, width: 120, height: 144) // bottom safe area = 34
        let insets = CoverWallMotionPolicy.resolvedContainerSafeAreaInsets(
            fullViewportRect: fullRect,
            safeStageRect: safeRect
        )
        XCTAssertEqual(insets.top, 62, accuracy: 0.001)
        XCTAssertEqual(insets.bottom, 34, accuracy: 0.001)
        XCTAssertEqual(
            CoverWallMotionPolicy.resolvedBottomStageInset(containerBottomSafeArea: insets.bottom, effectiveKeyboardOverlap: 0),
            34,
            accuracy: 0.001
        )
        XCTAssertEqual(
            CoverWallMotionPolicy.resolvedBottomStageInset(containerBottomSafeArea: insets.bottom, effectiveKeyboardOverlap: 347),
            347,
            accuracy: 0.001
        )

        func renderOverlay(isTransitioning: Bool) throws -> [UInt8] {
            let overlayContent = ZStack(alignment: .top) {
                // 模拟 LoginCoverWallView：铺满全屏并在距海报容器顶边 20pt 处绘制亮绿横幅
                GeometryReader { proxy in
                    ZStack(alignment: .top) {
                        Color(red: 1, green: 0, blue: 0)
                        Color(red: 0, green: 1, blue: 0)
                            .frame(width: proxy.size.width, height: 16)
                            .offset(y: 20)
                    }
                }
                .clipped()
                .ignoresSafeArea()

                // 模拟前景顶栏：距系统安全区顶边 8pt
                Color.white
                    .frame(width: 40, height: 10)
                    .padding(.top, insets.top + 8)
            }

            let scene = ZStack {
                Color(red: 0, green: 0, blue: 1)
                    .ignoresSafeArea()

                if isTransitioning {
                    overlayContent
                        .modifier(
                            FullScreenCoverSlideModifier(
                                progress: 1.0,
                                viewportHeight: fullRect.height
                            )
                        )
                        .ignoresSafeArea(.container)
                } else {
                    overlayContent
                        .ignoresSafeArea(.container)
                }
            }
            .safeAreaPadding(EdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0))
            .frame(width: fullRect.width, height: fullRect.height)

            let renderer = ImageRenderer(content: scene)
            renderer.scale = 1.0
            let cgImage = try XCTUnwrap(renderer.cgImage)
            let w = cgImage.width
            let h = cgImage.height
            var pixels = [UInt8](repeating: 0, count: w * h * 4)
            let ctx = try XCTUnwrap(
                CGContext(
                    data: &pixels,
                    width: w,
                    height: h,
                    bitsPerComponent: 8,
                    bytesPerRow: w * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            )
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return pixels
        }

        let transitionEndPixels = try renderOverlay(isTransitioning: true)
        let restingPixels = try renderOverlay(isTransitioning: false)

        // 校验顶部安全区 y = 10 处在过渡末帧已完整覆盖红海报底板而非透出底层蓝壳（G/B 通道不得为纯蓝）
        let topSafeIdx = (10 * 120 + 60) * 4
        XCTAssertGreaterThan(
            transitionEndPixels[topSafeIdx],
            200,
            "过渡末帧（progress=1.0）顶部安全区 y=10 必须已被海报墙完整覆盖，不得露出底层主壳导致静息帧闪烁"
        )
        XCTAssertEqual(
            transitionEndPixels,
            restingPixels,
            "FullScreenCoverSlideModifier(progress=1.0) 与卸载修饰器后的静息帧必须逐像素 100% 一致，严禁发生 62pt 瞬间抬升跳变"
        )
    }

    func testLoginKeyboardOverlapStateAbsorbsResponderBounceAndSmoothsInputMethodTransitions() {
        var state = LoginKeyboardOverlapState()

        // 1. 初始聚焦密码框，软键盘从 0pt 单步平滑升至 326pt。
        state.noteFieldFocused()
        XCTAssertEqual(state.ingestRawOverlap(326, now: 0.0000), .smoothPresent)
        XCTAssertEqual(state.effectiveOverlap, 326, accuracy: 0.001)

        // 2. 复现真机录屏 Tap 1（t = 0.4833s..0.5167s 密码切邮箱）：
        // 系统拆下旧 AutoFill 栏导致第 30、31 帧底距瞬降 -27pt 至 299pt，第 32 帧（+33.4ms）重装回到 326pt；
        // 稳定器必须全程锁死 effectiveOverlap == 326pt（0.00pt 抖动），且回弹后作废挂起世代。
        XCTAssertEqual(state.ingestRawOverlap(299, now: 0.4833), .immediate)
        XCTAssertEqual(
            state.effectiveOverlap,
            326,
            accuracy: 0.001,
            "焦点切换拆装 AutoFill 栏的 2 帧 -27pt 瞬态塌陷不得传递至登录卡片"
        )
        let firstDropGen = state.pendingSettleGeneration
        XCTAssertEqual(state.pendingSettledOverlap, 299)

        XCTAssertEqual(state.ingestRawOverlap(299, now: 0.5000), .immediate)
        XCTAssertEqual(state.effectiveOverlap, 326, accuracy: 0.001)

        XCTAssertEqual(state.ingestRawOverlap(326, now: 0.5167), .immediate)
        XCTAssertEqual(state.effectiveOverlap, 326, accuracy: 0.001)
        XCTAssertNil(state.pendingSettledOverlap)
        XCTAssertFalse(state.settlePendingDrop(generation: firstDropGen), "AutoFill 栏已回弹，过期世代计时器不得再生效")

        // 3. 复现真机录屏 Tap 2（t = 1.1000s..1.1333s 邮箱切密码）：再次零位移吸收 -27pt -> +27pt 抖动。
        XCTAssertEqual(state.ingestRawOverlap(299, now: 1.1000), .immediate)
        XCTAssertEqual(state.effectiveOverlap, 326, accuracy: 0.001)
        XCTAssertEqual(state.ingestRawOverlap(299, now: 1.1167), .immediate)
        XCTAssertEqual(state.effectiveOverlap, 326, accuracy: 0.001)
        XCTAssertEqual(state.ingestRawOverlap(326, now: 1.1333), .immediate)
        XCTAssertEqual(state.effectiveOverlap, 326, accuracy: 0.001)

        // 4. 复现真机录屏 Tap 3（t = 1.6667s 密码切验证码，切换至带工具栏的第三方输入法 +25pt 至 351pt）：
        // 键盘此前已静息 0.53s，突发抬升返回 .smoothStep 以平滑过渡而非单帧硬跳。
        XCTAssertEqual(state.ingestRawOverlap(351, now: 1.6667), .smoothStep)
        XCTAssertEqual(state.effectiveOverlap, 351, accuracy: 0.001)

        // 5. 反向从第三方输入法（351pt）切回系统邮箱键盘（先瞬跌 299pt 再落于 326pt）：
        // 观察窗内不跟跌至 299pt，待 120ms 到期后一次性平滑落位至 326pt。
        XCTAssertEqual(state.ingestRawOverlap(299, now: 2.2000), .immediate)
        XCTAssertEqual(state.effectiveOverlap, 351, accuracy: 0.001)
        XCTAssertEqual(state.ingestRawOverlap(326, now: 2.2333), .immediate)
        XCTAssertEqual(state.effectiveOverlap, 351, accuracy: 0.001)
        let settleGen = state.pendingSettleGeneration
        XCTAssertTrue(state.settlePendingDrop(generation: settleGen))
        XCTAssertEqual(state.effectiveOverlap, 326, accuracy: 0.001)

        // 6. 显式调用收起键盘（点击背景 / 取消 / 提交）：零延迟立即释放底距。
        state.markExplicitDismiss()
        XCTAssertEqual(state.ingestRawOverlap(0, now: 2.8000), .smoothDismiss)
        XCTAssertEqual(state.effectiveOverlap, 0, accuracy: 0.001)
    }

    func testLoginKeyboardOverlapStateSmoothlyPresentsFromRestAndTracksInteractiveDrag() {
        var state = LoginKeyboardOverlapState()
        state.noteFieldFocused()

        // 1. 从静止 0pt 点击输入框单步升起软键盘（0 -> 336pt）：
        // 严禁返回 .immediate（否则 transaction.animation = nil 导致登录卡第 0 帧瞬移 336pt 脱离软键盘升起曲线）。
        let presentTransition = state.ingestRawOverlap(336, now: 0.1000)
        XCTAssertNotEqual(
            presentTransition,
            .immediate,
            "从 0pt 点击输入框唤起软键盘的单步抬升必须驱动平滑入场动画，不得以 .immediate 单帧硬跳"
        )
        XCTAssertEqual(state.effectiveOverlap, 336, accuracy: 0.001)

        // 2. 交互式下滑收键盘（scrollDismissesKeyboard(.interactively) 连续多帧单调递减 336 -> 312 -> 284）：
        // 首帧小幅回落进入瞬态观察，但紧接下一帧继续单调下滑时必须立即释放 1:1 跟手，不得卡死在 336pt 形成 80pt 死区。
        _ = state.ingestRawOverlap(312, now: 0.6000)
        let dragTransition = state.ingestRawOverlap(284, now: 0.6167)
        XCTAssertEqual(dragTransition, .immediate)
        XCTAssertEqual(
            state.effectiveOverlap,
            284,
            accuracy: 0.001,
            "连续多帧交互式下滑收起软键盘必须立即释放 effectiveOverlap 1:1 跟手，不得滞留在初始高度"
        )

        // 3. 场景失活（切换应用 / 下拉通知或控制中心）：resetForSceneDeactivation() 立即清零重叠高度并作废未到期防抖世代，
        // 切回应用再次点击输入框时仍能从 0pt 平滑触发 .smoothPresent。
        _ = state.ingestRawOverlap(260, now: 1.0000)
        let staleGen = state.pendingSettleGeneration
        state.resetForSceneDeactivation()
        XCTAssertEqual(state.effectiveOverlap, 0, accuracy: 0.001)
        XCTAssertEqual(state.rawOverlap, 0, accuracy: 0.001)
        XCTAssertNil(state.pendingSettledOverlap)
        XCTAssertFalse(state.settlePendingDrop(generation: staleGen), "场景失活前的挂起防抖世代在切回后必须失效")

        state.noteFieldFocused()
        XCTAssertEqual(state.ingestRawOverlap(347, now: 3.5000), .smoothPresent)
        XCTAssertEqual(state.effectiveOverlap, 347, accuracy: 0.001)
    }

    func testExpandingGlassClusterDisablesContainerInteractiveBounceWhenExpandedAndSeparatesMergeSpacing() {
        // 折叠为单按钮时启用交互反馈；展开为含输入框的登录表单时必须禁用容器级 .interactive()，杜绝点按输入框时整张卡片弹跳抖动。
        XCTAssertTrue(ExpandingGlassClusterLayout.isPrimarySurfaceInteractive(isExpanded: false))
        XCTAssertFalse(
            ExpandingGlassClusterLayout.isPrimarySurfaceInteractive(isExpanded: true),
            "展开态表单容器必须禁用 .interactive() 玻璃弹性形变以消除点击输入框抖动"
        )
        XCTAssertFalse(
            ExpandingGlassClusterLayout.isSecondaryMenuSurfaceInteractive,
            "多行次级菜单容器必须禁用容器级 .interactive() 形变"
        )

        // GlassEffectContainer 融合距离阈值必须严格小于 HStack 静息间距（至少留 4pt 安全余量），防止按压左侧取消钮与右侧登录卡发生 SDF 黏连抖动。
        let mergeSpacing = ExpandingGlassClusterLayout.resolvedGlassMergeSpacing(itemSpacing: 12)
        XCTAssertEqual(mergeSpacing, 8, accuracy: 0.0001)
        XCTAssertLessThanOrEqual(mergeSpacing, 12 - ChogumiSpacing.xxs)

        let tightMerge = ExpandingGlassClusterLayout.resolvedGlassMergeSpacing(itemSpacing: 6, preferredMergeSpacing: 8)
        XCTAssertEqual(tightMerge, 2, accuracy: 0.0001)
        XCTAssertEqual(ExpandingGlassClusterLayout.resolvedGlassMergeSpacing(itemSpacing: 3), 0, accuracy: 0.0001)
    }

    @MainActor
    func testExpandingGlassMenuReservesSpaceAbovePrimaryButton() throws {
        let tallTriggerHeight: CGFloat = 240
        for width: CGFloat in [320, 408] {
            func renderedHeight(menuIsOpen: Bool) throws -> CGFloat {
                let cluster = ExpandingGlassActionCluster(
                    isPrimaryExpanded: .constant(false),
                    isSecondaryExpanded: .constant(menuIsOpen),
                    secondaryItems: [
                        ExpandingGlassMenuItem(id: "browser", title: "浏览器授权", action: {}),
                        ExpandingGlassMenuItem(id: "token", title: "Access Token", action: {}),
                    ],
                    primaryTrigger: { Color.blue.frame(height: tallTriggerHeight) },
                    primaryPanel: { _ in EmptyView() }
                )
                .frame(width: width)
                let renderer = ImageRenderer(content: cluster)
                return CGFloat(try XCTUnwrap(renderer.cgImage).height)
            }

            let closed = try renderedHeight(menuIsOpen: false)
            let opened = try renderedHeight(menuIsOpen: true)
            XCTAssertEqual(closed, tallTriggerHeight, accuracy: 1)
            XCTAssertGreaterThan(opened, closed + ExpandingGlassClusterLayout.defaultItemSpacing,
                                 "菜单必须在登录按钮上方占据空间，宽度 \(width)")
        }
    }

    @MainActor
    func testIntrinsicHeightScrollLayoutHugsContentWhenRoomyAndClampsWhenKeyboardShrinksViewport() throws {
        // 表单内容总高 = 260pt：
        // - 在常规 640pt 可用高度下必须精确收紧为 260pt（零多余空白撑高）；
        // - 在软键盘 + 报错横幅压缩至 210pt 可用高度下必须钳制为 210pt（零越界顶撞顶部栏，且保持同一棵 ScrollView 身份）。
        func measureRenderedHeight(proposedContainerHeight: CGFloat) throws -> CGFloat {
            let probe = VStack(spacing: 0) {
                Spacer(minLength: 0)

                IntrinsicHeightScrollLayout {
                    ScrollView(.vertical) {
                        Color.blue.frame(width: 280, height: 260)
                    }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                }
                .background(Color.red)
            }
            .frame(width: 320, height: proposedContainerHeight)

            let renderer = ImageRenderer(content: probe)
            renderer.scale = 1.0
            let cgImage = try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(cgImage.height, Int(proposedContainerHeight))

            let width = cgImage.width
            let height = cgImage.height
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let context = try XCTUnwrap(
                CGContext(
                    data: &pixels,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            )
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

            var nonTransparentRows = 0
            let centerX = width / 2
            for y in 0..<height {
                let alpha = pixels[(y * width + centerX) * 4 + 3]
                if alpha > 16 {
                    nonTransparentRows += 1
                }
            }
            return CGFloat(nonTransparentRows)
        }

        let roomyHeight = try measureRenderedHeight(proposedContainerHeight: 640)
        XCTAssertEqual(roomyHeight, 260, accuracy: 1.0, "充裕视口下应精确贴合 260pt 表单固有高度而不被 ScrollView 撑满 640pt")

        let keyboardCompressedHeight = try measureRenderedHeight(proposedContainerHeight: 210)
        XCTAssertEqual(keyboardCompressedHeight, 210, accuracy: 1.0, "软键盘收紧视口下应精确钳制在 210pt 上限内而不溢出顶栏")
    }

    func testProgressiveDefocusMetricsAndReducedMotionScaleSuppression() {
        let rest = ProgressiveDefocusMetrics.resolve(progress: 0, reducedMotion: false)
        XCTAssertEqual(rest.blurRadius, 0, accuracy: 0.001)
        XCTAssertEqual(rest.scale, 1.0, accuracy: 0.001)
        XCTAssertEqual(rest.dimOpacity, 0, accuracy: 0.001)

        let mid = ProgressiveDefocusMetrics.resolve(
            progress: 0.5,
            maxBlurRadius: 12,
            targetScale: 0.96,
            maxDimOpacity: 0.16,
            reducedMotion: false
        )
        XCTAssertEqual(mid.blurRadius, 6, accuracy: 0.001)
        XCTAssertEqual(mid.scale, 0.98, accuracy: 0.001)
        XCTAssertEqual(mid.dimOpacity, 0.08, accuracy: 0.001)

        let clamped = ProgressiveDefocusMetrics.resolve(
            progress: 2.5,
            maxBlurRadius: 12,
            targetScale: 0.96,
            maxDimOpacity: 0.16,
            reducedMotion: false
        )
        XCTAssertEqual(clamped.blurRadius, 12, accuracy: 0.001)
        XCTAssertEqual(clamped.scale, 0.96, accuracy: 0.001)
        XCTAssertEqual(clamped.dimOpacity, 0.16, accuracy: 0.001)

        let reduced = ProgressiveDefocusMetrics.resolve(
            progress: 1.0,
            maxBlurRadius: 12,
            targetScale: 0.96,
            maxDimOpacity: 0.16,
            reducedMotion: true
        )
        XCTAssertEqual(reduced.blurRadius, 12, accuracy: 0.001)
        XCTAssertEqual(reduced.scale, 1.0, accuracy: 0.001)
        XCTAssertEqual(reduced.dimOpacity, 0.16, accuracy: 0.001)
    }

    // MARK: - DecodedRawDataImage & View Smoke Initializers

    func testDecodedRawDataImageDecodeHelperSupportsAnimatedGIFAndRejectsEmpty() async throws {
        let nilDecoded = await DecodedRawDataImage<Image, Color>.decode(data: nil)
        XCTAssertNil(nilDecoded)

        let emptyDecoded = await DecodedRawDataImage<Image, Color>.decode(data: Data())
        XCTAssertNil(emptyDecoded)

        let frame0 = try makeSolidCGImage(width: 2, height: 2, r: 220, g: 50, b: 50)
        let frame1 = try makeSolidCGImage(width: 2, height: 2, r: 50, g: 120, b: 220)
        let gifData = try encodeGIF(frames: [(frame0, 0.06), (frame1, 0.08)])

        let decoded = await DecodedRawDataImage<Image, Color>.decode(data: gifData)
        guard case .animated(let frames, _)? = decoded else {
            return XCTFail("多帧 GIF 字节应解码为动图")
        }
        XCTAssertEqual(frames.count, 2)

        let cancelledTask = Task {
            await DecodedRawDataImage<Image, Color>.decode(data: gifData)
        }
        cancelledTask.cancel()
        let cancelledResult = await cancelledTask.value
        XCTAssertNil(cancelledResult)
    }

    @MainActor
    func testPublicShellPrimitiveViewInitializersAndSubjectPosterPlaceholderCompileCleanly() {
        _ = DecodedRawDataImage(data: Data([1, 2, 3])) { image in
            image.resizable()
        } placeholder: {
            Color.clear
        }

        let poster = SubjectPoster(
            rawURL: "poster.jpg",
            quality: .auto,
            cornerRadius: ChogumiRadius.md,
            showsBorder: true,
            maxPixelSize: 400,
            placeholderColor: ChogumiColors.surface
        )
        XCTAssertNotNil(poster.placeholderColor)

        _ = ExpandingGlassActionCluster(
            isPrimaryExpanded: .constant(false),
            secondaryItems: [
                ExpandingGlassMenuItem(id: "direct", title: "直连模式", systemImage: "network", action: {})
            ],
            primaryTrigger: {
                Text(verbatim: "登录账号")
                    .font(ChogumiTypography.actionPrimary)
            },
            primaryPanel: { innerRadius in
                Text(verbatim: "输入凭据")
                    .font(ChogumiTypography.body)
                    .padding()
                    .background(ChogumiColors.elevated, in: ChogumiCornerShape(radius: innerRadius))
            }
        )

        _ = Color.clear
            .progressiveDefocus(true)
            .progressiveDefocus(progress: 0.5)
            .progressiveDefocus(progress: 0.35, animatesChanges: false)
    }

    func testFloatingTabBarPreservesWindowWidthForPages() {
        for width in [UserInterfaceSizeClass.regular, .compact] {
            let pad = ChogumiTabWidthOverrides(isPad: true, windowWidth: width)
            XCTAssertEqual(pad.tabBar, .compact)
            XCTAssertEqual(pad.content, width)

            let phone = ChogumiTabWidthOverrides(isPad: false, windowWidth: width)
            XCTAssertNil(phone.tabBar)
            XCTAssertNil(phone.content)
        }
    }

    // MARK: - ChogumiNavigationTitlePolicy & ChogumiDetachedTabSyncPolicy

    func testNavigationTitlePolicyAlwaysYieldsNonEmptyFallback() {
        XCTAssertEqual(ChogumiNavigationTitlePolicy.resolve("葬送的芙莉莲", fallback: "作品详情"), "葬送的芙莉莲")
        XCTAssertEqual(ChogumiNavigationTitlePolicy.resolve("  芙莉莲  ", fallback: "作品详情"), "芙莉莲")
        XCTAssertEqual(ChogumiNavigationTitlePolicy.resolve("", fallback: "作品详情"), "作品详情")
        XCTAssertEqual(ChogumiNavigationTitlePolicy.resolve("   \n\t ", fallback: "目录详情"), "目录详情")
        XCTAssertEqual(ChogumiNavigationTitlePolicy.resolve(nil, fallback: "话题"), "话题")
    }

    func testDetachedTabSyncPolicyUpdatesInPlaceBetweenSearchAndCompose() {
        enum Tab: Equatable { case today, explore, progress, circle }
        enum Action: Equatable { case none, search, circleCompose }
        let allTabs: [Tab] = [.today, .explore, .progress, .circle]
        let focusTabs: [Tab] = [.today, .explore, .progress]

        // 首次装配关闭动画
        XCTAssertEqual(
            ChogumiDetachedTabSyncPolicy.resolveUpdate(
                previousTabIds: [],
                desiredTabIds: allTabs,
                previousHasDetachedTab: nil,
                desiredHasDetachedTab: false,
                previousAction: Optional<Action>.none,
                desiredAction: Action.none,
                animated: true
            ),
            .rebuildTabs(animated: false)
        )

        // 今日 -> 探索：分离浮钮从无到有，执行结构性批处理重建
        XCTAssertEqual(
            ChogumiDetachedTabSyncPolicy.resolveUpdate(
                previousTabIds: allTabs,
                desiredTabIds: allTabs,
                previousHasDetachedTab: false,
                desiredHasDetachedTab: true,
                previousAction: Action.none,
                desiredAction: Action.search,
                animated: true
            ),
            .rebuildTabs(animated: true)
        )

        // 探索 -> 进度：同为搜索，无变更
        XCTAssertEqual(
            ChogumiDetachedTabSyncPolicy.resolveUpdate(
                previousTabIds: allTabs,
                desiredTabIds: allTabs,
                previousHasDetachedTab: true,
                desiredHasDetachedTab: true,
                previousAction: Action.search,
                desiredAction: Action.search,
                animated: true
            ),
            .noChange
        )

        // 进度 -> 圈子：搜索切撰写，原地更新外观而不重建 setTabs
        XCTAssertEqual(
            ChogumiDetachedTabSyncPolicy.resolveUpdate(
                previousTabIds: allTabs,
                desiredTabIds: allTabs,
                previousHasDetachedTab: true,
                desiredHasDetachedTab: true,
                previousAction: Action.search,
                desiredAction: Action.circleCompose,
                animated: true
            ),
            .updateDetachedAppearanceInPlace
        )

        // 圈子 -> 探索：撰写切搜索，原地更新外观而不重建 setTabs
        XCTAssertEqual(
            ChogumiDetachedTabSyncPolicy.resolveUpdate(
                previousTabIds: allTabs,
                desiredTabIds: allTabs,
                previousHasDetachedTab: true,
                desiredHasDetachedTab: true,
                previousAction: Action.circleCompose,
                desiredAction: Action.search,
                animated: true
            ),
            .updateDetachedAppearanceInPlace
        )

        // 圈子 -> 今日：分离浮钮从有到无，执行结构性批处理重建
        XCTAssertEqual(
            ChogumiDetachedTabSyncPolicy.resolveUpdate(
                previousTabIds: allTabs,
                desiredTabIds: allTabs,
                previousHasDetachedTab: true,
                desiredHasDetachedTab: false,
                previousAction: Action.circleCompose,
                desiredAction: Action.none,
                animated: true
            ),
            .rebuildTabs(animated: true)
        )

        // 专注模式关闭社区标签：根标签集合变化，执行结构性批处理重建
        XCTAssertEqual(
            ChogumiDetachedTabSyncPolicy.resolveUpdate(
                previousTabIds: allTabs,
                desiredTabIds: focusTabs,
                previousHasDetachedTab: true,
                desiredHasDetachedTab: true,
                previousAction: Action.circleCompose,
                desiredAction: Action.search,
                animated: true
            ),
            .rebuildTabs(animated: true)
        )
    }

    func testRootTabBarSafeAreaPolicyLocksCenteredStageAcrossSubpagePushAndDeferredPopReveal() {
        var baseline = ChogumiRootTabBarSafeAreaBaseline()

        // 1. 根标签静息态（iPhone Pro Max：Home Indicator 34pt + UITabBar 49.33pt = 83.33pt）建立基线，补偿为 0。
        baseline = ChogumiRootTabBarSafeAreaPolicy.updatedBaseline(
            current: baseline,
            observedBottomSafeArea: 83.333,
            deviceBottomSafeArea: 34.0,
            viewportHeight: 956.0,
            dynamicTypeSize: .large,
            isTabBarHidden: false,
            hasPushedSubpage: false,
            tabReplacesTabBarInPlace: false
        )
        XCTAssertEqual(baseline.restingBottomSafeArea, 83.333, accuracy: 0.001)
        XCTAssertEqual(
            ChogumiRootTabBarSafeAreaPolicy.compensation(
                restingBottomSafeArea: baseline.restingBottomSafeArea,
                observedBottomSafeArea: 83.333,
                isTabBarHidden: false,
                hasPushedSubpage: false,
                tabReplacesTabBarInPlace: false
            ),
            0,
            accuracy: 0.001
        )

        // 2. 下滑列表触发系统 tabBarMinimizeBehavior = .onScrollDown 缩至 58pt 时，不得覆盖完整静息基线，且常规态不强加补偿。
        baseline = ChogumiRootTabBarSafeAreaPolicy.updatedBaseline(
            current: baseline,
            observedBottomSafeArea: 58.0,
            deviceBottomSafeArea: 34.0,
            viewportHeight: 956.0,
            dynamicTypeSize: .large,
            isTabBarHidden: false,
            hasPushedSubpage: false,
            tabReplacesTabBarInPlace: false
        )
        XCTAssertEqual(baseline.restingBottomSafeArea, 83.333, accuracy: 0.001)

        // 3. 从侧栏点击「设置」推入二级页：底栏收起使宿主底部安全区骤降至 34pt，策略立即补偿 +49.333pt，且不污染基线。
        baseline = ChogumiRootTabBarSafeAreaPolicy.updatedBaseline(
            current: baseline,
            observedBottomSafeArea: 34.0,
            deviceBottomSafeArea: 34.0,
            viewportHeight: 956.0,
            dynamicTypeSize: .large,
            isTabBarHidden: true,
            hasPushedSubpage: true,
            tabReplacesTabBarInPlace: false
        )
        XCTAssertEqual(baseline.restingBottomSafeArea, 83.333, accuracy: 0.001)
        let pushComp = ChogumiRootTabBarSafeAreaPolicy.compensation(
            restingBottomSafeArea: baseline.restingBottomSafeArea,
            observedBottomSafeArea: 34.0,
            isTabBarHidden: true,
            hasPushedSubpage: true,
            tabReplacesTabBarInPlace: false
        )
        XCTAssertEqual(pushComp, 49.333, accuracy: 0.001)
        XCTAssertEqual(34.0 + pushComp, 83.333, accuracy: 0.001)

        // 4. 从「设置」返回「进度」转场中段（hasPushedSubpage 已变回 false，但底栏等待 transitionCoordinator 尚未恢复）：
        // 必须持续维持 +49.333pt 补偿，杜绝中间「同步你的追番与收藏」下坠 +24.67pt 再单帧弹回。
        let midPopComp = ChogumiRootTabBarSafeAreaPolicy.compensation(
            restingBottomSafeArea: baseline.restingBottomSafeArea,
            observedBottomSafeArea: 34.0,
            isTabBarHidden: true,
            hasPushedSubpage: false,
            tabReplacesTabBarInPlace: false
        )
        XCTAssertEqual(midPopComp, 49.333, accuracy: 0.001)
        XCTAssertEqual(34.0 + midPopComp, 83.333, accuracy: 0.001)

        // 5. transitionCoordinator 结束恢复底栏（observed 回到 83.333pt）：无论 isTabBarHidden 是否同帧翻转，总底部安全区恒为 83.333pt。
        let revealSameTurnComp = ChogumiRootTabBarSafeAreaPolicy.compensation(
            restingBottomSafeArea: baseline.restingBottomSafeArea,
            observedBottomSafeArea: 83.333,
            isTabBarHidden: true,
            hasPushedSubpage: false,
            tabReplacesTabBarInPlace: false
        )
        XCTAssertEqual(revealSameTurnComp, 0, accuracy: 0.001)
        let settledComp = ChogumiRootTabBarSafeAreaPolicy.compensation(
            restingBottomSafeArea: baseline.restingBottomSafeArea,
            observedBottomSafeArea: 83.333,
            isTabBarHidden: false,
            hasPushedSubpage: false,
            tabReplacesTabBarInPlace: false
        )
        XCTAssertEqual(settledComp, 0, accuracy: 0.001)

        // 6. 进度页行内搜索与探索页模块整理主动接管底栏时，补偿必须归零避免抬高拇指搜索坞或整理列表。
        XCTAssertEqual(
            ChogumiRootTabBarSafeAreaPolicy.compensation(
                restingBottomSafeArea: baseline.restingBottomSafeArea,
                observedBottomSafeArea: 34.0,
                isTabBarHidden: true,
                hasPushedSubpage: false,
                tabReplacesTabBarInPlace: true
            ),
            0,
            accuracy: 0.001
        )
    }

    func testFormFieldConfigurationKeyboardBottomOverlapAndResponderHandoff() {
        // 1. 单实例原生表单输入框配置：密文字段经 masksTextVisually 原地视觉掩码（底层 UITextField 永不开 isSecureTextEntry），
        // 全部凭据字段关闭预测、抑制 iOS 27.2+ 密码自动填充启发式（映射为 .oneTimeCode），且不使用 asciiCapable / textInputMode 强切。
        let emailCfg = ChogumiFormFieldConfiguration.resolve(.email)
        XCTAssertFalse(emailCfg.masksTextVisually)
        XCTAssertTrue(emailCfg.disablesPredictiveTraits)
        XCTAssertFalse(emailCfg.usesMonospacedDigits)
        XCTAssertTrue(emailCfg.suppressesPasswordAutoFill)

        let hiddenPwdCfg = ChogumiFormFieldConfiguration.resolve(.password(isRevealed: false))
        XCTAssertTrue(hiddenPwdCfg.masksTextVisually)
        XCTAssertTrue(hiddenPwdCfg.disablesPredictiveTraits)
        XCTAssertFalse(hiddenPwdCfg.usesMonospacedDigits)
        XCTAssertTrue(hiddenPwdCfg.suppressesPasswordAutoFill)

        let revealedPwdCfg = ChogumiFormFieldConfiguration.resolve(.password(isRevealed: true))
        XCTAssertFalse(revealedPwdCfg.masksTextVisually)
        XCTAssertTrue(revealedPwdCfg.disablesPredictiveTraits)
        XCTAssertTrue(revealedPwdCfg.suppressesPasswordAutoFill)

        let captchaCfg = ChogumiFormFieldConfiguration.resolve(.captcha)
        XCTAssertFalse(captchaCfg.masksTextVisually)
        XCTAssertTrue(captchaCfg.disablesPredictiveTraits)
        XCTAssertFalse(captchaCfg.suppressesPasswordAutoFill)

        let tokenCfg = ChogumiFormFieldConfiguration.resolve(.accessToken)
        XCTAssertTrue(tokenCfg.masksTextVisually)
        XCTAssertTrue(tokenCfg.disablesPredictiveTraits)
        XCTAssertTrue(tokenCfg.suppressesPasswordAutoFill)

        let hostCfg = ChogumiFormFieldConfiguration.resolve(.proxyHost)
        XCTAssertFalse(hostCfg.masksTextVisually)
        XCTAssertTrue(hostCfg.disablesPredictiveTraits)
        XCTAssertFalse(hostCfg.usesMonospacedDigits)
        XCTAssertFalse(hostCfg.suppressesPasswordAutoFill)

        let portCfg = ChogumiFormFieldConfiguration.resolve(.proxyPort)
        XCTAssertFalse(portCfg.masksTextVisually)
        XCTAssertTrue(portCfg.disablesPredictiveTraits)
        XCTAssertTrue(portCfg.usesMonospacedDigits)
        XCTAssertFalse(portCfg.suppressesPasswordAutoFill)

        let usernameCfg = ChogumiFormFieldConfiguration.resolve(.proxyUsername)
        XCTAssertFalse(usernameCfg.masksTextVisually)
        XCTAssertTrue(usernameCfg.disablesPredictiveTraits)
        XCTAssertTrue(usernameCfg.suppressesPasswordAutoFill)

        #if canImport(UIKit)
        XCTAssertEqual(emailCfg.resolvedTextContentType(requested: nil), .oneTimeCode)
        XCTAssertEqual(emailCfg.resolvedTextContentType(requested: .emailAddress), .oneTimeCode)
        XCTAssertEqual(hiddenPwdCfg.resolvedTextContentType(requested: .password), .oneTimeCode)
        XCTAssertEqual(revealedPwdCfg.resolvedTextContentType(requested: .password), .oneTimeCode)
        XCTAssertEqual(tokenCfg.resolvedTextContentType(requested: nil), .oneTimeCode)
        XCTAssertEqual(usernameCfg.resolvedTextContentType(requested: .username), .oneTimeCode)
        XCTAssertNil(captchaCfg.resolvedTextContentType(requested: nil))
        XCTAssertEqual(hostCfg.resolvedTextContentType(requested: .URL), .URL)
        XCTAssertNil(portCfg.resolvedTextContentType(requested: nil))
        #endif

        // 1a. 自绘密文掩码缓冲引擎：追加、中间插入、退格、选区替换、多选区、换行清洗、Unicode/Emoji 选区换算与 IME 归并。
        let mask = String(ChogumiMaskedTextBuffer.maskCharacter)
        XCTAssertEqual(ChogumiMaskedTextBuffer.maskedString(for: ""), "")
        XCTAssertEqual(ChogumiMaskedTextBuffer.maskedString(for: "a🔑b"), String(repeating: mask, count: 3))
        XCTAssertEqual(ChogumiMaskedTextBuffer.displayedText(for: "secret", masksVisually: false), "secret")
        XCTAssertEqual(
            ChogumiMaskedTextBuffer.displayedText(for: "secret", masksVisually: true),
            String(repeating: mask, count: 6)
        )
        XCTAssertNil(ChogumiMaskedTextBuffer.accessibilityMaskedSummary(characterCount: 0))
        XCTAssertEqual(ChogumiMaskedTextBuffer.accessibilityMaskedSummary(characterCount: 8), "8 个字符")

        // 末尾追加 -> 中间插入 -> 退格 -> 选区粘贴带换行 Token -> 多选区替换
        let step1 = ChogumiMaskedTextBuffer.applyMaskedEdit(
            plainText: "",
            ranges: [.init(location: 0, length: 0)],
            replacement: "ab"
        )
        XCTAssertEqual(step1.plainText, "ab")
        XCTAssertEqual(step1.displayedText, String(repeating: mask, count: 2))
        XCTAssertEqual(step1.caretUTF16Offset, 2)

        let step2 = ChogumiMaskedTextBuffer.applyMaskedEdit(
            plainText: step1.plainText,
            ranges: [.init(location: 1, length: 0)],
            replacement: "🔑"
        )
        XCTAssertEqual(step2.plainText, "a🔑b")
        XCTAssertEqual(step2.displayedText, String(repeating: mask, count: 3))
        XCTAssertEqual(step2.caretUTF16Offset, 2)

        let step3 = ChogumiMaskedTextBuffer.applyMaskedEdit(
            plainText: step2.plainText,
            ranges: [.init(location: 1, length: 1)],
            replacement: ""
        )
        XCTAssertEqual(step3.plainText, "ab")
        XCTAssertEqual(step3.displayedText, String(repeating: mask, count: 2))
        XCTAssertEqual(step3.caretUTF16Offset, 1)

        let pasted = ChogumiMaskedTextBuffer.applyMaskedEdit(
            plainText: "old",
            ranges: [.init(location: 0, length: 3)],
            replacement: "tok_123\r\n456\n"
        )
        XCTAssertEqual(pasted.plainText, "tok_123456")
        XCTAssertEqual(pasted.displayedText, String(repeating: mask, count: 10))
        XCTAssertEqual(pasted.caretUTF16Offset, 10)

        let multiRange = ChogumiMaskedTextBuffer.applyMaskedEdit(
            plainText: "abcdef",
            ranges: [.init(location: 4, length: 2), .init(location: 1, length: 1)],
            replacement: "X"
        )
        XCTAssertEqual(multiRange.plainText, "aXcd")
        XCTAssertEqual(multiRange.displayedText, String(repeating: mask, count: 4))
        XCTAssertEqual(multiRange.caretUTF16Offset, 2)

        // 组合音标触发字形簇重分词：在 "ab" 的 a 与 b 之间插入 U+0301 合并成 2 个字形簇 "áb"，
        // 光标必须落回索引 1（而非合并前数组长度 2），随后键入 "X" 应落成 "áXb" 而非 "ábX"。
        let combiningInsert = ChogumiMaskedTextBuffer.applyMaskedEdit(
            plainText: "ab",
            ranges: [.init(location: 1, length: 0)],
            replacement: "\u{0301}"
        )
        XCTAssertEqual(combiningInsert.plainText, "a\u{0301}b")
        XCTAssertEqual(combiningInsert.displayedText, String(repeating: mask, count: 2))
        XCTAssertEqual(combiningInsert.caretUTF16Offset, 1)

        let followUpInsert = ChogumiMaskedTextBuffer.applyMaskedEdit(
            plainText: combiningInsert.plainText,
            ranges: [.init(location: combiningInsert.caretUTF16Offset, length: 0)],
            replacement: "X"
        )
        XCTAssertEqual(followUpInsert.plainText, "a\u{0301}Xb")
        XCTAssertEqual(followUpInsert.displayedText, String(repeating: mask, count: 3))
        XCTAssertEqual(followUpInsert.caretUTF16Offset, 2)

        // 删除中间字符后前后两个区域指示符合成为单一旗帜字形簇（"🇺X🇸b" 4 字符删掉 "X" -> "🇺🇸b" 2 字符）同样准确重算光标。
        let combiningDelete = ChogumiMaskedTextBuffer.applyMaskedEdit(
            plainText: "\u{1F1FA}X\u{1F1F8}b",
            ranges: [.init(location: 1, length: 1)],
            replacement: ""
        )
        XCTAssertEqual(combiningDelete.plainText, "\u{1F1FA}\u{1F1F8}b")
        XCTAssertEqual(combiningDelete.displayedText, String(repeating: mask, count: 2))
        XCTAssertEqual(combiningDelete.caretUTF16Offset, 1)

        let imeCombining = ChogumiMaskedTextBuffer.reconcileCommittedMaskedDisplay(
            previousPlainText: "ab",
            displayedText: "\(mask)\u{0301}\(mask)",
            caretUTF16Offset: 2
        )
        XCTAssertEqual(imeCombining.plainText, "a\u{0301}b")
        XCTAssertEqual(imeCombining.displayedText, String(repeating: mask, count: 2))
        XCTAssertEqual(imeCombining.caretUTF16Offset, 1)

        // 含 Emoji（2 个 UTF-16 码元 = 1 个掩码圆点）的明密文切换选区无损换算
        let emojiPwd = "a🔑b"
        let maskedSelToPlain = ChogumiMaskedTextBuffer.translateSelection(
            .init(location: 1, length: 1),
            in: emojiPwd,
            fromMasked: true,
            toMasked: false
        )
        XCTAssertEqual(maskedSelToPlain, .init(location: 1, length: 2))
        let plainSelBackToMasked = ChogumiMaskedTextBuffer.translateSelection(
            maskedSelToPlain,
            in: emojiPwd,
            fromMasked: false,
            toMasked: true
        )
        XCTAssertEqual(plainSelBackToMasked, .init(location: 1, length: 1))
        // 光标位于代理对中间偏移时安全对齐到完整字形簇边界而不崩溃
        XCTAssertEqual(
            ChogumiMaskedTextBuffer.characterOffset(forPlainUTF16Offset: 2, in: emojiPwd),
            2
        )

        // 第三方中文输入法 setMarkedText -> unmarkText 归并：末尾追加、中间插入、选区替换、纯圆点退格
        let imeAppend = ChogumiMaskedTextBuffer.reconcileCommittedMaskedDisplay(
            previousPlainText: "ab",
            displayedText: "\(mask)\(mask)你",
            caretUTF16Offset: 3
        )
        XCTAssertEqual(imeAppend.plainText, "ab你")
        XCTAssertEqual(imeAppend.displayedText, String(repeating: mask, count: 3))
        XCTAssertEqual(imeAppend.caretUTF16Offset, 3)

        let imeMiddle = ChogumiMaskedTextBuffer.reconcileCommittedMaskedDisplay(
            previousPlainText: "abcd",
            displayedText: "\(mask)\(mask)好\(mask)\(mask)",
            caretUTF16Offset: 3
        )
        XCTAssertEqual(imeMiddle.plainText, "ab好cd")
        XCTAssertEqual(imeMiddle.displayedText, String(repeating: mask, count: 5))
        XCTAssertEqual(imeMiddle.caretUTF16Offset, 3)

        let imeReplace = ChogumiMaskedTextBuffer.reconcileCommittedMaskedDisplay(
            previousPlainText: "abcd",
            displayedText: "\(mask)X\(mask)",
            caretUTF16Offset: 2
        )
        XCTAssertEqual(imeReplace.plainText, "aXd")
        XCTAssertEqual(imeReplace.displayedText, String(repeating: mask, count: 3))
        XCTAssertEqual(imeReplace.caretUTF16Offset, 2)

        let imeDelete = ChogumiMaskedTextBuffer.reconcileCommittedMaskedDisplay(
            previousPlainText: "abcd",
            displayedText: "\(mask)\(mask)\(mask)",
            caretUTF16Offset: 2
        )
        XCTAssertEqual(imeDelete.plainText, "abd")
        XCTAssertEqual(imeDelete.displayedText, String(repeating: mask, count: 3))
        XCTAssertEqual(imeDelete.caretUTF16Offset, 2)

        let imeEmoji = ChogumiMaskedTextBuffer.reconcileCommittedMaskedDisplay(
            previousPlainText: "ab",
            displayedText: "\(mask)\(mask)🔑",
            caretUTF16Offset: 4
        )
        XCTAssertEqual(imeEmoji.plainText, "ab🔑")
        XCTAssertEqual(imeEmoji.displayedText, String(repeating: mask, count: 3))
        XCTAssertEqual(imeEmoji.caretUTF16Offset, 3)

        // 1b. 单行原生表单输入框尺寸解析：竖直方向过滤 .infinity / NaN，水平方向保留有限与 .infinity 提案。
        let infiniteProbe = ChogumiFormTextFieldLayout.resolvedSize(
            proposedWidth: .infinity,
            proposedHeight: .infinity,
            intrinsicSize: CGSize(width: 96, height: 21.4),
            minHeight: 44
        )
        XCTAssertEqual(infiniteProbe.width, .infinity)
        XCTAssertEqual(infiniteProbe.height, 44, accuracy: 0.001, "单行输入框竖直方向严禁回传 .infinity")

        let tallIntrinsic = ChogumiFormTextFieldLayout.resolvedSize(
            proposedWidth: 280,
            proposedHeight: nil,
            intrinsicSize: CGSize(width: 120, height: 52.2),
            minHeight: 44
        )
        XCTAssertEqual(tallIntrinsic.width, 280, accuracy: 0.001)
        XCTAssertEqual(tallIntrinsic.height, 53, accuracy: 0.001)

        let finiteHeight = ChogumiFormTextFieldLayout.resolvedSize(
            proposedWidth: nil,
            proposedHeight: 48,
            intrinsicSize: CGSize(width: 110, height: 22),
            minHeight: 44
        )
        XCTAssertEqual(finiteHeight.width, 110, accuracy: 0.001)
        XCTAssertEqual(finiteHeight.height, 48, accuracy: 0.001)

        let nanProbe = ChogumiFormTextFieldLayout.resolvedSize(
            proposedWidth: .nan,
            proposedHeight: .nan,
            intrinsicSize: CGSize(width: CGFloat(-10), height: CGFloat.nan),
            minHeight: 44
        )
        XCTAssertEqual(nanProbe.width, 0, accuracy: 0.001)
        XCTAssertEqual(nanProbe.height, 44, accuracy: 0.001)

        // 2. 脱离 SwiftUI .keyboard 安全区布局探针的键盘底缘遮挡纯计算：
        let viewport = CGRect(x: 0, y: 0, width: 440, height: 956)
        // 收起态（y = 956 在视口底缘以下）为 0
        XCTAssertEqual(
            CoverWallMotionPolicy.keyboardBottomOverlap(
                endFrameInViewport: CGRect(x: 0, y: 956, width: 440, height: 346),
                viewportBounds: viewport
            ),
            0,
            accuracy: 0.001
        )
        // 系统安全键盘（高 336pt）停靠底缘
        XCTAssertEqual(
            CoverWallMotionPolicy.keyboardBottomOverlap(
                endFrameInViewport: CGRect(x: 0, y: 620, width: 440, height: 336),
                viewportBounds: viewport
            ),
            336,
            accuracy: 0.001
        )
        // 从密码框切入验证码框唤起带工具栏的第三方输入法（高 392pt）停靠底缘
        XCTAssertEqual(
            CoverWallMotionPolicy.keyboardBottomOverlap(
                endFrameInViewport: CGRect(x: 0, y: 564, width: 440, height: 392),
                viewportBounds: viewport
            ),
            392,
            accuracy: 0.001
        )
        // 远离底缘的悬浮小键盘不得抬高底部登录面板
        XCTAssertEqual(
            CoverWallMotionPolicy.keyboardBottomOverlap(
                endFrameInViewport: CGRect(x: 60, y: 380, width: 320, height: 220),
                viewportBounds: viewport
            ),
            0,
            accuracy: 0.001,
            "未停靠视口底缘的悬浮键盘不得计入底部登录面板抬升高度"
        )

        // 3. 从系统安全键盘（336pt）平滑台阶增高到第三方输入法（392pt）返回 .smoothStep，
        // 且单实例原地明密文切换保护窗口与场景失活重置保持零塌陷。
        var state = LoginKeyboardOverlapState()
        XCTAssertEqual(state.ingestRawOverlap(336, now: 1.0), .smoothPresent)
        XCTAssertEqual(state.effectiveOverlap, 336, accuracy: 0.001)

        XCTAssertEqual(state.ingestRawOverlap(392, now: 1.5), .smoothStep)
        XCTAssertEqual(state.effectiveOverlap, 392, accuracy: 0.001)

        state.beginResponderHandoff(now: 2.0)
        XCTAssertEqual(state.ingestRawOverlap(260, now: 2.016), .immediate)
        XCTAssertEqual(state.effectiveOverlap, 392, accuracy: 0.001)
        let dipTransition = state.ingestRawOverlap(0, now: 2.032)
        XCTAssertEqual(dipTransition, .immediate)
        XCTAssertEqual(state.effectiveOverlap, 392, accuracy: 0.001, "交接窗口内多帧瞬态归零不得被误判为拖拽而拉垮登录卡片")
        XCTAssertEqual(state.pendingSettledOverlap, 0)

        let recoveryTransition = state.ingestRawOverlap(392, now: 2.064)
        XCTAssertEqual(recoveryTransition, .immediate)
        XCTAssertEqual(state.effectiveOverlap, 392, accuracy: 0.001)
        XCTAssertNil(state.pendingSettledOverlap)

        state.beginResponderHandoff(now: 3.0)
        state.resetForSceneDeactivation()
        XCTAssertEqual(state.effectiveOverlap, 0, accuracy: 0.001)
        XCTAssertEqual(state.rawOverlap, 0, accuracy: 0.001)
        XCTAssertNil(state.pendingSettledOverlap)

        // 4. 明文密码处于中文/日文预编辑组合态（markedTextRange != nil）时点按眼睛切回密文：
        // unmarkText() 固化 "abcni" 后，同帧旧 Binding（"abc"）不得反向覆盖 UITextField，
        // 异步回写落定为 "abcni" 后清理挂起态，若外部主动清空为 "" 则立即服从外部重置。
        let pendingCommit = ChogumiFormPendingCompositionCommit(
            staleBindingText: "abc",
            committedText: "abcni"
        )
        XCTAssertEqual(
            ChogumiFormTextSyncPolicy.resolveDownwardSync(
                fieldText: "abcni",
                bindingText: "abc",
                hasMarkedText: true,
                pendingCommit: nil
            ),
            .keepFieldText(clearPendingCommit: false)
        )
        XCTAssertEqual(
            ChogumiFormTextSyncPolicy.resolveDownwardSync(
                fieldText: "abcni",
                bindingText: "abc",
                hasMarkedText: false,
                pendingCommit: pendingCommit
            ),
            .keepFieldText(clearPendingCommit: false),
            "明密文切换当帧固化预编辑文本后，不得被尚未异步刷新的旧 Binding 值覆写"
        )
        XCTAssertEqual(
            ChogumiFormTextSyncPolicy.resolveDownwardSync(
                fieldText: "abcni",
                bindingText: "abcni",
                hasMarkedText: false,
                pendingCommit: pendingCommit
            ),
            .keepFieldText(clearPendingCommit: true)
        )
        XCTAssertEqual(
            ChogumiFormTextSyncPolicy.resolveDownwardSync(
                fieldText: "abcni",
                bindingText: "",
                hasMarkedText: false,
                pendingCommit: pendingCommit
            ),
            .applyBindingToField("")
        )
    }

    #if canImport(UIKit)
    @MainActor
    func testPassthroughTextFieldVisualMaskingBlocksCopyAndKeepsSecureTextEntryDisabled() {
        var boundPassword = ""
        let binding = Binding<String>(
            get: { boundPassword },
            set: { boundPassword = $0 }
        )
        let focusGroup = ChogumiFormFocusGroup<String>()
        let representable = ChogumiFormTextField(
            text: binding,
            prompt: "密码",
            fieldID: "password",
            focusGroup: focusGroup,
            configuration: .resolve(.password(isRevealed: false))
        )
        let coordinator = representable.makeCoordinator()
        let textField = ChogumiPassthroughTextField(frame: CGRect(x: 0, y: 0, width: 240, height: 44))
        textField.isSecureTextEntry = false
        textField.delegate = coordinator
        textField.applyVisualMasking(true, plainText: "", preserveSelection: false) { work in
            coordinator.performProgrammaticMutation(work)
        }

        XCTAssertFalse(textField.isSecureTextEntry)
        XCTAssertTrue(textField.isVisuallyMasked)
        XCTAssertNil(textField.accessibilityValue)
        XCTAssertEqual(textField.editingInteractionConfiguration, .none)
        if let dragInteraction = textField.textDragInteraction {
            XCTAssertFalse(dragInteraction.isEnabled)
        }
        XCTAssertFalse(
            textField.canPerformAction(#selector(UIResponderStandardEditActions.copy(_:)), withSender: nil)
        )
        XCTAssertFalse(
            textField.canPerformAction(#selector(UIResponderStandardEditActions.cut(_:)), withSender: nil)
        )
        XCTAssertFalse(
            textField.canPerformAction(
                #selector(UIResponderStandardEditActions.showWritingTools(_:)),
                withSender: nil
            )
        )

        let mask = String(ChogumiMaskedTextBuffer.maskCharacter)
        // 模拟粘贴含换行符的密码与中间插入/退格
        let allowPaste = coordinator.textField(
            textField,
            shouldChangeCharactersInRanges: [NSValue(range: NSRange(location: 0, length: 0))],
            replacementString: "myP@ss\n"
        )
        XCTAssertFalse(allowPaste)
        XCTAssertEqual(boundPassword, "myP@ss")
        XCTAssertEqual(textField.text, String(repeating: mask, count: 6))
        XCTAssertEqual(textField.accessibilityValue, "6 个字符")
        XCTAssertFalse(textField.isSecureTextEntry)

        let allowInsert = coordinator.textField(
            textField,
            shouldChangeCharactersInRanges: [NSValue(range: NSRange(location: 2, length: 0))],
            replacementString: "99"
        )
        XCTAssertFalse(allowInsert)
        XCTAssertEqual(boundPassword, "my99P@ss")
        XCTAssertEqual(textField.text, String(repeating: mask, count: 8))
        XCTAssertEqual(textField.accessibilityValue, "8 个字符")

        // 原地切换为明文态：显示真实明文，底层 isSecureTextEntry 仍为 false，恢复拖拽与编辑手势
        textField.applyVisualMasking(false, plainText: boundPassword, preserveSelection: true) { work in
            coordinator.performProgrammaticMutation(work)
        }
        XCTAssertFalse(textField.isSecureTextEntry)
        XCTAssertFalse(textField.isVisuallyMasked)
        XCTAssertEqual(textField.text, "my99P@ss")
        if let dragInteraction = textField.textDragInteraction {
            XCTAssertTrue(dragInteraction.isEnabled)
        }

        // 原地切回密文态：恢复纯圆点掩码与 0 明文残留
        textField.applyVisualMasking(true, plainText: boundPassword, preserveSelection: true) { work in
            coordinator.performProgrammaticMutation(work)
        }
        XCTAssertFalse(textField.isSecureTextEntry)
        XCTAssertTrue(textField.isVisuallyMasked)
        XCTAssertEqual(textField.text, String(repeating: mask, count: 8))
        XCTAssertEqual(textField.accessibilityValue, "8 个字符")
    }
    #endif

    // MARK: - Root Tab Retap Scroll-To-Top / Refresh Policy & Scroll Store

    func testRootTabRetapPolicyCoversScrollToTopDoubleTapRefreshAndCooldown() {
        var tracker = ChogumiRootTabRetapTracker()

        // 1. Single tap while scrolled down -> scroll to top only.
        XCTAssertEqual(
            tracker.resolve(isScrolledDown: true, now: 10.0),
            .scrollToTop
        )
        XCTAssertFalse(tracker.isRefreshing)

        // 2. Rapid second tap within doubleTapWindow (0.55s) while still scrolled down -> scrollToTopAndRefresh.
        XCTAssertEqual(
            tracker.resolve(isScrolledDown: true, now: 10.30),
            .scrollToTopAndRefresh
        )
        XCTAssertTrue(tracker.isRefreshing)

        // 3. Re-tap while refresh is in flight -> ignore at top, or scrollToTop-only if scrolled down.
        XCTAssertEqual(
            tracker.resolve(isScrolledDown: false, now: 10.45),
            .ignore
        )
        XCTAssertEqual(
            tracker.resolve(isScrolledDown: true, now: 10.45),
            .scrollToTop
        )

        // 4. Refresh completes, but still inside refreshCooldown (0.80s since 10.30) -> ignore at top.
        tracker.finishRefreshing()
        XCTAssertEqual(
            tracker.resolve(isScrolledDown: false, now: 10.90),
            .ignore
        )

        // 5. After refreshCooldown expires at top -> refresh immediately.
        XCTAssertEqual(
            tracker.resolve(isScrolledDown: false, now: 11.20),
            .refresh
        )
        XCTAssertTrue(tracker.isRefreshing)
        tracker.finishRefreshing()

        // 6. Resetting tap history clears double-tap memory across channel switches.
        XCTAssertEqual(
            tracker.resolve(isScrolledDown: true, now: 20.0),
            .scrollToTop
        )
        tracker.resetTapHistory()
        XCTAssertEqual(
            tracker.resolve(isScrolledDown: true, now: 20.20),
            .scrollToTop
        )
    }

    @MainActor
    func testWheelPagerScrollStoreIsScrolledDownTracksOffsetAndReset() {
        let store = ChogumiWheelPagerScrollStore<String>()
        let token = store.registerActiveSlot(for: "timeline")

        XCTAssertFalse(store.isScrolledDown(for: "timeline"))

        store.recordScrolledOffset(0.5, for: "timeline", token: token)
        XCTAssertFalse(store.isScrolledDown(for: "timeline"))

        store.recordScrolledOffset(120, for: "timeline", token: token)
        XCTAssertTrue(store.isScrolledDown(for: "timeline"))
        XCTAssertFalse(store.isScrolledDown(for: "groups"))

        store.scrollToTop(for: "timeline", animated: true)
        XCTAssertFalse(store.isScrolledDown(for: "timeline"))
        XCTAssertEqual(store.scrollToTopRequest?.item, "timeline")
        XCTAssertEqual(store.scrollToTopRequest?.animated, true)

        store.recordScrolledOffset(240, for: "timeline", token: token)
        XCTAssertTrue(store.isScrolledDown(for: "timeline"))
        store.resetAll()
        XCTAssertFalse(store.isScrolledDown(for: "timeline"))
    }

    // MARK: - Synthetic GIF Helpers

    private func makeSolidCGImage(width: Int, height: Int, r: UInt8, g: UInt8, b: UInt8) throws -> CGImage {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for idx in stride(from: 0, to: bytes.count, by: 4) {
            bytes[idx] = r
            bytes[idx + 1] = g
            bytes[idx + 2] = b
            bytes[idx + 3] = 255
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try XCTUnwrap(CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        return try XCTUnwrap(context.makeImage())
    }

    private func encodeGIF(frames: [(image: CGImage, delay: Double)]) throws -> Data {
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(
            data,
            UTType.gif.identifier as CFString,
            frames.count,
            nil
        ))
        let containerProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ]
        CGImageDestinationSetProperties(destination, containerProps as CFDictionary)
        for frame in frames {
            let frameProps: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFUnclampedDelayTime: frame.delay,
                    kCGImagePropertyGIFDelayTime: frame.delay
                ]
            ]
            CGImageDestinationAddImage(destination, frame.image, frameProps as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
