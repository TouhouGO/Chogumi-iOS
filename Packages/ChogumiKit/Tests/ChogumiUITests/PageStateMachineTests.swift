import ChogumiModel
@testable import ChogumiUI
import SwiftUI
import XCTest
#if canImport(AppKit)
import AppKit
#endif

final class PageStateMachineTests: XCTestCase {
    func testPagedListPageKeepsFilteredPagesAndExistingRowsReachable() {
        var list = PagedList<Int>()
        XCTAssertEqual(resolvePageState(from: list), .loading)
        list.isLoading = false
        list.error = .offline
        XCTAssertEqual(resolvePageState(from: list), .offline)
        list.error = nil
        XCTAssertEqual(resolvePageState(from: list), .empty(nil))
        list.nextOffset = 20
        list.loadMoreError = .http(status: 503)
        XCTAssertEqual(resolvePageState(from: list), .content([], fromCache: false, isRefreshing: false))
        list.items = [42]
        list.isRefreshing = true
        XCTAssertEqual(resolvePageState(from: list), .content([42], fromCache: false, isRefreshing: true))
    }

    func testPaginationFooterKeepsContinuationAndRetryWhenThePageIsFilteredEmpty() {
        typealias FooterState = ChogumiPaginationFooter.State
        var feed = PagedList<Int>(nextOffset: 20, isLoading: false)
        XCTAssertFalse(feed.isConfirmedEmpty)
        XCTAssertEqual(FooterState(list: feed, endText: "到底了", automaticallyLoads: true, hasVisibleItems: false), .continueManually)

        feed.isLoadingMore = true
        XCTAssertEqual(FooterState(list: feed, endText: nil, automaticallyLoads: true, hasVisibleItems: false), .loading)
        feed.isLoadingMore = false
        feed.loadMoreError = .offline
        XCTAssertEqual(FooterState(list: feed, endText: nil, automaticallyLoads: true, hasVisibleItems: false), .retry(.offline))

        feed.items = [21]
        feed.loadMoreError = nil
        feed.nextOffset = 40
        XCTAssertEqual(FooterState(list: feed, endText: nil, automaticallyLoads: true, hasVisibleItems: true), .loadWhenVisible(40))
        feed.requiresManualContinuation = true
        XCTAssertEqual(FooterState(list: feed, endText: nil, automaticallyLoads: true, hasVisibleItems: true), .continueManually)
        XCTAssertEqual(FooterState(list: feed, endText: nil, automaticallyLoads: false, hasVisibleItems: true), .hidden)
        feed.nextOffset = nil
        XCTAssertEqual(FooterState(list: feed, endText: "到底了", automaticallyLoads: true, hasVisibleItems: true), .end("到底了"))
        feed.items = []
        XCTAssertTrue(feed.isConfirmedEmpty)
        XCTAssertEqual(FooterState(list: feed, endText: "到底了", automaticallyLoads: true, hasVisibleItems: false), .hidden)
    }

    func testResolvePageFailureMapsEveryFailureCategoryDeterministically() {
        XCTAssertEqual(resolvePageFailure(from: .offline), PageState<Int>.offline)
        XCTAssertEqual(
            resolvePageFailure(from: .timeout),
            PageState<Int>.serverUnavailable(.timeout)
        )
        XCTAssertEqual(
            resolvePageFailure(from: .interrupted),
            PageState<Int>.serverUnavailable(.interrupted)
        )
        XCTAssertEqual(
            resolvePageFailure(from: .http(status: 429)),
            PageState<Int>.serverUnavailable(.rateLimited)
        )
        XCTAssertEqual(
            resolvePageFailure(from: .http(status: 500)),
            PageState<Int>.serverUnavailable(.http5xx(status: 500))
        )
        XCTAssertEqual(
            resolvePageFailure(from: .http(status: 502)),
            PageState<Int>.serverUnavailable(.http5xx(status: 502))
        )
        XCTAssertEqual(
            resolvePageFailure(from: .http(status: 599)),
            PageState<Int>.serverUnavailable(.http5xx(status: 599))
        )
        XCTAssertEqual(
            resolvePageFailure(from: .rejected(.webLoginRequired)),
            PageState<Int>.serverUnavailable(.webSessionRequired)
        )
        XCTAssertEqual(
            resolvePageFailure(from: .notLoggedIn),
            PageState<Int>.unauthenticated(nil)
        )

        let otherFailures: [Failure] = [
            .storage,
            .badResponse,
            .sessionChanged,
            .unknown,
            .http(status: 400),
            .http(status: 401),
            .http(status: 403),
            .http(status: 404),
            .rejected(.verificationFailed),
            .rejected(.groupMembersOnly),
        ]
        for failure in otherFailures {
            XCTAssertEqual(resolvePageFailure(from: failure), PageState<Int>.failed(failure))
        }
    }

