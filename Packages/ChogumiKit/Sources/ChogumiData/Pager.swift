import ChogumiModel
import Foundation

/// 分页列表的首屏加载、条件记忆切换、下拉刷新、触底续取与本地视图重算器。
/// 同一时刻仅有一路主分页请求在途；新刷新或条件切换会作废旧请求世代。
@MainActor
public final class Pager<RawItem: Sendable, ShownItem: Sendable> {
    public static var defaultRememberedCapacity: Int { 8 }

    private final class ReloadState {
        let generation: Int
        var loadMoreWanted = false

        let onFailure: (@MainActor (Failure) -> Void)?

        init(generation: Int, onFailure: (@MainActor (Failure) -> Void)?) {
            self.onFailure = onFailure
            self.generation = generation
        }
    }

    private struct PagerKey: Hashable, Sendable {
        private let typeID: ObjectIdentifier
        private let raw: any Hashable & Sendable
        private let equals: @Sendable (Any) -> Bool
        private let hashInto: @Sendable (inout Hasher) -> Void

        init<K: Hashable & Sendable>(_ key: K) {
            self.typeID = ObjectIdentifier(K.self)
            self.raw = key
            self.equals = { other in
                guard let typed = other as? K else { return false }
                return key == typed
            }
            self.hashInto = { hasher in
                hasher.combine(key)
            }
        }

        static func == (lhs: PagerKey, rhs: PagerKey) -> Bool {
            lhs.typeID == rhs.typeID && lhs.equals(rhs.raw)
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(typeID)
            hashInto(&hasher)
        }
    }

    private struct Remembered: Sendable {
        let list: PagedList<ShownItem>
        let fetched: [RawItem]
    }

    private let read: () -> PagedList<ShownItem>
    private let write: ((inout PagedList<ShownItem>) -> Void) -> Void
    private let present: ([RawItem]) -> [ShownItem]
    private let idOf: ((RawItem) -> AnyHashable)?
    private let fetchFirstShown: (@Sendable () async throws -> Outcome<PagedResult<RawItem>>)?
    private let fetchPage: @Sendable (Int) async throws -> Outcome<PagedResult<RawItem>>

    private var generation = 0
    private var fetched: [RawItem] = []
    private var fetchedIds = Set<AnyHashable>()
    private var activeTask: Task<Void, Never>?
    private var reloadState: ReloadState?
    private var shownKey: PagerKey?
    private var remembered: LRUCache<PagerKey, Remembered>

    public init(
        rememberedCapacity: Int = Pager.defaultRememberedCapacity,
        read: @escaping () -> PagedList<ShownItem>,
        write: @escaping ((inout PagedList<ShownItem>) -> Void) -> Void,
        idOf: ((RawItem) -> AnyHashable)? = nil,
        present: @escaping ([RawItem]) -> [ShownItem],
        fetchFirstShown: (@Sendable () async throws -> Outcome<PagedResult<RawItem>>)? = nil,
        fetchPage: @escaping @Sendable (Int) async throws -> Outcome<PagedResult<RawItem>>
    ) {
        self.remembered = LRUCache<PagerKey, Remembered>(maxCount: rememberedCapacity)
        self.read = read
        self.write = write
        self.present = present
        self.idOf = idOf
        self.fetchFirstShown = fetchFirstShown
        self.fetchPage = fetchPage
    }

    public convenience init(
        rememberedCapacity: Int = Pager.defaultRememberedCapacity,
        read: @escaping () -> PagedList<ShownItem>,
        write: @escaping ((inout PagedList<ShownItem>) -> Void) -> Void,
        idOf: ((RawItem) -> AnyHashable)? = nil,
        fetchFirstShown: (@Sendable () async throws -> Outcome<PagedResult<ShownItem>>)? = nil,
        fetchPage: @escaping @Sendable (Int) async throws -> Outcome<PagedResult<ShownItem>>
    ) where RawItem == ShownItem {
        self.init(
            rememberedCapacity: rememberedCapacity,
            read: read,
            write: write,
            idOf: idOf,
            present: { $0 },
            fetchFirstShown: fetchFirstShown,
            fetchPage: fetchPage
        )
    }

