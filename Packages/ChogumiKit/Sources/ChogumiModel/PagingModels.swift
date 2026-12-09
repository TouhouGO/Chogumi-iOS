import Foundation

/// 一页数据、服务端给出的过滤前总数，以及下一页游标。
public struct PagedResult<Item: Sendable>: Sendable {
    public let items: [Item]
    public let total: Int
    public let nextOffset: Int?

    public init(items: [Item], total: Int, nextOffset: Int?) {
        self.items = items
        self.total = total
        self.nextOffset = nextOffset
    }

    public var hasMore: Bool {
        nextOffset != nil
    }
}

extension PagedResult: Equatable where Item: Equatable {}

/// 分页列表的界面状态，游标由数据层给出，不用本地长度反推。
public struct PagedList<Item: Sendable>: Sendable {
    public var items: [Item]
    public var total: Int
    public var nextOffset: Int?
    public var isLoading: Bool
    public var error: Failure?
    public var isLoadingMore: Bool
    public var loadMoreError: Failure?
    public var isRefreshing: Bool
    /// 续页未新增可见条目，保留游标等待用户继续。
    public var requiresManualContinuation: Bool

    public init(
        items: [Item] = [],
        total: Int = 0,
        nextOffset: Int? = nil,
        isLoading: Bool = true,
        error: Failure? = nil,
        isLoadingMore: Bool = false,
        loadMoreError: Failure? = nil,
        isRefreshing: Bool = false,
        requiresManualContinuation: Bool = false
    ) {
        self.items = items
        self.total = total
        self.nextOffset = nextOffset
        self.isLoading = isLoading
        self.error = error
        self.isLoadingMore = isLoadingMore
        self.loadMoreError = loadMoreError
        self.isRefreshing = isRefreshing
        self.requiresManualContinuation = requiresManualContinuation
    }

    public var hasMore: Bool {
        nextOffset != nil
    }

    /// 确认为空的唯一判定：首屏落定、无错、无条目且没有下一页（被服务端跳过而出现空页但有后续游标时不算空）。
    public var isConfirmedEmpty: Bool {
        !isLoading && error == nil && items.isEmpty && !hasMore
    }
}

extension PagedList: Equatable where Item: Equatable {}

/// 分页游标推进规则。
///
/// 服务端先按 `limit / offset` 切数据库结果集，再过滤掉不可见或 NSFW 条目，
/// 因此本页条数不足甚至为空也不代表到达末页；必须按请求/响应跨度与过滤前的 `total` 推进。
public enum PagedCursor {
    public static func nextOffset(
        offset: Int,
        requestedLimit: Int,
        total: Int,
        isEmpty: Bool,
        responseLimit: Int = 0
    ) -> Int? {
        let span = responseLimit > 0 ? responseLimit : requestedLimit
        let next = offset + span
        if total > 0 {
            return next < total ? next : nil
        }
        return isEmpty ? nil : next
    }
}