    func testPageFailurePresentationMatchesBetweenFailureAndOutageReason() {
        let outagePairs: [(Failure, ServerOutageReason)] = [
            (.http(status: 500), .http5xx(status: 500)),
            (.http(status: 502), .http5xx(status: 502)),
            (.http(status: 429), .rateLimited),
            (.timeout, .timeout),
            (.interrupted, .interrupted),
            (.rejected(.webLoginRequired), .webSessionRequired),
        ]

        for (failure, reason) in outagePairs {
            XCTAssertEqual(ServerOutageReason.from(failure), reason)
            XCTAssertEqual(
                PageFailurePresentation.semanticTitle(for: failure),
                PageFailurePresentation.semanticTitle(for: reason)
            )
            XCTAssertEqual(
                PageFailurePresentation.symbolName(for: failure),
                PageFailurePresentation.symbolName(for: reason)
            )
            XCTAssertEqual(
                PageFailurePresentation.tint(for: failure),
                PageFailurePresentation.tint(for: reason)
            )
        }

        XCTAssertNil(ServerOutageReason.from(.offline))
        XCTAssertNil(ServerOutageReason.from(.storage))
        XCTAssertNil(ServerOutageReason.from(.notLoggedIn))
        XCTAssertEqual(PageFailurePresentation.symbolName(for: Failure.interrupted), "wifi.exclamationmark")
        XCTAssertEqual(PageFailurePresentation.symbolName(for: ServerOutageReason.interrupted), "wifi.exclamationmark")
    }

    func testResolvePageStateChecksInitializingBeforeUnauthenticated() {
        // 冷启动初始化尚未完成时，即使未登录且负荷为 pending/ready/failed，也必须维持 .initializing 防止游客闪屏。
        XCTAssertEqual(
            resolvePageState(
                from: Load<[String]>.pending,
                isInitializing: true,
                isAuthenticated: false,
                requiresAuth: true
            ),
            .initializing
        )
        XCTAssertEqual(
            resolvePageState(
                from: Load<[String]>.ready([], fromCache: false),
                isInitializing: true,
                isAuthenticated: false,
                requiresAuth: true
            ),
            .initializing
        )
        XCTAssertEqual(
            resolvePageState(
                from: Load<[String]>.failed(.offline),
                isInitializing: true,
                isAuthenticated: false,
                requiresAuth: false
            ),
            .initializing
        )

        // 初始化完成后若需要登录且未认证，直接返回 .unauthenticated(nil)。
        XCTAssertEqual(
            resolvePageState(
                from: Load<[String]>.pending,
                isInitializing: false,
                isAuthenticated: false,
                requiresAuth: true
            ),
            .unauthenticated(nil)
        )
        XCTAssertEqual(
            resolvePageState(
                from: Load<[String]>.ready(["cached"], fromCache: true),
                isInitializing: false,
                isAuthenticated: false,
                requiresAuth: true
            ),
            .unauthenticated(nil)
        )

        // 不要求登录的页面在未认证时正常按 Load 推进。
        XCTAssertEqual(
            resolvePageState(
                from: Load<[String]>.pending,
                isInitializing: false,
                isAuthenticated: false,
                requiresAuth: false
            ),
            .loading
        )
    }

