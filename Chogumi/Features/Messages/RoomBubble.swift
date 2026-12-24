import ChogumiModel
import ChogumiUI
import SwiftUI

extension DollarsMessage {
    func nameColor(_ scheme: ColorScheme) -> Color {
        let tones = ChogumiPortraitCrestPalette.tonePair(seed: uid)
        return scheme == .dark ? tones.secondary.color.mix(with: .white, by: 0.24) :
            tones.primary.color.mix(with: .black, by: 0.18)
    }
}

/// 引用在编辑器和消息内共用摘要，只有当前仍可见的原文可以跳转。
struct RoomReplyTile: View {
    let parent: DollarsMessage?
    var mine = false
    var composing = false
    let follow: (DollarsMessage) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tint = mine ? ChogumiColors.onAccent : parent?.nameColor(scheme) ?? ChogumiColors.inkSecondary
        Button {
            if let parent { follow(parent) }
        } label: {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xxs / 2) {
                if let parent {
                    Text(verbatim: composing ? "回复 \(parent.name)" : parent.name)
                        .font(ChogumiTypography.meta.weight(.semibold))
                        .foregroundStyle(tint)
                        .padding(.trailing, ChogumiSpacing.md)
                }
                Text(verbatim: parent?.preview ?? "原消息暂不可用")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(mine ? ChogumiColors.onAccent : ChogumiColors.inkPrimary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topTrailing) {
                if !composing && parent != nil {
                    Text("”").font(ChogumiTypography.cardTitle).foregroundStyle(tint).accessibilityHidden(true)
                }
            }
            .padding(.horizontal, ChogumiSpacing.xs)
            .padding(.vertical, composing ? ChogumiSpacing.xxs / 2 : ChogumiSpacing.xxs)
            .background(composing ? Color.clear : tint.opacity(mine ? 0.16 : 0.09))
            .overlay(alignment: .leading) { Rectangle().fill(tint).frame(width: ChogumiSpacing.xxs * 0.75) }
            .clipShape(ChogumiCornerShape(radius: composing ? ChogumiRadius.xs : ChogumiRadius.sm))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(parent == nil)
        .accessibilityLabel(Text(verbatim: parent.map { "查看\($0.name)的原消息，\($0.preview)" } ?? "原消息暂不可用"))
    }
}

nonisolated private enum RoomQuote: LayoutValueKey {
    static let defaultValue = false
}

/// 依正文和引用决定气泡宽度。时间跟随最后一个内容块，放不下时单独换行。
private struct RoomMessageStack: Layout {
    private struct Plan {
        let size: CGSize
        let frames: [CGRect]
    }

