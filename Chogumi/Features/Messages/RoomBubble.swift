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
        // SwiftUI 放置气泡时会对齐像素。为并排的时间预留完整宽度，避免二次测量时差半个像素就换行。
        let pair = (last.width + ChogumiSpacing.xs + clock.width).rounded(.up)
        let inline = pair <= cap && parts.last?[RoomQuote.self] != true
        let width = min(cap, max(sizes.map(\.width).max() ?? 0, inline ? pair : clock.width).rounded(.up))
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
    let online: Bool
    let follow: (DollarsMessage) -> Void
    let showActions: () -> Void
    @Binding var revealed: Bool
    @ViewBuilder let extras: () -> Extras
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        RoomMessageStack {
            if starts && !message.mine {
                HStack(spacing: ChogumiSpacing.xs) {
                    Text(verbatim: message.name).font(ChogumiTypography.meta.weight(.semibold))
                        .foregroundStyle(message.nameColor(scheme))
                    if online {
                        Text("在线").font(.caption2).foregroundStyle(ChogumiColors.inkSecondary).layoutPriority(1)
                    }
                }
                .lineLimit(1)
                .onTapGesture(perform: showActions)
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
                // 富文本中的链接和媒体由原控件处理，不把手势挂在整层气泡上。
                if message.content.contains("[") || message.content.contains("://") {
                    text
                } else {
                    text.onTapGesture(perform: showActions)
                }
            }
            extras()
            HStack(spacing: ChogumiSpacing.xxs) {
                if saved { Image(systemName: "bookmark.fill").accessibilityLabel("已收藏") }
                if addressed { Image(systemName: "at").accessibilityLabel("提及或回复了我") }
                if message.edited { Text("已编辑") }
                Text(Date(timeIntervalSince1970: TimeInterval(message.timestamp)), format: .dateTime.hour().minute(.twoDigits))
            }
            .environment(\.timeZone, BangumiSite.displayTimeZone)
            .font(.caption2.monospacedDigit())
            .onTapGesture(perform: showActions)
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


/// 待发消息沿用自己的气泡。引用可定位，正文只显示不会加载外部资源或透露剧透的摘要。
struct RoomPostBubble: View {
    let post: DollarsPost
    let width: CGFloat
    let model: DollarsViewModel
    let navigation: MessagesNavigationActions
    let jump: (DollarsMessage) -> Void
    @Environment(\.chogumiLoginGate) private var loginGate

    var body: some View {
        let active = model.activePosts.contains(post.id)
        VStack(alignment: .trailing, spacing: ChogumiSpacing.xxs) {
            ChatBubble(source: "", contentKey: nil, mine: true, startsRun: true, endsRun: true,
                       maxBubbleWidth: PmBubbleMaxWidthLayout.resolvedMaxBubbleWidth(containerWidth: width, mine: true),
                       readingTextSize: .standard, navigation: navigation, grouped: true) { _ in
                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    if let id = post.replyTo {
                        RoomReplyTile(parent: model.parent(id), mine: true, follow: jump)
                    }
                    Text(verbatim: post.preview).font(ChogumiTypography.bodyReading)
                }
                .foregroundStyle(ChogumiColors.onAccent)
            }
            if active {
                HStack(spacing: ChogumiSpacing.xxs) {
                    ProgressView().controlSize(.mini)
                    Text(model.activePosts.first == post.id ? "发送中" : "等待发送")
                }
                .foregroundStyle(.secondary)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: ChogumiSpacing.md) { status }
                    VStack(alignment: .trailing, spacing: ChogumiSpacing.xs) { status }
                }
            }
        }
        .font(ChogumiTypography.meta)
        .padding(.horizontal, ChogumiSpacing.sm)
        .padding(.top, ChogumiSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    @ViewBuilder private var status: some View {
        Text(post.canRetry ? "未发出" : "尚未确认").foregroundStyle(.secondary)
        if post.canRetry {
            Button("重新发送") { loginGate.run { model.deliver(post.id) } }
        } else {
            Button("核对结果") { model.refreshNow() }.disabled(model.busy)
        }
        Button("结束跟踪") { model.dismissPost(post.id) }
    }
}

/// 加载时用真实气泡、字阶和组尾头像预留版面，读屏只报告一次加载状态。
struct RoomSkeleton: View {
    let navigation: MessagesNavigationActions
    let readingTextSize: ReadingTextSize

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: ChogumiSpacing.sm) {
                    ForEach(0..<12) { index in
                        let mine = index.isMultiple(of: 3)
                        let starts = index % 3 != 2
                        let ends = index % 3 != 1
                        HStack(alignment: .bottom, spacing: ChogumiSpacing.xs) {
                            if !mine {
                                Circle().fill(ChogumiColors.skeletonFill)
                                    .frame(width: InboxLayoutMetrics.pmBubbleAvatarSize, height: InboxLayoutMetrics.pmBubbleAvatarSize)
                                    .opacity(ends ? 1 : 0)
                            }
                            ChatBubble(
                                source: "", contentKey: nil, mine: mine, startsRun: starts, endsRun: ends,
                                maxBubbleWidth: PmBubbleMaxWidthLayout.resolvedMaxBubbleWidth(containerWidth: geometry.size.width, mine: mine),
                                readingTextSize: readingTextSize, navigation: navigation, grouped: true
                            ) { _ in
                                RoomMessageStack {
                                    if !mine && starts { Text("发言人").font(ChogumiTypography.meta) }
                                    Text(index.isMultiple(of: 2) ? "正在加载公共聊天室的消息" : "正在加载消息")
                                        .font(ChogumiTypography.bodyReading)
                                    Text("00:00").font(.caption2)
                                }
                                .redacted(reason: .placeholder)
                            }
                            .opacity(mine ? 0.25 : 1)
                        }
                        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
                    }
                }
                .padding(ChogumiSpacing.sm)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDisabled(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("正在加载聊天室消息")
    }
}
