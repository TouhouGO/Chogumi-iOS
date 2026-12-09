import ChogumiModel
import ChogumiUI
import SwiftUI

/// 登录背景封面墙呈现阶段：介绍期间隐藏且冻结漂移；落墙期从屏幕中心向外聚拢并启动漂移；登录期保持原生 120Hz 漂移。
enum CoverWallPresentationMode: Equatable {
    case hidden
    case assembling(startedAt: Date)
    case resting
}

/// 原墙多列斜向视差滚动封面墙：
/// - 由 `CoverWallLayoutEngine` 驱动无缝周期位移与跨列分布，作品封面唯一复用 `SubjectPoster` 原语；
/// - 在登录面板展开、输入框聚焦与提交期间保持原生刷新率连续平滑漂移（由底部液态玻璃实时折射）；
/// - 开启减弱动态效果或应用退入后台时冻结漂移并在恢复时从累计相位无缝续跑，全程忽略软键盘与容器安全区。
struct LoginCoverWallView: View {
    let coverRawURLs: [String]
    let coverQuality: CoverQuality
    var isPaused: Bool = false
    var presentationMode: CoverWallPresentationMode = .resting

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    @State private var clock = CoverWallClock()

    private let engine = CoverWallLayoutEngine(
        columnCount: 3,
        columnSpacing: ChogumiSpacing.sm,
        tileSpacing: ChogumiSpacing.sm,
        tileAspectRatio: 1.42,
        tiltDegrees: -8
    )

    private var isAnimationPaused: Bool {
        CoverWallMotionPolicy.shouldPauseDrift(
            reducedMotion: reduceMotion,
            isSceneActive: scenePhase == .active,
            isExternallyPaused: isPaused || presentationMode == .hidden
        )
    }

    private var isTimelinePaused: Bool {
        switch presentationMode {
        case .hidden:
            return true
        case .assembling:
            return scenePhase != .active
        case .resting:
            return isAnimationPaused
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            ChogumiColors.canvas

            if colorScheme == .dark {
                ChogumiDarkAmbientHaloOverlay()
                    .allowsHitTesting(false)
            }

            GeometryReader { proxy in
                let size = proxy.size
                let overscan = engine.overscanSize(for: size)
                let tileSize = engine.tileSize(forContainerWidth: overscan.width)
                let itemsPerColumn = max(
                    6,
                    (max(coverRawURLs.count, 1) + engine.columnCount - 1) / engine.columnCount
                )
                let loopLength = engine.columnLoopLength(
                    itemsPerColumn: itemsPerColumn,
                    tileHeight: tileSize.height
                )
                let cycles = engine.cycleCount(
                    forContainerHeight: overscan.height,
                    loopLength: loopLength
                )

                TimelineView(.animation(paused: isTimelinePaused)) { context in
                    let elapsed = clock.elapsedSeconds(at: context.date, isPaused: isAnimationPaused)
                    let assemblyElapsed: TimeInterval? = if case .assembling(let startedAt) = presentationMode {
                        max(0, context.date.timeIntervalSince(startedAt))
                    } else {
                        nil
                    }
                    let scrimOpacity: Double = switch presentationMode {
                    case .hidden:
                        0
                    case .assembling:
                        CoverWallLayoutEngine.assemblyScrimOpacity(
                            elapsed: assemblyElapsed ?? 0,
                            reducedMotion: reduceMotion
                        )
                    case .resting:
                        1
                    }

                    ZStack {
                        HStack(alignment: .top, spacing: engine.columnSpacing) {
                            ForEach(0..<engine.columnCount, id: \.self) { columnIndex in
                                let offsetY = engine.columnOffset(
                                    columnIndex: columnIndex,
                                    elapsedSeconds: elapsed,
                                    loopLength: loopLength,
                                    reducedMotion: reduceMotion
                                )

                                if let assemblyElapsed {
                                    CoverWallAssemblingColumnStripView(
                                        columnIndex: columnIndex,
                                        itemsPerColumn: itemsPerColumn,
                                        cycles: cycles,
                                        tileSize: tileSize,
                                        containerSize: size,
                                        coverRawURLs: coverRawURLs,
                                        coverQuality: coverQuality,
                                        engine: engine,
                                        assemblyElapsed: assemblyElapsed,
                                        reducedMotion: reduceMotion
                                    )
                                    .offset(y: offsetY)
                                    .animation(nil, value: offsetY)
                                } else {
                                    CoverWallColumnStripView(
                                        columnIndex: columnIndex,
                                        itemsPerColumn: itemsPerColumn,
                                        cycles: cycles,
                                        tileSize: tileSize,
                                        coverRawURLs: coverRawURLs,
                                        coverQuality: coverQuality,
                                        engine: engine
                                    )
                                    .equatable()
                                    .offset(y: offsetY)
                                    .animation(nil, value: offsetY)
                                }
                            }
                        }
                        .frame(width: overscan.width, height: overscan.height, alignment: .top)
                        .rotationEffect(.degrees(engine.tiltDegrees))
                        .position(x: size.width * 0.5, y: size.height * 0.5)
                        .opacity(presentationMode == .hidden ? 0 : 1)

                        WallScrim()
                            .opacity(scrimOpacity)
                    }
                }
            }
            .clipped()
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .accessibilityHidden(true)
        .onAppear {
            clock.setPaused(isAnimationPaused, now: Date())
        }
        .onChange(of: isAnimationPaused) { _, paused in
            clock.setPaused(paused, now: Date())
        }
        .onChange(of: presentationMode) { _, mode in
            if case .assembling(let startedAt) = mode {
                clock = CoverWallClock(
                    accumulatedElapsed: 0,
                    initiallyPaused: isAnimationPaused,
                    now: startedAt
                )
            }
        }
    }
}

/// 单列静态海报长条：通过 `Equatable` 阻断 120Hz `TimelineView` 对 54 个 `SubjectPoster` 子树的重复 diff，
/// 使每帧仅在主线程更新 3 列 `offsetY` 变换，避免在第三方输入法 XPC 握手期抢占主运行循环。
private struct CoverWallColumnStripView: View, Equatable {
    let columnIndex: Int
    let itemsPerColumn: Int
    let cycles: Int
    let tileSize: CGSize
    let coverRawURLs: [String]
    let coverQuality: CoverQuality
    let engine: CoverWallLayoutEngine

