import Foundation

/// 条目 NSFW 可见性判定：开关打开时全部可见，否则隐藏 NSFW。
public func isSubjectVisible(nsfw: Bool, showNsfw: Bool) -> Bool {
    showNsfw || !nsfw
}

private let explicitExactNames: Set<String> = [
    "r18", "r-18", "r18g", "r-18g", "18禁", "18x", "18+",
    "ntr", "寝取", "调教", "凌辱", "淫乱",
    "卖肉", "肉番",
    "成人", "成人向", "成人漫画", "成人动画",
    "色情", "涩情",
    "本子", "無修", "无修",
    "eroge",
]

private let explicitContainsFragments: [String] = [
    "里番", "エロ", "無修正", "无修正", "工口", "hentai",
    "成年コミック", "拔作", "抜きゲ",
]

private let explicitTokenNames: Set<String> = [
    "ero",
]

/// 判断标签目录词是否明确属于成人向标签（开关关闭时从建议结果剔除）。
/// 歧义词与普通题材词保留；精确词与子串词分开判断以免误伤 `"LapinTrack"`、`"ZERO-G"`、`"调教咖啡厅"`、`"成人童话"` 等词。
public func isExplicitAdultTag(_ name: String) -> Bool {
    let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !normalized.isEmpty else { return false }
    if explicitExactNames.contains(normalized) {
        return true
    }
    if explicitContainsFragments.contains(where: { normalized.contains($0) }) {
        return true
    }
    let tokens = normalized.split(whereSeparator: { !($0.isLetter || $0.isNumber) })
    return tokens.contains { explicitTokenNames.contains(String($0)) }
}