    func testResolvePageStateHandlesLoadingEmptyContentAndFailures() {
        XCTAssertEqual(
            resolvePageState(from: Load<[String]>.pending),
            .loading
        )
        XCTAssertEqual(
            resolvePageState(from: Load<[String]>.ready([], fromCache: true)),
            .empty(nil)
        )
        XCTAssertEqual(
            resolvePageState(from: Load<[String]>.ready([], fromCache: false)),
            .empty(nil)
        )
        XCTAssertEqual(
            resolvePageState(
                from: Load<[String]>.ready(["A", "B"], fromCache: true),
                isRefreshing: true
            ),
            .content(["A", "B"], fromCache: true, isRefreshing: true)
        )
        XCTAssertEqual(
            resolvePageState(
                from: Load<Int>.ready(0, fromCache: false),
                isEmpty: { $0 == 0 }
            ),
            .empty(nil)
        )
        XCTAssertEqual(
            resolvePageState(
                from: Load<Int>.ready(42, fromCache: false),
                isEmpty: { $0 == 0 }
            ),
            .content(42, fromCache: false, isRefreshing: false)
        )
        XCTAssertEqual(
            resolvePageState(from: Load<[String]>.failed(.http(status: 502))),
            .serverUnavailable(.http5xx(status: 502))
        )
        XCTAssertEqual(
            resolvePageState(from: Load<[String]>.failed(.offline)),
            .offline
        )
    }

    func testFailureNoticeBottomInsetPreferenceKeyDefaultAndReduce() {
        XCTAssertEqual(FailureNoticeBottomInsetPreferenceKey.defaultValue, 12)

        var value = FailureNoticeBottomInsetPreferenceKey.defaultValue
        FailureNoticeBottomInsetPreferenceKey.reduce(value: &value) { 86 }
        XCTAssertEqual(value, 86)

        FailureNoticeBottomInsetPreferenceKey.reduce(value: &value) { 76 }
        XCTAssertEqual(value, 86)

        // 异常数值（NaN / infinity / 负数）不影响已有有效避让值。
        FailureNoticeBottomInsetPreferenceKey.reduce(value: &value) { .nan }
        XCTAssertEqual(value, 86)
        FailureNoticeBottomInsetPreferenceKey.reduce(value: &value) { .infinity }
        XCTAssertEqual(value, 86)

        var negativeCheck: CGFloat = 0
        FailureNoticeBottomInsetPreferenceKey.reduce(value: &negativeCheck) { -40 }
        XCTAssertEqual(negativeCheck, 0)
    }

    @MainActor
    func testFailureNoticeCenterScopedBottomInsetRegistrationAndUnregistration() {
        let center = FailureNoticeCenter()
        XCTAssertEqual(center.registeredBottomInset, FailureNoticeBottomInsetPreferenceKey.defaultValue)

        let shellId = UUID()
        let detailId = UUID()

        // 根壳层在底栏态注册 86pt，推入详情页后根壳层降为 12pt，详情页跨 UIHostingController 注册 68pt。
        center.registerBottomInset(86, id: shellId)
        XCTAssertEqual(center.registeredBottomInset, 86)

        center.registerBottomInset(12, id: shellId)
        center.registerBottomInset(68, id: detailId)
        XCTAssertEqual(center.registeredBottomInset, 68)

        // 详情页离开屏幕注销后立即回落到壳层值。
        center.unregisterBottomInset(id: detailId)
        XCTAssertEqual(center.registeredBottomInset, 12)

        // 异常数值与负数受保护。
        center.registerBottomInset(.nan, id: detailId)
        XCTAssertEqual(center.registeredBottomInset, FailureNoticeBottomInsetPreferenceKey.defaultValue)

        center.unregisterBottomInset(id: shellId)
        center.registerBottomInset(-24, id: detailId)
        XCTAssertEqual(center.registeredBottomInset, 0)

        center.unregisterBottomInset(id: detailId)
        XCTAssertEqual(center.registeredBottomInset, FailureNoticeBottomInsetPreferenceKey.defaultValue)
    }