    isolated deinit {
        activeTask?.cancel()
    }

    /// 当前是否存在在途分页任务（首屏、刷新或触底续取）。
    public var isActive: Bool {
        activeTask != nil
    }

    /// 等待当前在途分页任务落定（若当前空闲则立即返回）。
    public func waitForIdle() async {
        if let task = activeTask {
            await task.value
        }
    }

    /// 切换到 `key` 对应条件：近期离开且已落定的条件直接恢复（不重拉、不闪骨架），未缓存时走首屏加载。
    public func show<Key: Hashable & Sendable>(_ key: Key, keepItems: Bool = false) {
        let pagerKey = PagerKey(key)
        if shownKey == pagerKey {
            refresh(keepItems: keepItems)
            return
        }
        rememberShown()
        shownKey = pagerKey
        if let back = remembered.value(forKey: pagerKey) {
            remembered.removeValue(forKey: pagerKey)
            activeTask?.cancel()
            activeTask = nil
            reloadState = nil
            generation += 1
            replaceFetched(with: back.fetched)
            write { $0 = back.list }
            return
        }
        restart(keepItems: keepItems, firstShow: true)
    }

    /// 作废在途请求并清空当前展示列表（仍记住离开的已落定条件）。
    public func clear() {
        rememberShown()
        shownKey = nil
        activeTask?.cancel()
        activeTask = nil
        reloadState = nil
        generation += 1
        replaceFetched(with: [])
        write { $0 = PagedList<ShownItem>(isLoading: false) }
    }

    /// 清空已展示条目（`keepItems: true` 时新结果到手前保留旧条目防高度跳动）并重取首屏。
    public func refresh(keepItems: Bool = false) {
        restart(keepItems: keepItems, firstShow: false)
    }

    /// 同一账号取得新凭据后仅重试在途（或因该换代失败）的请求，保留已落定的列表与游标。
    public func resumeAfterSessionChange() {
        let list = read()
        if let previousReload = reloadState {
            reload(showIndicator: list.isRefreshing, onFailure: previousReload.onFailure)
            reloadState?.loadMoreWanted = previousReload.loadMoreWanted
        } else if list.isLoadingMore || list.loadMoreError == .sessionChanged {
            activeTask?.cancel()
            generation += 1
            write { $0.isLoadingMore = false }
            loadMore()
        } else if isActive || list.error == .sessionChanged {
            refresh(keepItems: !list.items.isEmpty)
        }
    }

    /// 原地改写已取到的原始数据（例如移除/编辑条目），作废在途请求，游标不变。
    public func edit(_ transform: ([RawItem]) -> [RawItem]) {
        guard !read().isLoading else { return }
        activeTask?.cancel()
        activeTask = nil
        reloadState = nil
        generation += 1
        replaceFetched(with: transform(fetched))
        let shown = present(fetched)
        write { list in
            list.items = shown
            list.isRefreshing = false
            list.isLoadingMore = false
        }
    }

    /// 保留当前已显示条目并重新拉取首屏（下拉刷新）；若在途触发触底续取，将在刷新落定后补发。
    /// `showIndicator: false` 用于后台静默刷新；已有内容且刷新失败时通过 `onFailure` 回传失败原因并保留既有列表。
    public func reload(
        showIndicator: Bool = true,
        onFailure: (@MainActor (Failure) -> Void)? = nil
    ) {
        let current = read()
        if current.isLoading || current.items.isEmpty {
            refresh()
            return
        }
        generation += 1
        let gen = generation
        activeTask?.cancel()
        let state = ReloadState(generation: gen, onFailure: onFailure)
        reloadState = state
        write { list in
            if showIndicator {
                list.isRefreshing = true
            }
            list.isLoadingMore = false
            list.loadMoreError = nil
        }
        activeTask = Task { [weak self] in
            guard let self else { return }
            let outcome = await self.load(offset: 0, generation: gen, firstShow: false)
            guard gen == self.generation else { return }
            self.reloadState = nil
            self.activeTask = nil
            switch outcome {
            case .success:
                if state.loadMoreWanted {
                    self.loadMore()
                }
            case .failed(let failure):
                self.write { $0.isRefreshing = false }
                onFailure?(failure)
            case nil:
                self.write { $0.isRefreshing = false }
            }
        }
    }

