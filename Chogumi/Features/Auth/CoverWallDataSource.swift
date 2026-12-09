import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation

/// 原墙背景封面墙数据源：仅从 `CalendarRepository.getCalendar(refresh: false)` 读取经 NSFW 过滤的放送表条目，
/// 按在看热度提取并去重原始封面地址交由唯一 `SubjectPoster` 原语渲染，离线或空缓存时保持空数组由视图回落至日/夜色调占位。
@Observable
@MainActor
final class CoverWallDataSource {
    nonisolated static let tileCoverWidthPx = 400
    nonisolated static let maxCoverCount = 24

    private(set) var coverRawURLs: [String] = []
    let coverQuality: CoverQuality

    @ObservationIgnored private let calendarRepository: CalendarRepository
    @ObservationIgnored private let mediaURLResolver: any MediaURLResolving
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(
        calendarRepository: CalendarRepository,
        mediaURLResolver: any MediaURLResolving,
        coverQuality: CoverQuality = .auto
    ) {
        self.calendarRepository = calendarRepository
        self.mediaURLResolver = mediaURLResolver
        self.coverQuality = coverQuality
    }

    convenience init(container: AppContainer) {
        self.init(
            calendarRepository: container.calendarRepository,
            mediaURLResolver: container.mediaURLResolver,
            coverQuality: container.preferences?.coverQuality ?? .default
        )
    }

    isolated deinit {
        loadTask?.cancel()
    }

    /// 开始订阅放送表缓存与后台刷新流；重复调用会取消前一次未完成订阅。
    func start() {
        loadTask?.cancel()
        let calendarRepository = self.calendarRepository
        let mediaURLResolver = self.mediaURLResolver
        let coverQuality = self.coverQuality

        loadTask = Task { [weak self] in
            let stream = calendarRepository.getCalendar(refresh: false)
            for await load in stream {
                guard !Task.isCancelled, let self else { break }
                if case .ready(let calendar, _) = load {
                    let resolved = Self.extractCoverRawURLs(
                        from: calendar,
                        resolver: mediaURLResolver,
                        quality: coverQuality
                    )
                    if self.coverRawURLs != resolved {
                        self.coverRawURLs = resolved
                    }
                }
            }
            if !Task.isCancelled {
                self?.loadTask = nil
            }
        }
    }

    /// 停止并取消当前放送表封面观察任务。
    func stop() {
        loadTask?.cancel()
        loadTask = nil
    }

    /// 从按星期分组的放送表提取可解析的唯一原始封面地址（按在看热度降序、星期与条目 ID 保序）。
    nonisolated static func extractCoverRawURLs(
        from calendar: [Int: [CalendarItemBo]],
        resolver: any MediaURLResolving,
        quality: CoverQuality = .auto,
        widthPx: Int = tileCoverWidthPx,
        limit: Int = maxCoverCount
    ) -> [String] {
        guard limit > 0 else { return [] }

        var ranked: [(weekday: Int, item: CalendarItemBo)] = []
        for weekday in calendar.keys.sorted() {
            for item in calendar[weekday] ?? [] {
                ranked.append((weekday: weekday, item: item))
            }
        }

        ranked.sort { lhs, rhs in
            if lhs.item.watchers != rhs.item.watchers {
                return lhs.item.watchers > rhs.item.watchers
            }
            if lhs.weekday != rhs.weekday {
                return lhs.weekday < rhs.weekday
            }
            return lhs.item.subject.id < rhs.item.subject.id
        }

        var seen = Set<String>()
        var rawURLs: [String] = []
        rawURLs.reserveCapacity(min(ranked.count, limit))

        for entry in ranked {
            guard let rawCover = entry.item.subject.coverURL,
                  let resolved = resolver.coverURL(raw: rawCover, quality: quality, widthPx: widthPx) else {
                continue
            }
            if seen.insert(resolved.absoluteString).inserted {
                rawURLs.append(rawCover)
                if rawURLs.count >= limit {
                    break
                }
            }
        }

        return rawURLs
    }
}