    var body: some View {
        VStack(spacing: engine.tileSpacing) {
            ForEach(0..<(itemsPerColumn * cycles), id: \.self) { rawRow in
                let logicalRow = rawRow % itemsPerColumn
                let itemRawURL = engine.itemIndex(
                    row: logicalRow,
                    columnIndex: columnIndex,
                    itemCount: coverRawURLs.count
                ).map { coverRawURLs[$0] }

                SubjectPoster(
                    rawURL: itemRawURL,
                    quality: coverQuality,
                    cornerRadius: ChogumiRadius.md,
                    showsBorder: true,
                    maxPixelSize: CoverWallDataSource.tileCoverWidthPx,
                    placeholderColor: engine.placeholderColor(
                        column: columnIndex,
                        row: logicalRow
                    )
                )
                .frame(width: tileSize.width, height: tileSize.height)
            }
        }
        .frame(width: tileSize.width, alignment: .top)
    }
}

/// 落墙聚拢阶段单列视图：按每格格心到屏幕中心的距离错峰从 `scale 0.6 / opacity 0` 向外长出，
/// 停稳后由 `CoverWallColumnStripView.equatable()` 接棒零 diff 常态漂移。
private struct CoverWallAssemblingColumnStripView: View {
    let columnIndex: Int
    let itemsPerColumn: Int
    let cycles: Int
    let tileSize: CGSize
    let containerSize: CGSize
    let coverRawURLs: [String]
    let coverQuality: CoverQuality
    let engine: CoverWallLayoutEngine
    let assemblyElapsed: TimeInterval
    let reducedMotion: Bool

    var body: some View {
        VStack(spacing: engine.tileSpacing) {
            ForEach(0..<(itemsPerColumn * cycles), id: \.self) { rawRow in
                let logicalRow = rawRow % itemsPerColumn
                let itemRawURL = engine.itemIndex(
                    row: logicalRow,
                    columnIndex: columnIndex,
                    itemCount: coverRawURLs.count
                ).map { coverRawURLs[$0] }
                let delay = engine.assemblyDelay(
                    columnIndex: columnIndex,
                    row: rawRow,
                    itemsPerColumn: itemsPerColumn,
                    containerSize: containerSize,
                    elapsedSeconds: 0,
                    reducedMotion: reducedMotion
                )
                let tileState = CoverWallLayoutEngine.assemblyTileState(
                    delay: delay,
                    elapsed: assemblyElapsed,
                    reducedMotion: reducedMotion
                )

                CoverWallSingleTileView(
                    rawURL: itemRawURL,
                    coverQuality: coverQuality,
                    tileSize: tileSize,
                    columnIndex: columnIndex,
                    logicalRow: logicalRow,
                    engine: engine
                )
                .equatable()
                .scaleEffect(tileState.scale)
                .opacity(tileState.opacity)
            }
        }
        .frame(width: tileSize.width, alignment: .top)
    }
}

private struct CoverWallSingleTileView: View, Equatable {
    let rawURL: String?
    let coverQuality: CoverQuality
    let tileSize: CGSize
    let columnIndex: Int
    let logicalRow: Int
    let engine: CoverWallLayoutEngine

    var body: some View {
        SubjectPoster(
            rawURL: rawURL,
            quality: coverQuality,
            cornerRadius: ChogumiRadius.md,
            showsBorder: true,
            maxPixelSize: CoverWallDataSource.tileCoverWidthPx,
            placeholderColor: engine.placeholderColor(
                column: columnIndex,
                row: logicalRow
            )
        )
        .frame(width: tileSize.width, height: tileSize.height)
    }
}

/// 上轻下重的画布渐变遮罩：在保留封面墙色彩与动态漂移清晰可见的同时，确保顶栏、品牌字标与底部液态玻璃操作簇清晰可读。
private struct WallScrim: View {
    var body: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: ChogumiColors.canvas.opacity(0.44), location: 0.0),
                    .init(color: ChogumiColors.canvas.opacity(0.18), location: 0.22),
                    .init(color: ChogumiColors.canvas.opacity(0.42), location: 0.55),
                    .init(color: ChogumiColors.canvas.opacity(0.86), location: 0.80),
                    .init(color: ChogumiColors.canvas, location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .allowsHitTesting(false)
    }
}