    @MainActor
    func testPageStatusViewAndScrollStageCompileAcrossAllStates() {
        let placeholderCopy = PageStateCopy(
            title: "好友动态",
            message: "好友观看记录与时间线动态将在此呈现。",
            metadataParts: ["时间线", "待接入"],
            wireframeStyle: .list,
            primaryActionTitle: "在浏览器打开",
            secondaryActionTitle: "稍后再看"
        )

        let states: [PageState<[String]>] = [
            .initializing,
            .loading,
            .content(["A"], fromCache: false, isRefreshing: false),
            .unauthenticated(nil),
            .unauthenticated(PageStateCopy(title: "自定义标题", message: "自定义说明", primaryActionTitle: "去登录")),
            .offline,
            .serverUnavailable(.http5xx(status: 503)),
            .serverUnavailable(.rateLimited),
            .serverUnavailable(.timeout),
            .serverUnavailable(.interrupted),
            .serverUnavailable(.webSessionRequired),
            .failed(.storage),
            .empty(nil),
            .empty(PageStateCopy(title: "暂无条目", message: "去探索页看看吧。", wireframeStyle: .grid, primaryActionTitle: "去看看")),
            .placeholder(placeholderCopy),
        ]

        for state in states {
            _ = PageStateScrollStage(canvasColor: ChogumiColors.canvas, onRefresh: {}) {
                PageStatusView(
                    state: state,
                    onPrimaryAction: {},
                    onSecondaryAction: {}
                )
            }
        }

        _ = SemanticStatusBadge(systemImage: "wifi.slash", tint: ChogumiColors.inkSecondary)
        _ = SemanticStatusBadge(systemImage: "exclamationmark.triangle")
    }

    @MainActor
    func testPageStateScrollStageCentersShortContentAndGrowsBeyondShortViewport() {
        #if canImport(AppKit)
        final class Box: @unchecked Sendable {
            var scrollContentHeight: CGFloat = 0
            var childFrame: CGRect = .zero
        }

        func measure(
            viewportHeight: CGFloat,
            contentHeight: CGFloat,
            dynamicTypeSize: DynamicTypeSize = .large
        ) -> (scrollContentHeight: CGFloat, childFrame: CGRect) {
            let box = Box()
            let view = PageStateScrollStage {
                Color.clear
                    .frame(height: contentHeight)
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .scrollView)
                    } action: { rect in
                        box.childFrame = rect
                    }
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentSize.height
            } action: { _, newHeight in
                box.scrollContentHeight = newHeight
            }
            .environment(\.dynamicTypeSize, dynamicTypeSize)
            .frame(width: 390, height: viewportHeight)

            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 390, height: viewportHeight),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            let hosting = NSHostingView(rootView: view)
            hosting.frame = NSRect(x: 0, y: 0, width: 390, height: viewportHeight)
            window.contentView = hosting
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            hosting.layoutSubtreeIfNeeded()
            window.contentView = nil
            window.close()
            return (box.scrollContentHeight, box.childFrame)
        }

        // 1. 高视口 + 矮内容：滚动舞台撑满视口并将内容垂直居中。
        let centered = measure(viewportHeight: 700, contentHeight: 180)
        XCTAssertEqual(centered.scrollContentHeight, 700, accuracy: 2)
        XCTAssertEqual(centered.childFrame.height, 180, accuracy: 2)
        XCTAssertEqual(centered.childFrame.midY, 350, accuracy: 2)

        // 2. 矮视口（如弹出键盘的搜索浮层或横屏）+ 常规字号高内容：
        //    必须按完整固有高度 + 上下留白撑开可滚区域，不被视口高度锁死或顶出上边界。
        let expectedTallHeight = 420 + ChogumiSpacing.xl * 2
        let overflow = measure(viewportHeight: 240, contentHeight: 420, dynamicTypeSize: .large)
        XCTAssertEqual(overflow.childFrame.height, 420, accuracy: 2)
        XCTAssertEqual(overflow.childFrame.minY, ChogumiSpacing.xl, accuracy: 2)
        XCTAssertEqual(overflow.scrollContentHeight, expectedTallHeight, accuracy: 2)

        // 3. 无障碍大字号下同样遵守「矮于视口居中、高于视口自由撑开可滚」规则。
        let a11yOverflow = measure(viewportHeight: 400, contentHeight: 520, dynamicTypeSize: .accessibility5)
        XCTAssertEqual(a11yOverflow.childFrame.height, 520, accuracy: 2)
        XCTAssertEqual(a11yOverflow.childFrame.minY, ChogumiSpacing.xl, accuracy: 2)
        XCTAssertEqual(a11yOverflow.scrollContentHeight, 520 + ChogumiSpacing.xl * 2, accuracy: 2)

        let a11yCentered = measure(viewportHeight: 700, contentHeight: 180, dynamicTypeSize: .accessibility5)
        XCTAssertEqual(a11yCentered.scrollContentHeight, 700, accuracy: 2)
        XCTAssertEqual(a11yCentered.childFrame.midY, 350, accuracy: 2)
        #endif
    }
}
