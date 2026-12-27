import ChogumiModel
import Foundation

/// 站内短信网页解析器（会话列表、会话页、发信拒绝页、未读数 JSON）与旧站渲染 HTML → BBCode 还原器。
public enum PmPageParsers {
    // MARK: - 公开解析接口

    /// 解析 `/pm/inbox.chii` 会话列表页（最近在前；无 `#contentPM` 或 `.pm-conversation-list` 抛出 `.badResponse`）。
    public static func conversationRows(in html: String) throws -> [PmConversationRow] {
        let root = WebHTMLParser.parseHTMLFragment(html)
        guard let contentPM = root.firstElement(where: { $0.id == "contentPM" }),
              let list = contentPM.firstElement(where: { $0.hasClass("pm-conversation-list") }) else {
            throw Failure.badResponse
        }
        let conversationHrefRegex = #//pm/conversation/(\d+)\.chii/#
        var rows: [PmConversationRow] = []
        for item in list.allElements(where: { $0.tagName == "a" && $0.hasClass("pm-conversation-item") && $0.attribute("href") != nil }) {
            guard let href = item.attribute("href"),
                  let match = href.firstMatch(of: conversationHrefRegex),
                  let id = Int(match.output.1) else {
                continue
            }
            let avatar = extractAvatarURL(from: item.firstElement(where: { $0.hasClass("avatarNeue") }))
            let peerName = item.firstElement(where: { $0.hasClass("pm-conversation-name") })?.normalizedText() ?? ""
            let date = item.firstElement(where: { $0.hasClass("pm-conversation-date") })?.normalizedText() ?? ""
            let preview = item.firstElement(where: { $0.hasClass("pm-conversation-desc") })?.wholeText()
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let unreadText = item.firstElement(where: { $0.hasClass("pm-conversation-unread") })?
                .normalizedText()
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let unread = Int(unreadText) ?? 0
            rows.append(
                PmConversationRow(
                    id: id,
                    peerName: peerName,
                    peerAvatar: avatar,
                    peerId: avatarUserId(from: avatar),
                    date: date,
                    preview: preview,
                    unread: unread
                )
            )
        }
        return rows
    }

    /// 解析 `/pm/conversation/{id}.chii` 会话页；无打开的会话（信已删光）返回 `nil`；非短信页抛出 `.badResponse`。
    public static func conversation(in html: String) throws -> PmConversationPage? {
        let root = WebHTMLParser.parseHTMLFragment(html)
        guard let contentPM = root.firstElement(where: { $0.id == "contentPM" }) else {
            throw Failure.badResponse
        }
        guard let panel = contentPM.firstElement(where: { $0.hasClass("pm-chat-panel") }),
              let list = panel.firstElement(where: { $0.hasClass("pm-message-list") }) else {
            return nil
        }

        let titleStrong = panel.firstElement(where: { $0.hasClass("pm-chat-title") })?
            .firstElement(where: { $0.tagName == "strong" })
        let peerLink = titleStrong?
            .firstElement(where: { $0.tagName == "a" && $0.attribute("href") != nil })
        let userPathRegex = #/^(?:https?://[^/]+)?/user/([^/?#]+)/?$/#
        let peerKey: String = peerLink?.attribute("href").flatMap { href in
            href.wholeMatch(of: userPathRegex).map { match in
                let raw = String(match.output.1)
                return raw.removingPercentEncoding ?? raw
            }
        } ?? ""

        let headerAvatar = panel.firstElement(where: { $0.hasClass("pm-chat-header") })?
            .firstElement(where: { $0.hasClass("avatarNeue") })
        let peerAvatar = extractAvatarURL(from: headerAvatar)

        let form = panel.firstElement(where: { $0.tagName == "form" && $0.id == "pmReplyForm" })
        let rawReceiver = form?
            .firstElement(where: { $0.tagName == "input" && $0.attribute("name") == "msg_receivers" })?
            .attribute("value")?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let replyReceiver: String? = rawReceiver.isEmpty ? nil : rawReceiver

        let peerId: Int? = positiveInt(replyReceiver)
            ?? positiveInt(peerKey)
            ?? avatarUserId(from: peerAvatar)

        let linkedName = peerLink?.normalizedText() ?? ""
        let peerName = !linkedName.isEmpty ? linkedName : (titleStrong?.normalizedText() ?? "")

        let threadParamRegex = #/[?&]thread=(\d+)/#
        var threads: [PmThreadRef] = []
        if let filterBar = panel.firstElement(where: { $0.hasClass("pm-thread-filter") }) {
            for link in filterBar.allElements(where: { $0.tagName == "a" && $0.attribute("href") != nil }) {
                if let href = link.attribute("href"),
                   let match = href.firstMatch(of: threadParamRegex),
                   let tid = Int(match.output.1) {
                    threads.append(PmThreadRef(id: tid, title: link.normalizedText()))
                }
            }
        }

        let messageIdRegex = #/^msg_(\d+)$/#
        let sentAtRegex = #/\d{4}-\d{1,2}-\d{1,2} \d{1,2}:\d{2}/#
        var messages: [PmMessageItem] = []
        var claimed = Set<Int>()
        var currentTitle: String?
        var currentThreadId: Int?

        for child in list.elementChildren {
            if child.hasClass("pm-thread-label") {
                currentTitle = child.normalizedText()
                currentThreadId = nil
            } else if child.hasClass("pm-message") {
                guard let idMatch = child.id?.wholeMatch(of: messageIdRegex),
                      let msgId = Int(idMatch.output.1) else {
                    continue
                }
                let threadId: Int
                if let active = currentThreadId {
                    threadId = active
                } else {
                    let resolved = resolveThreadId(
                        firstMessageId: msgId,
                        title: currentTitle,
                        threads: threads,
                        claimed: claimed
                    )
                    currentThreadId = resolved
                    claimed.insert(resolved)
                    threadId = resolved
                }
                let bodyHTML = child.firstElement(where: { $0.hasClass("pm-message-body") })?.innerRawHTML ?? ""
                let infoText = child.firstElement(where: { $0.hasClass("pm-message-info") })?.normalizedText() ?? ""
                let sentAt = infoText.firstMatch(of: sentAtRegex).map { String($0.output) } ?? ""
                messages.append(
                    PmMessageItem(
                        id: msgId,
                        threadId: threadId,
                        mine: child.hasClass("pm-message-self"),
                        bodyHTML: bodyHTML,
                        sentAt: sentAt
                    )
                )
            }
        }

        let replyThreadId: Int? = if replyReceiver != nil {
            form?
                .firstElement(where: { $0.tagName == "input" && $0.attribute("name") == "related" })?
                .attribute("value")
                .flatMap(Int.init)
        } else {
            nil
        }

        return PmConversationPage(
            peerId: peerId,
            peerKey: peerKey,
            peerName: peerName,
            peerAvatar: peerAvatar,
            threads: threads,
            messages: messages,
            replyReceiver: replyReceiver,
            replyThreadId: replyThreadId
        )
    }

