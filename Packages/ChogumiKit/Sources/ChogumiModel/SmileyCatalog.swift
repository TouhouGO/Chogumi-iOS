import Foundation

/// Bangumi 表情的语义、家族、编号与路径映射唯一真源（不含 CDN 域名拼接，绝对 URL 由 `ChogumiNetwork/BgmWeb` 组合）。
public enum SmileyCatalog {
    /// 表情家族，按面板页签顺序排列。
    public enum Family: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
        case tv
        case tvVS
        case tv500
        case classic
        case musume
        case blake
        case kaomoji
    }

    /// 官方页面 CSS 类决定的渲染档位（`.smile` 像素小图 vs `.smile-musume` / `.smile-blake` 动态大图）。
    public enum Scale: String, Sendable, Equatable, Hashable {
        case small
        case large
    }

    public struct Entry: Sendable, Equatable, Hashable {
        public let code: String
        public let family: Family
        /// 相对 `/img/smiles/` 的文件路径，如 `tv/15.gif`。
        public let remotePath: String

        public init(code: String, family: Family, remotePath: String) {
            self.code = code
            self.family = family
            self.remotePath = remotePath
        }
    }

    private struct Kaomoji: Sendable {
        let text: String
        let width: Int
    }

    private static let tvCodeMin = 24
    private static let tvCodeMax = 125
    private static let tvFileOffset = 23

    private static let classicCodeMin = 1
    private static let classicCodeMax = 23
    private static let classicGifCodes: Set<Int> = [11, 23]

    private static let tvVSCodeMin = 200
    private static let tvVSCodeMax = 238

    private static let tv500CodeMin = 500
    private static let tv500CodeMax = 529
    private static let tv500GifCodes: Set<Int> = [500, 501, 505, 515, 516, 517, 518, 519, 521, 522, 523]

    private static let largeFamilyMax = 118
    private static let musumeMissingCodes: Set<Int> = [97, 98]

    private static let largeFamilyOrder: [Int] =
        Array(6...42) + [100, 106, 108, 118] +
        Array(43...76) + [101, 102, 103, 99, 107, 112, 109, 110, 111, 113, 114, 115, 116, 117] +
        [97, 98] +
        Array(77...93) + [104, 105, 94, 95, 96] +
        Array(1...5)

    private static let largeFamilyNames: [String] = [
        "Bits", "硬币", "喜欢", "点赞", "收藏", "叹号", "问号", "点头", "摇头", "紧张 1",
        "紧张 2", "惊吓", "汗", "生气", "庆祝", "自我安慰", "哭 1", "哭 2", "哭 3", "死亡",
        "头晕", "呆 1", "呆 2", "呆 3", "呆(贴纸) 1", "呆(贴纸) 2", "呆(贴纸) 3", "催眠", "笑", "笑(指)",
        "害羞 1", "害羞 2", "睡觉(普通)", "睡觉(准备阶段1)", "睡觉(准备阶段2)", "睡觉 (UU)", "闲置", "闲置 2", "说话", "说话 2",
        "期待", "唱歌", "到达", "到达(拿筷子)", "到达(拿勺子)", "摇铃", "敲头", "蛋糕", "抓拍(手机)", "抓拍(摄像机)",
        "驾驶", "喝(饮料杯)", "馋(筷子)", "馋(刀叉)", "撬棍 1", "撬棍 2", "撬棍 3", "坐牢 1", "坐牢 2", "刀 1",
        "刀 2", "荧光棒 1", "荧光棒 2", "冒泡 1", "冒泡 2", "爱心 1", "爱心 2", "爱心 3", "静音 1", "静音 2",
        "记录 1", "记录 2", "红包 1", "红包 2", "玫瑰", "情书", "钱", "要米", "摸头", "说教",
        "指", "吃", "画板", "反向点赞", "点赞", "行", "打字(普通)", "打字(生气)", "打字(恼怒)", "工作(普通)",
        "工作(生气)", "工作(小睡)", "工作(疲倦)", "Raid 1", "Raid 2", "舔舔", "得分(0分)", "得分(10分)", "Bug", "加油",
        "复活节", "枪", "扩音器", "带薪拉屎(简单模式)", "带薪拉屎(困难模式)", "加载", "喷剂", "停止工作", "墨镜", "像素墨镜",
        "墨镜拿下来", "拍蝇", "胶带", "垃圾桶", "垃圾桶(闲置)", "垃圾桶(说话)", "垃圾桶(说教)", "主意",
    ]

    private static let kaomojiList: [Kaomoji] = [
        Kaomoji(text: "=A=", width: 23), Kaomoji(text: "=w=", width: 23),
        Kaomoji(text: "-w=", width: 23), Kaomoji(text: "S_S", width: 29),
        Kaomoji(text: "=v=", width: 25), Kaomoji(text: "@_@", width: 27),
        Kaomoji(text: "=W=", width: 27), Kaomoji(text: "TAT", width: 33),
        Kaomoji(text: "T_T", width: 23), Kaomoji(text: "='=", width: 26),
        Kaomoji(text: "=3=", width: 25), Kaomoji(text: "= ='", width: 24),
        Kaomoji(text: "=///=", width: 21), Kaomoji(text: "=.,=", width: 20),
        Kaomoji(text: ":P", width: 28), Kaomoji(text: "LOL", width: 27),
    ]

    private static let kaomojiNumberByText: [String: Int] = Dictionary(
        uniqueKeysWithValues: kaomojiList.enumerated().map { ($0.element.text, $0.offset + 1) }
    )

    private static let smallSmileyPixelWidth: Double = 21.0

    private static let reactionValueToCode: [Int: String] = [
        0: "bgm67",
        79: "bgm63",
        54: "bgm38",
        140: "bgm124",
        62: "bgm46",
        122: "bgm106",
        104: "bgm88",
        80: "bgm64",
        141: "bgm125",
        88: "bgm72",
        85: "bgm69",
        90: "bgm74",
        // 隐藏贴贴表情（正文与历史贴贴中会出现）
        53: "bgm37",
        92: "bgm76",
        118: "bgm102",
        60: "bgm44",
        128: "bgm112",
        47: "bgm31",
        68: "bgm52",
        137: "bgm121",
        76: "bgm60",
        132: "bgm116",
    ]

    private static let reactionCodeToValue: [String: Int] = Dictionary(
        uniqueKeysWithValues: reactionValueToCode.map { ($0.value, $0.key) }
    )

    /// 指定家族在表情面板中的全部标准 code（按面板展示顺序）。
    public static func codes(of family: Family) -> [String] {
        switch family {
        case .classic:
            return (classicCodeMin...classicCodeMax).map { "bgm\(pad2($0))" }
        case .tv:
            return (tvCodeMin...tvCodeMax).map { "bgm\($0)" }
        case .tvVS:
            return (tvVSCodeMin...tvVSCodeMax).map { "bgm\($0)" }
        case .tv500:
            return (tv500CodeMin...tv500CodeMax).map { "bgm\($0)" }
        case .musume:
            return largeFamilyOrder
                .filter { !musumeMissingCodes.contains($0) }
                .map { "musume_\(pad2($0))" }
        case .blake:
            return largeFamilyOrder.map { "blake_\(pad2($0))" }
        case .kaomoji:
            return kaomojiList.map(\.text)
        }
    }

    /// 表情中文名（仅 `musume` 与 `blake` 家族存在）。
    public static func name(of code: String) -> String? {
        guard let entry = entry(of: code) else { return nil }
        switch entry.family {
        case .musume, .blake:
            guard let suffix = entry.code.split(separator: "_", maxSplits: 1).last,
                  let number = Int(suffix),
                  number >= 1,
                  number <= largeFamilyNames.count else {
                return nil
            }
            return largeFamilyNames[number - 1]
        case .classic, .tv, .tvVS, .tv500, .kaomoji:
            return nil
        }
    }

    /// 表情占位宽高比（宽 / 高），至少为 1.0；颜文字按官方像素宽相对 21px 换算。
    public static func widthRatio(of code: String) -> Double {
        guard let bare = detectBare(code),
              let number = kaomojiNumberByText[bare] else {
            return 1.0
        }
        return max(1.0, Double(kaomojiList[number - 1].width) / smallSmileyPixelWidth)
    }

    public static func code(ofReaction value: Int) -> String? {
        reactionValueToCode[value]
    }

    public static func reaction(ofCode code: String) -> Int? {
        detect(code).flatMap { reactionCodeToValue[$0] }
    }

    /// 识别带或不带外层括号的表情写法并返回归一化 code；仅做语法识别，不校验编号是否在 CDN 存在。
    public static func detect(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let inner: String
        if trimmed.hasPrefix("("), trimmed.hasSuffix(")"), trimmed.count > 2 {
            inner = String(trimmed.dropFirst().dropLast())
        } else {
            inner = trimmed
        }
        return detectBare(inner)
    }

    /// 识别不含外层括号的表情写法；颜文字按原文精确区分大小写。
    public static func detectBare(_ code: String) -> String? {
        if kaomojiNumberByText[code] != nil {
            return code
        }
        let lower = code.lowercased()
        if isDigitsAfter(lower, prefix: "bgm") ||
            isDigitsAfter(lower, prefix: "musume_") ||
            isDigitsAfter(lower, prefix: "blake_") {
            return lower
        }
        return nil
    }

    /// 解析为真实存在的表情条目；超界或缺失编号返回 `nil`。
    public static func entry(of code: String) -> Entry? {
        guard let normalized = detectBare(code) else { return nil }
        if let number = kaomojiNumberByText[normalized] {
            return Entry(code: normalized, family: .kaomoji, remotePath: "\(number).gif")
        }
        if normalized.hasPrefix("bgm") {
            guard let id = Int(normalized.dropFirst(3)) else { return nil }
            return bgmEntry(normalized: normalized, id: id)
        }
        if normalized.hasPrefix("musume_") {
            guard let n = Int(normalized.dropFirst(7)),
                  (1...largeFamilyMax).contains(n),
                  !musumeMissingCodes.contains(n) else {
                return nil
            }
            return Entry(code: normalized, family: .musume, remotePath: "musume/musume_\(pad2(n)).gif")
        }
        if normalized.hasPrefix("blake_") {
            guard let n = Int(normalized.dropFirst(6)),
                  (1...largeFamilyMax).contains(n) else {
                return nil
            }
            return Entry(code: normalized, family: .blake, remotePath: "blake/blake_\(pad2(n)).gif")
        }
        return nil
    }

    public static func scale(of code: String) -> Scale? {
        entry(of: code).map { scale(of: $0.family) }
    }

    public static func scale(of family: Family) -> Scale {
        switch family {
        case .musume, .blake:
            .large
        case .classic, .tv, .tvVS, .tv500, .kaomoji:
            .small
        }
    }

    /// 从正文内联图片路径（如 `/img/smiles/tv/15.gif` 或完整 URL）反推表情 code。
    public static func code(fromImagePath urlOrPath: String) -> String? {
        guard let markerRange = urlOrPath.range(of: "/img/smiles/") else { return nil }
        let afterMarker = urlOrPath[markerRange.upperBound...]
        let beforeQuery = afterMarker.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first ?? afterMarker
        let clean = String(beforeQuery.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? beforeQuery)
        guard !clean.isEmpty else { return nil }

        if !clean.contains("/") {
            guard clean.hasSuffix(".gif"),
                  let number = Int(clean.dropLast(4)),
                  number >= 1,
                  number <= kaomojiList.count else {
                return nil
            }
            return kaomojiList[number - 1].text
        }

        let parts = clean.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let family = String(parts[0])
        let file = String(parts[1])
        guard !file.isEmpty, let dot = file.lastIndex(of: ".") else { return nil }
        let stem = String(file[..<dot])
        let ext = String(file[file.index(after: dot)...])

        switch family {
        case "tv":
            guard let fileIndex = Int(stem) else { return nil }
            let code = fileIndex + tvFileOffset
            return (tvCodeMin...tvCodeMax).contains(code) ? "bgm\(code)" : nil
        case "bgm":
            guard let id = Int(stem),
                  (classicCodeMin...classicCodeMax).contains(id),
                  ext == "png" || ext == "gif" else {
                return nil
            }
            return "bgm\(pad2(id))"
        case "tv_vs":
            guard stem.hasPrefix("bgm_"),
                  let id = Int(stem.dropFirst(4)),
                  (tvVSCodeMin...tvVSCodeMax).contains(id) else {
                return nil
            }
            return "bgm\(id)"
        case "tv_500":
            guard stem.hasPrefix("bgm_"),
                  let id = Int(stem.dropFirst(4)),
                  (tv500CodeMin...tv500CodeMax).contains(id) else {
                return nil
            }
            return "bgm\(id)"
        case "musume":
            guard stem.hasPrefix("musume_"), isDigitsAfter(stem, prefix: "musume_") else { return nil }
            return stem
        case "blake":
            guard stem.hasPrefix("blake_"), isDigitsAfter(stem, prefix: "blake_") else { return nil }
            return stem
        default:
            return nil
        }
    }

    // MARK: - Private

    private static func bgmEntry(normalized: String, id: Int) -> Entry? {
        switch id {
        case classicCodeMin...classicCodeMax:
            let ext = classicGifCodes.contains(id) ? "gif" : "png"
            return Entry(code: normalized, family: .classic, remotePath: "bgm/\(pad2(id)).\(ext)")
        case tvCodeMin...tvCodeMax:
            return Entry(code: normalized, family: .tv, remotePath: "tv/\(pad2(id - tvFileOffset)).gif")
        case tvVSCodeMin...tvVSCodeMax:
            return Entry(code: normalized, family: .tvVS, remotePath: "tv_vs/bgm_\(id).png")
        case tv500CodeMin...tv500CodeMax:
            let ext = tv500GifCodes.contains(id) ? "gif" : "png"
            return Entry(code: normalized, family: .tv500, remotePath: "tv_500/bgm_\(id).\(ext)")
        default:
            return nil
        }
    }

    private static func isDigitsAfter(_ value: String, prefix: String) -> Bool {
        guard value.hasPrefix(prefix), value.count > prefix.count else { return false }
        return value.dropFirst(prefix.count).allSatisfy { $0.isASCII && $0.isNumber }
    }

    private static func pad2(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }
}
