import ChogumiModel
import ChogumiNetwork
import Foundation

/// 一次取全分页列表时单页携带的条目、服务端总条数与实际响应跨度。
public struct PageSlice<Item: Sendable>: Sendable {
    public let data: [Item]
    public let total: Int
    public let responseLimit: Int

    public init(data: [Item], total: Int, responseLimit: Int = 0) {
        self.data = data
        self.total = total
        self.responseLimit = responseLimit
    }
}

extension PageSlice: Equatable where Item: Equatable {}

public extension V0PagedDTO {
    func toSlice() -> PageSlice<Item> {
        PageSlice(data: data, total: total, responseLimit: limit)
    }

    func toPagedResult(offset: Int, requestedLimit: Int) -> PagedResult<Item> {
        PagedResult(
            items: data,
            total: total,
            nextOffset: PagedCursor.nextOffset(
                offset: offset,
                requestedLimit: requestedLimit,
                total: total,
                isEmpty: data.isEmpty,
                responseLimit: limit
            )
        )
    }
}

public extension P1PagedDTO {
    func toSlice() -> PageSlice<Item> {
        PageSlice(data: data, total: total, responseLimit: 0)
    }

    func toPagedResult<Mapped: Sendable>(
        offset: Int,
        limit: Int,
        transform: (Item) -> Mapped
    ) -> PagedResult<Mapped> {
        PagedResult(
            items: data.map(transform),
            total: total,
            nextOffset: PagedCursor.nextOffset(
                offset: offset,
                requestedLimit: limit,
                total: total,
                isEmpty: data.isEmpty
            )
        )
    }
}

/// 按 `offset` 取全整个分页列表。
///
/// - 服务端给出 `total > 0` 时，首屏拿到 `total` 后并发拉取其余所有页，只多一轮往返；
/// - 服务端未给出 `total` 时逐页顺次拉取直至空页；
/// - 相邻两页非空且完全相同视作分页未前进，抛出 `Failure.badResponse` 防止死循环或误覆本地数据。
public func fetchAllPages<Item: Sendable & Equatable>(
    limit: Int,
    maxRows: Int = .max,
    maxConcurrentPages: Int? = nil,
    fetchPage: @escaping @Sendable (Int, Int) async throws -> PageSlice<Item>
) async throws -> [Item] {
    guard limit > 0, maxRows > 0 else { return [] }

    let first = try await fetchPage(0, limit)
    var slices: [PageSlice<Item>] = [first]

    if first.total > 0 {
        let cappedTotal = min(first.total, maxRows)
        var offsets: [Int] = []
        var cursor = 0
        while let next = PagedCursor.nextOffset(
            offset: cursor,
            requestedLimit: limit,
            total: cappedTotal,
            isEmpty: true,
            responseLimit: first.responseLimit
        ) {
            offsets.append(next)
            cursor = next
        }

        if !offsets.isEmpty {
            let indexedSlices = try await fetchIndexedOffsets(
                offsets: offsets,
                limit: limit,
                maxConcurrentPages: maxConcurrentPages,
                fetchPage: fetchPage
            )
            slices.append(contentsOf: indexedSlices)
        }

        for index in 1..<slices.count {
            try requirePageAdvanced(previous: slices[index - 1], next: slices[index])
        }
    } else {
        var offset = 0
        var last = first
        var collectedRows = first.data.count
        while collectedRows < maxRows {
            guard let nextOffset = PagedCursor.nextOffset(
                offset: offset,
                requestedLimit: limit,
                total: last.total,
                isEmpty: last.data.isEmpty,
                responseLimit: last.responseLimit
            ) else {
                break
            }
            offset = nextOffset
            let nextSlice = try await fetchPage(offset, limit)
            try requirePageAdvanced(previous: last, next: nextSlice)
            slices.append(nextSlice)
            last = nextSlice
            collectedRows += nextSlice.data.count
        }
    }

    let combined = slices.flatMap(\.data)
    return combined.count > maxRows ? Array(combined.prefix(maxRows)) : combined
}

private func fetchIndexedOffsets<Item: Sendable>(
    offsets: [Int],
    limit: Int,
    maxConcurrentPages: Int?,
    fetchPage: @escaping @Sendable (Int, Int) async throws -> PageSlice<Item>
) async throws -> [PageSlice<Item>] {
    let concurrencyLimit = max(1, maxConcurrentPages ?? offsets.count)
    return try await withThrowingTaskGroup(of: (Int, PageSlice<Item>).self) { group in
        var nextIndex = 0
        let initialBatch = min(concurrencyLimit, offsets.count)
        while nextIndex < initialBatch {
            let index = nextIndex
            let offset = offsets[index]
            nextIndex += 1
            group.addTask {
                (index, try await fetchPage(offset, limit))
            }
        }

        var ordered = Array<PageSlice<Item>?>(repeating: nil, count: offsets.count)
        while let (completedIndex, slice) = try await group.next() {
            ordered[completedIndex] = slice
            if nextIndex < offsets.count {
                let index = nextIndex
                let offset = offsets[index]
                nextIndex += 1
                group.addTask {
                    (index, try await fetchPage(offset, limit))
                }
            }
        }
        return ordered.compactMap { $0 }
    }
}

private func requirePageAdvanced<Item: Equatable>(
    previous: PageSlice<Item>,
    next: PageSlice<Item>
) throws {
    if !next.data.isEmpty && next.data == previous.data {
        throw Failure.badResponse
    }
}