    /// 发信未跳转时，从页面 `span.alarm` 中识别拒绝原因。
    public static func pmRejection(in html: String) -> RejectReason {
        let root = WebHTMLParser.parseHTMLFragment(html)
        let alarms = root
            .allElements(where: { $0.tagName == "span" && $0.hasClass("alarm") })
            .map { $0.normalizedText() }
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return alarms.contains(where: { $0.contains("收件人不存在") }) ? .pmReceiverNotFound : .pmNotSent
    }

    /// 从发信成功 3xx `Location` 头中提取会话 ID。
    public static func conversationId(fromLocation location: String) -> Int? {
        let regex = #//pm/conversation/(\d+)\.chii/#
        guard let match = location.firstMatch(of: regex) else { return nil }
        return Int(match.output.1)
    }

    /// 解析 `/json/notify` 的未读短信条数与「全部已读」链接。
    public static func unreadMessages(fromJSON data: Data) throws -> WebUnreadMessages {
        do {
            let payload = try JSONDecoder().decode(WebNotifyPayload.self, from: data)
            return WebUnreadMessages(count: payload.pmCount, markAllReadLink: payload.pmIgnoreURL)
        } catch {
            throw Failure.badResponse
        }
    }

    private struct WebNotifyPayload: Decodable {
        let pmCount: Int
        let pmIgnoreURL: String

        private enum CodingKeys: String, CodingKey {
            case pmCount = "pm_count"
            case pmIgnoreURL = "pm_ignore_url"
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if let integer = try? container.decode(Int.self, forKey: .pmCount) {
                pmCount = integer
            } else if let text = try? container.decode(String.self, forKey: .pmCount),
                      let parsed = Int(text) {
                pmCount = parsed
            } else {
                throw Failure.badResponse
            }
            pmIgnoreURL = try container.decode(String.self, forKey: .pmIgnoreURL)
        }
    }

    // MARK: - 旧站渲染 HTML → BBCode

    public static func bbcodeOfHtml(_ html: String) -> String {
        WebHTMLParser.bbcodeOfHtml(html)
    }

    /// 对字面文本中可能被 BBCode 渲染器误识别为标签/表情/引用的起点插入不可见 `U+2060 WORD JOINER`。
    public static func escapeBBCodeLiteral(_ text: String) -> String {
        BBCodeParser.literal(text)
    }

    /// `escapeBBCodeLiteral` 的逆操作：剥离 `[` / `(` / `&` 后紧跟的 `U+2060`。
    public static func unescapeBBCodeLiteral(_ text: String) -> String {
        BBCodeParser.literalText(text)
    }

    // MARK: - Private Helpers

    private static func resolveThreadId(
        firstMessageId: Int,
        title: String?,
        threads: [PmThreadRef],
        claimed: Set<Int>
    ) -> Int {
        if threads.contains(where: { $0.id == firstMessageId }) {
            return firstMessageId
        }
        let candidate = threads
            .filter { $0.title == title && !claimed.contains($0.id) && $0.id < firstMessageId }
            .max(by: { $0.id < $1.id })
        return candidate?.id ?? firstMessageId
    }

    private static func extractAvatarURL(from element: WebHTMLParser.DOMElement?) -> String {
        guard let style = element?.attribute("style") else { return "" }
        let regex = #/url\(\s*['"]?([^'")]+)/#
        guard let match = style.firstMatch(of: regex) else { return "" }
        let raw = String(match.output.1).trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.hasPrefix("//") ? "https:\(raw)" : raw
    }

    private static func positiveInt(_ raw: String?) -> Int? {
        guard let raw, let parsed = Int(raw), parsed > 0 else { return nil }
        return parsed
    }

    private static func avatarUserId(from avatar: String) -> Int? {
        let regex = #//pic/user/[a-z]/(?:\d+/)*(\d+)(?:_[^/.]*)?\.\w+(?:\?.*)?$/#
        guard let match = avatar.firstMatch(of: regex),
              let id = Int(match.output.1),
              id > 0 else { return nil }
        return id
    }
}