    private func plan(_ proposal: ProposedViewSize, _ views: Subviews) -> Plan {
        guard let stamp = views.last else { return Plan(size: .zero, frames: []) }
        let gap = ChogumiSpacing.xxs
        let cap = proposal.width ?? .infinity
        let parts = views.dropLast()
        let sizes = parts.map { child in
            child.sizeThatFits(child[RoomQuote.self] ? .unspecified : ProposedViewSize(width: proposal.width, height: nil))
        }
        let clock = stamp.sizeThatFits(.unspecified)
        let last = sizes.last ?? .zero
        let pair = last.width + ChogumiSpacing.xs + clock.width
        let inline = pair <= cap && parts.last?[RoomQuote.self] != true
        let width = min(cap, max(sizes.map(\.width).max() ?? 0, inline ? pair : clock.width))
        var y: CGFloat = 0
        var frames: [CGRect] = []
        for (index, child) in parts.enumerated() {
            let quote = child[RoomQuote.self]
            let size = quote ? child.sizeThatFits(ProposedViewSize(width: width, height: nil)) : sizes[index]
            let rect = CGRect(x: 0, y: y, width: quote ? width : size.width, height: size.height)
            frames.append(rect)
            y = rect.maxY + gap
        }
        let bottom = inline ? max(y - gap, (frames.last?.minY ?? 0) + clock.height) : y + clock.height
        frames.append(CGRect(x: width - clock.width, y: bottom - clock.height, width: clock.width, height: clock.height))
        return Plan(size: CGSize(width: width, height: bottom), frames: frames)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        plan(proposal, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = plan(ProposedViewSize(width: bounds.width, height: nil), subviews)
        for (child, frame) in zip(subviews, result.frames) {
            child.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                        anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }
}

struct RoomBubble<Extras: View>: View {
    let message: DollarsMessage
    let starts: Bool
    let parent: DollarsMessage?
    let text: BBCodeView
    let saved: Bool
    let addressed: Bool
    let follow: (DollarsMessage) -> Void
    @ViewBuilder let extras: () -> Extras
    @State private var revealed = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        RoomMessageStack {
            if starts && !message.mine {
                Text(verbatim: message.name).font(ChogumiTypography.meta.weight(.semibold))
                    .lineLimit(1).foregroundStyle(message.nameColor(scheme))
            }
            if message.replyTo != nil {
                RoomReplyTile(parent: parent, mine: message.mine, follow: follow)
                    .layoutValue(key: RoomQuote.self, value: true)
            }
            if message.wholeMask {
                Button { revealed.toggle() } label: {
                    if revealed { text }
                    else {
                        Label("剧透内容，轻点查看", systemImage: "eye.slash.fill")
                            .font(ChogumiTypography.body)
                            .padding(.horizontal, ChogumiSpacing.xs).padding(.vertical, ChogumiSpacing.xxs)
                            .background(.quaternary, in: .capsule)
                    }
                }.buttonStyle(.plain)
            } else if !message.chatText.isEmpty {
                text
            }
            extras()
            HStack(spacing: ChogumiSpacing.xxs) {
                if saved { Image(systemName: "bookmark.fill").accessibilityLabel("已收藏") }
                if addressed { Image(systemName: "at").accessibilityLabel("提及或回复了我") }
                Text(Date(timeIntervalSince1970: TimeInterval(message.timestamp)), format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
            }
            .environment(\.timeZone, BangumiSite.displayTimeZone)
            .font(.caption2.monospacedDigit())
            .foregroundStyle(message.mine ? ChogumiColors.onAccent.opacity(0.85) : ChogumiColors.inkSecondary)
            .fixedSize()
        }
        .foregroundStyle(message.mine ? ChogumiColors.onAccent : ChogumiColors.inkPrimary)
        .accessibilityElement(children: .contain)
    }
}

struct RoomSubject: View {
    let id: Int
    let container: AppContainer
    let mine: Bool
    let open: () -> Void
    @State private var entry: UserCollectionBo?

    private var subtitle: String {
        guard let entry, entry.subjectType == .anime || entry.subjectType == .real else { return "查看条目与进度" }
        let total = [entry.subject?.totalEpisodes, entry.subject?.eps].compactMap { $0 }.first { $0 > 0 }
        return "已看 \(entry.epStatus)" + (total.map { " / \($0)" } ?? "") + " 话"
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: ChogumiSpacing.sm) {
                if let cover = entry?.subject?.coverURL {
                    SubjectPoster(rawURL: cover, quality: container.preferences?.coverQuality ?? .default, cornerRadius: ChogumiRadius.sm)
                        .frame(width: ChogumiSpacing.xxl, height: ChogumiSpacing.xxl * 1.5)
                } else {
                    Image(systemName: "tv").font(ChogumiTypography.bodyReading)
                }
                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: entry?.subject?.displayName ?? "Bangumi 条目 #\(id)")
                        .font(ChogumiTypography.meta).foregroundStyle(mine ? ChogumiColors.onAccent : ChogumiColors.inkPrimary).lineLimit(2)
                    Text(verbatim: subtitle).font(ChogumiTypography.badge).foregroundStyle(mine ? ChogumiColors.onAccent : ChogumiColors.accent)
                }
                Image(systemName: "chevron.right").font(ChogumiTypography.badge)
            }
            .padding(ChogumiSpacing.sm)
            .background((mine ? ChogumiColors.onAccent : ChogumiColors.accent).opacity(0.15), in: ChogumiCornerShape(radius: ChogumiRadius.md))
        }
        .buttonStyle(.plain)
        .task(id: id) {
            guard let session = container.accountSession else { return }
            let value = try? await container.collectionStore.cachedCollection(subjectId: id, expectedSession: session)
            if !Task.isCancelled && session == container.accountSession { entry = value }
        }
    }
}

struct RoomReactions: View {
    let message: DollarsMessage
    let viewer: Int
    let react: (String) -> Void

    var body: some View {
        let groups = Dictionary(grouping: message.reactions.values, by: { $0 })
        ViewThatFits(in: .horizontal) {
            chips(groups).fixedSize()
            ScrollView(.horizontal) { chips(groups) }.scrollIndicators(.hidden)
        }
    }

    private func chips(_ groups: [String: [String]]) -> some View {
        HStack(spacing: ChogumiSpacing.xxs) {
            ForEach(groups.keys.sorted(), id: \.self) { emoji in
                Button { react(emoji) } label: {
                    Text(verbatim: "\(emoji) \(groups[emoji]?.count ?? 0)")
                        .font(ChogumiTypography.reactionCount)
                        .padding(.horizontal, ChogumiSpacing.xs).padding(.vertical, ChogumiSpacing.xxs)
                        .background((message.mine ? ChogumiColors.onAccent : ChogumiColors.accent)
                            .opacity(message.reactions[viewer] == emoji ? 0.28 : 0.13), in: .capsule)
                }.buttonStyle(.plain)
            }
        }
    }
}