    /// 触底续取下一页。
    public func loadMore() {
        let state = read()
        guard let offset = state.nextOffset, !state.isLoading, !state.isLoadingMore else {
            return
        }
        if let reloadState, reloadState.generation == generation {
            reloadState.loadMoreWanted = true
            return
        }
        let gen = generation
        write { list in
            list.isLoadingMore = true
            list.loadMoreError = nil
        }
        activeTask = Task { [weak self] in
            guard let self else { return }
            _ = await self.load(offset: offset, generation: gen, firstShow: false)
            if gen == self.generation {
                self.activeTask = nil
            }
        }
    }

    /// 外部展示条件变化时，按已取到的原始数据重新映射展示列表。
    public func represent() {
        guard !fetched.isEmpty else { return }
        let shown = present(fetched)
        write { $0.items = shown }
    }

    private func rememberShown() {
        guard let key = shownKey else { return }
        let current = read()
        guard !current.isLoading, current.error == nil else { return }
        var settled = current
        settled.isLoadingMore = false
        settled.isRefreshing = false
        remembered.setValue(Remembered(list: settled, fetched: fetched), forKey: key)
    }

    private func restart(keepItems: Bool, firstShow: Bool) {
        generation += 1
        let gen = generation
        activeTask?.cancel()
        reloadState = nil
        replaceFetched(with: [])
        write { list in
            if keepItems && !list.items.isEmpty {
                list.nextOffset = nil
                list.isLoadingMore = false
                list.loadMoreError = nil
                list.error = nil
                list.isRefreshing = false
            } else {
                list = PagedList<ShownItem>(isLoading: true)
            }
        }
        activeTask = Task { [weak self] in
            guard let self else { return }
            _ = await self.load(offset: 0, generation: gen, firstShow: firstShow)
            if gen == self.generation {
                self.activeTask = nil
            }
        }
    }

    private func load(offset: Int, generation gen: Int, firstShow: Bool) async -> Outcome<Void>? {
        let result: Outcome<PagedResult<RawItem>>
        do {
            if firstShow, let fetchFirstShown {
                result = try await fetchFirstShown()
            } else {
                result = try await fetchPage(offset)
            }
        } catch is CancellationError {
            return nil
        } catch {
            result = .failed((try? classifyFailure(error)) ?? .unknown)
        }

        guard gen == generation, !Task.isCancelled else {
            return nil
        }

        switch result {
        case .success(let page):
            accept(offset: offset, page: page)
            return .success(())
        case .failed(let failure):
            if reloadState?.generation == gen {
                // 下拉刷新失败保留当前已展示内容。
                return .failed(failure)
            }
            write { list in
                if offset == 0 {
                    list = PagedList(isLoading: false, error: failure)
                } else {
                    list.isLoadingMore = false
                    list.loadMoreError = failure
                }
            }
            return .failed(failure)
        }
    }

    private func accept(offset: Int, page: PagedResult<RawItem>) {
        if offset == 0 {
            replaceFetched(with: page.items)
        } else {
            appendFetched(page.items)
        }
        let shown = present(fetched)
        write { list in
            list.requiresManualContinuation = offset != 0 && shown.count <= list.items.count && page.nextOffset != nil
            list.items = shown
            if offset == 0 {
                list.total = page.total
            }
            list.nextOffset = page.nextOffset
            list.isLoading = false
            list.error = nil
            list.isLoadingMore = false
            list.loadMoreError = nil
            list.isRefreshing = false
        }
    }

    private func replaceFetched(with items: [RawItem]) {
        fetched.removeAll(keepingCapacity: !items.isEmpty)
        fetchedIds.removeAll(keepingCapacity: !items.isEmpty)
        appendFetched(items)
    }

    private func appendFetched(_ items: [RawItem]) {
        guard let idOf else {
            fetched.append(contentsOf: items)
            return
        }
        for item in items where fetchedIds.insert(idOf(item)).inserted {
            fetched.append(item)
        }
    }
}
