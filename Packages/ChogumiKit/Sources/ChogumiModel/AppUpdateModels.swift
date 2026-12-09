import Foundation

/// 一个已发布的应用版本：
/// - `versionCode` 为版本新旧与忽略判定的唯一整数依据（正式版与预发布版共用单调递增序列，对应 iOS `CFBundleVersion`）；
/// - `sha256` 为 64 位小写十六进制摘要，安装包下载完成后须流式核验一致方可交付导出；
/// - `notes` 为经 `releaseNotesTextOf` 清洗后的纯文本更新说明，未提供或拉取失败时为 `nil`；
/// - `notesKnown` 标记该版本是否已完成说明解析（预发布列表响应自带 `body` 时为 `true`，避免重复请求）。
public struct AppRelease: Sendable, Equatable, Hashable {
    public let versionName: String
    public let versionCode: Int
    public let ipaFileName: String
    public let ipaURL: URL
    public let sha256: String
    public let isPrerelease: Bool
    public let notes: String?
    public let notesKnown: Bool

    public init(
        versionName: String,
        versionCode: Int,
        ipaFileName: String,
        ipaURL: URL,
        sha256: String,
        isPrerelease: Bool = false,
        notes: String? = nil,
        notesKnown: Bool = false
    ) {
        self.versionName = versionName
        self.versionCode = versionCode
        self.ipaFileName = ipaFileName
        self.ipaURL = ipaURL
        self.sha256 = sha256.lowercased()
        self.isPrerelease = isPrerelease
        self.notes = notes
        self.notesKnown = notesKnown
    }

    /// 返回填入已解析更新说明后的副本，并将 `notesKnown` 标为 `true`。
    public func withResolvedNotes(_ resolvedNotes: String?) -> AppRelease {
        AppRelease(
            versionName: versionName,
            versionCode: versionCode,
            ipaFileName: ipaFileName,
            ipaURL: ipaURL,
            sha256: sha256,
            isPrerelease: isPrerelease,
            notes: resolvedNotes,
            notesKnown: true
        )
    }
}

/// 自动检查更新的频率间隔；未识别持久化值统一回落 `.daily`。
public enum UpdateCheckInterval: String, Codable, CaseIterable, Sendable, Equatable, Hashable, Identifiable {
    case everyLaunch
    case daily
    case weekly

    public static let `default`: UpdateCheckInterval = .daily

    public var id: String { rawValue }

    public var intervalMillis: Int64 {
        switch self {
        case .everyLaunch:
            0
        case .daily:
            24 * 60 * 60 * 1_000
        case .weekly:
            7 * 24 * 60 * 60 * 1_000
        }
    }
}

/// 设置「版本更新」页中「立即检查」行的状态。
/// 发现新版本时行状态回到 `.idle`，由全局新版本面板承接展示。
public enum ManualUpdateCheck: Sendable, Equatable, Hashable {
    case idle
    case checking
    case upToDate
}

/// 应用内下载与流式校验 `.ipa` 安装包的状态机。
public enum UpdateDownloadState: Sendable, Equatable {
    case idle
    case downloading(release: AppRelease, receivedBytes: Int64, totalBytes: Int64?, isVerifying: Bool)
    case ready(release: AppRelease, fileURL: URL, fileSizeBytes: Int64)
    case failed(release: AppRelease, failure: Failure)
}

/// 是否应当向用户提示更新、提示哪一版的唯一纯函数判定：
/// 当 `enabled` 开启，且远端版本 `versionCode` 同时高于当前已装版本与用户已忽略版本时返回该版本。
/// 忽略某一版会一并抑制该版及更早版本，后续更高 `versionCode` 的新版本照常提示。
public func updateOfferOf(
    enabled: Bool,
    latest: AppRelease?,
    installedVersionCode: Int,
    ignoredVersionCode: Int?
) -> AppRelease? {
    guard enabled, let latest else { return nil }
    let baseline = max(installedVersionCode, ignoredVersionCode ?? 0)
    return latest.versionCode > baseline ? latest : nil
}

/// 当前前台时机是否到达自动检查更新条件的唯一纯函数判定：
/// - `enabled == false` 时永不触发；
/// - `.everyLaunch` 仅在进程冷启动首次进入前台（`isColdLaunch == true`）时触发，后台切回前台不重复触发；
/// - `.daily` 与 `.weekly` 在从未检查过、系统时间回拨（`nowMillis < lastCheckedAtMillis`）或距上次成功检查已满间隔时触发。
public func updateCheckDue(
    enabled: Bool = true,
    interval: UpdateCheckInterval,
    isColdLaunch: Bool,
    lastCheckedAtMillis: Int64?,
    nowMillis: Int64
) -> Bool {
    guard enabled else { return false }
    switch interval {
    case .everyLaunch:
        return isColdLaunch
    case .daily, .weekly:
        guard let lastCheckedAtMillis else { return true }
        if nowMillis < lastCheckedAtMillis {
            return true
        }
        let (elapsed, overflow) = nowMillis.subtractingReportingOverflow(lastCheckedAtMillis)
        if overflow {
            return true
        }
        return elapsed >= interval.intervalMillis
    }
}

/// 将 GitHub Release 发布说明（Markdown 原文）清洗为适合更新面板阅读的纯文本：
/// 先将 CRLF 与孤立 CR 统一归一化为 LF，再逐行剥离标题 `#`、引用 `>`、列表 `*`/`+`/`-`、
/// 链接 `[text](url)`、代码围栏、行内反引号与加粗标记 `**`/`__`，压缩多余空行；空白内容返回 `nil`。
public func releaseNotesTextOf(_ rawMarkdown: String?) -> String? {
    guard let rawMarkdown else { return nil }
    let normalized = rawMarkdown
        .replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\r", with: "\n")

    let rawLines = normalized.split(separator: "\n", omittingEmptySubsequences: false)
    var cleanedLines: [String] = []
    cleanedLines.reserveCapacity(rawLines.count)

    for rawLine in rawLines {
        var line = trimTrailingHorizontalSpaces(String(rawLine))

        // 跳过纯代码围栏行（如 ``` 或 ```swift）
        if line.wholeMatch(of: /^[ \t]*`{3,}[^`]*$/) != nil {
            cleanedLines.append("")
            continue
        }

        // 剥离行首可叠写的标题（#..######）与引用（>）前缀
        line = line.replacing(/^(?:[ \t]*(?:#{1,6}|>)[ \t]*)+/, with: "")

        // 统一无序列表项前缀为 "- "
        line = line.replacing(/^[ \t]*[*+-][ \t]+/, with: "- ")

        // 剥离图片与普通行内链接，保留可读标签文字
        line = line.replacing(/!\[([^\]]*)\]\([^)\n]+\)/) { match in
            match.1
        }
        line = line.replacing(/\[([^\]]+)\]\([^)\n]+\)/) { match in
            match.1
        }

        // 剥离粗体与行内代码反引号标记
        line = line
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "`", with: "")

        cleanedLines.append(trimTrailingHorizontalSpaces(line))
    }

    let joined = cleanedLines
        .joined(separator: "\n")
        .replacing(/\n{3,}/, with: "\n\n")
        .trimmingCharacters(in: .whitespacesAndNewlines)

    return joined.isEmpty ? nil : joined
}

private func trimTrailingHorizontalSpaces(_ text: String) -> String {
    var end = text.endIndex
    while end > text.startIndex {
        let prev = text.index(before: end)
        let ch = text[prev]
        if ch == " " || ch == "\t" {
            end = prev
        } else {
            break
        }
    }
    return String(text[..<end])
}
