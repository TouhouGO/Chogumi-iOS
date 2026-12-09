import ChogumiModel
import Foundation

/// bgm.tv 网页数据抓取客户端（不带 OAuth 令牌，网页认 cookie 不认 Bearer）。
public final class WebPageAPI: Sendable {
    public static let defaultColdPageRetryDelayMillis: UInt64 = 5_000
    public static let defaultColdPageAttempts: Int = 20

    private static let chartSetsVariable = "CHART_SETS"
    private static let scoreField = "title"
    private static let scoreLevels = 10

    private let client: APIClient
    private let retryDelayMillis: UInt64
    private let maxAttempts: Int
    private let sleepMillis: @Sendable (UInt64) async throws -> Void

    public init(
        client: APIClient,
        retryDelayMillis: UInt64 = WebPageAPI.defaultColdPageRetryDelayMillis,
        maxAttempts: Int = WebPageAPI.defaultColdPageAttempts,
        sleepMillis: @escaping @Sendable (UInt64) async throws -> Void = {
            try await Task.sleep(for: .milliseconds($0))
        }
    ) {
        self.client = client
        self.retryDelayMillis = retryDelayMillis
        self.maxAttempts = max(1, maxAttempts)
        self.sleepMillis = sleepMillis
    }

    /// 抓取并解析作品「透视」统计页图表。
    ///
    /// 冷缓存页服务端现算期间会持续返回 502（实测大型作品可达 ~80s），
    /// 遇到 5xx 按固定间隔重试直至返回 200 或耗尽尝试次数。
    public func getSubjectStatsCharts(subjectId: Int) async throws -> [String: StatsChartSet] {
        let url = BgmWeb.subjectStatsURL(id: subjectId)
        var attempt = 1
        while true {
            try Task.checkCancellation()
            do {
                let data = try await client.sendData(
                    APIRequest(method: "GET", url: url, accessToken: nil)
                )
                guard let html = String(data: data, encoding: .utf8) else {
                    throw Failure.badResponse
                }
                return try Self.parseStatsCharts(html: html)
            } catch let statusError as HTTPStatusError where (500...599).contains(statusError.statusCode) {
                if attempt >= maxAttempts {
                    throw statusError
                }
                attempt += 1
                try await sleepMillis(retryDelayMillis)
            }
        }
    }

    /// 从透视页 HTML 提取内嵌脚本赋值 `CHART_SETS = { ... }` 并拆成各维度的 1–10 分人数表。
    public static func parseStatsCharts(html: String) throws -> [String: StatsChartSet] {
        guard let jsonText = assignedObject(in: html, name: chartSetsVariable),
              let data = jsonText.data(using: .utf8),
              let rawObject = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure.badResponse
        }

        var result: [String: StatsChartSet] = [:]
        for (chartName, chartValue) in rawObject {
            guard let chartDict = chartValue as? [String: Any],
                  let rows = chartDict["data"] as? [Any] else {
                continue
            }
            result[chartName] = StatsChartSet(counts: counts(from: rows))
        }
        return result
    }

    private static func counts(from rows: [Any]) -> [String: [Int]] {
        var countsByGroup: [String: [Int]] = [:]
        for rawRow in rows {
            guard let fields = rawRow as? [String: Any],
                  let score = intValue(fields[scoreField]),
                  (1...scoreLevels).contains(score) else {
                continue
            }
            for (group, value) in fields where group != scoreField {
                guard let count = intValue(value) else { continue }
                var levels = countsByGroup[group] ?? Array(repeating: 0, count: scoreLevels)
                levels[score - 1] = count
                countsByGroup[group] = levels
            }
        }
        return countsByGroup
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let number = raw as? NSNumber {
            // 排除 JSON 布尔值（NSNumber 在 Foundation 中会桥接 Bool）
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return nil
            }
            let doubleVal = number.doubleValue
            guard doubleVal.isFinite, doubleVal == floor(doubleVal) else { return nil }
            return number.intValue
        }
        if let text = raw as? String {
            return Int(text)
        }
        return nil
    }

    private static func assignedObject(in text: String, name: String) -> String? {
        var searchStart = text.startIndex
        while let matchRange = text.range(of: name, range: searchStart..<text.endIndex) {
            searchStart = matchRange.upperBound
            guard let equalsIndex = firstNonWhitespaceIndex(in: text, from: searchStart),
                  text[equalsIndex] == "=" else {
                continue
            }
            let afterEquals = text.index(after: equalsIndex)
            guard let braceStart = firstNonWhitespaceIndex(in: text, from: afterEquals),
                  text[braceStart] == "{" else {
                continue
            }
            return balancedObject(in: text, from: braceStart)
        }
        return nil
    }

    private static func firstNonWhitespaceIndex(in text: String, from start: String.Index) -> String.Index? {
        var index = start
        while index < text.endIndex {
            if !text[index].isWhitespace {
                return index
            }
            index = text.index(after: index)
        }
        return nil
    }

    private static func balancedObject(in text: String, from start: String.Index) -> String? {
        var depth = 0
        var inString = false
        var escaped = false
        var index = start
        while index < text.endIndex {
            let char = text[index]
            if inString {
                if escaped {
                    escaped = false
                } else if char == "\\" {
                    escaped = true
                } else if char == "\"" {
                    inString = false
                }
            } else {
                switch char {
                case "\"":
                    inString = true
                case "{":
                    depth += 1
                case "}":
                    depth -= 1
                    if depth == 0 {
                        let end = text.index(after: index)
                        return String(text[start..<end])
                    }
                default:
                    break
                }
            }
            index = text.index(after: index)
        }
        return nil
    }
}
