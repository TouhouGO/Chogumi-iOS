import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization
import XCTest

private final class Batch3BNetworkStubTransport: HTTPTransport {
    private let handler: @Sendable (URLRequest, Bool) async throws -> (Data, HTTPURLResponse)

    init(_ handler: @escaping @Sendable (URLRequest, Bool) async throws -> (Data, HTTPURLResponse)) {
        self.handler = handler
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        try await handler(request, followRedirects)
    }

    static func response(
        _ request: URLRequest,
        status: Int = 200,
        headers: [String: String] = [:]
    ) -> HTTPURLResponse {
        HTTPURLResponse(
            url: request.url ?? URL(string: "https://bgm.tv")!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!
    }
}

final class CommunityMonoIndexPmAndNoticeNetworkTests: XCTestCase {
    func testPmHtmlToBBCodeConversionAndLiteralEscaping() {
        let html = """
        <span style="font-weight:bold">粗体</span><span style="font-style:italic">斜体</span>\
        <span style="text-decoration:underline">下划线</span><span style="text-decoration:line-through">删除</span>\
        <span class="text_mask"><span class="inner">黑幕</span></span><span style="color:#ff00aa">彩字</span>\
        <span style="font-size:18px; line-height:18px;">大字</span>\
        <a href="/subject/1">作品</a>\
        <a href="https://example.com">https://example.com</a>\
        <img class="smile" alt="(bgm38)" src="/img/smiles/tv/15.gif">\
        <p style="text-align:center">居中</p>\
        <div class="codeHighlight"><pre>let&nbsp;x = 1</pre></div>\
        <div class="quote"><q>引用内容</q></div>\
        第一行<br>\n第二行
        """
        let bbcode = PmPageParsers.bbcodeOfHtml(html)
        XCTAssertTrue(bbcode.contains("[b]粗体[/b]"))
        XCTAssertTrue(bbcode.contains("[i]斜体[/i]"))
        XCTAssertTrue(bbcode.contains("[u]下划线[/u]"))
        XCTAssertTrue(bbcode.contains("[s]删除[/s]"))
        XCTAssertTrue(bbcode.contains("[mask]黑幕[/mask]"))
        XCTAssertTrue(bbcode.contains("[color=#ff00aa]彩字[/color]"))
        XCTAssertTrue(bbcode.contains("[size=18]大字[/size]"))
        XCTAssertTrue(bbcode.contains("[url=https://bgm.tv/subject/1]作品[/url]"))
        XCTAssertTrue(bbcode.contains("[url]https://example.com[/url]"))
        XCTAssertTrue(bbcode.contains("(bgm38)"))
        XCTAssertTrue(bbcode.contains("[center]居中[/center]"))
        XCTAssertTrue(bbcode.contains("[code]let x = 1[/code]"))
        XCTAssertTrue(bbcode.contains("[quote]引用内容[/quote]"))
        XCTAssertTrue(bbcode.contains("第一行\n第二行"))
        XCTAssertFalse(bbcode.contains("第一行\n\n第二行"), "<br> 紧跟源码换行不应变成双换行")

        // 纯文本中的字面 BBCode / 表情代号使用 U+2060 保护且可逆还原
        let literalHTML = "字面 [b]加粗[/b] 与 (bgm38) &amp; 符号"
        let escaped = PmPageParsers.bbcodeOfHtml(literalHTML)
        XCTAssertNotEqual(escaped, "字面 [b]加粗[/b] 与 (bgm38) & 符号")
        XCTAssertEqual(PmPageParsers.unescapeBBCodeLiteral(escaped), "字面 [b]加粗[/b] 与 (bgm38) & 符号")
    }

    func testPmInboxConversationRejectionAndUnreadParsers() throws {
        let inboxHTML = """
        <div id="contentPM">
            <div class="pm-conversation-list">
                <a class="pm-conversation-item" href="/pm/conversation/88.chii">
                    <span class="avatarNeue" style="background-image:url('//lain.bgm.tv/pic/user/m/000/12/34/123456.jpg')"></span>
                    <span class="pm-conversation-name">Alice</span>
                    <span class="pm-conversation-date">2026-10-26</span>
                    <span class="pm-conversation-desc">你好世界</span>
                    <span class="pm-conversation-unread">3</span>
                </a>
                <a class="pm-conversation-item" href="/pm/conversation/89.chii">
                    <span class="avatarNeue" style="background-image:url('//lain.bgm.tv/pic/user/m/icon.jpg')"></span>
                    <span class="pm-conversation-name">DefaultUser</span>
                    <span class="pm-conversation-date">2026-10-25</span>
                    <span class="pm-conversation-desc">默认头像无数字 UID</span>
                </a>
            </div>
        </div>
        """
        let rows = try PmPageParsers.conversationRows(in: inboxHTML)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].id, 88)
        XCTAssertEqual(rows[0].peerId, 123456)
        XCTAssertEqual(rows[0].peerAvatar, "https://lain.bgm.tv/pic/user/m/000/12/34/123456.jpg")
        XCTAssertEqual(rows[0].unread, 3)
        XCTAssertNil(rows[1].peerId)

        // 会话页解析（匹配旧站真实 #contentPM / .pm-chat-panel / .pm-message-list / #pmReplyForm 结构）
        let convHTML = """
        <div id="contentPM">
            <div class="pm-chat-panel">
                <div class="pm-chat-header">
                    <span class="avatarNeue" style="background-image:url('//lain.bgm.tv/pic/user/m/000/12/34/123456.jpg')"></span>
                    <div class="pm-chat-title"><strong><a href="/user/alice_key">Alice</a></strong></div>
                </div>
                <div class="pm-thread-filter">
                    <a href="/pm/conversation/88.chii?thread=500">旧主题</a>
                </div>
                <div class="pm-message-list">
                    <div class="pm-thread-label">旧主题</div>
                    <div class="pm-message" id="msg_501">
                        <div class="pm-message-body"><span style="font-weight:bold">Hi</span></div>
                        <div class="pm-message-info">2026-10-26 12:09</div>
                    </div>
                    <div class="pm-message pm-message-self" id="msg_502">
                        <div class="pm-message-body">收到</div>
                        <div class="pm-message-info">2026-10-26 12:15</div>
                    </div>
                </div>
                <form id="pmReplyForm" action="/pm/create.chii">
                    <input type="hidden" name="msg_receivers" value="123456">
                    <input type="hidden" name="related" value="500">
                </form>
            </div>
        </div>
        """
        let page = try XCTUnwrap(try PmPageParsers.conversation(in: convHTML))
        XCTAssertEqual(page.peerId, 123456)
        XCTAssertEqual(page.peerKey, "alice_key")
        XCTAssertEqual(page.peerName, "Alice")
        XCTAssertEqual(page.replyReceiver, "123456")
        XCTAssertEqual(page.threads, [PmThreadRef(id: 500, title: "旧主题")])
        XCTAssertEqual(page.messages.count, 2)
        XCTAssertEqual(page.messages[0].mine, false)
        XCTAssertEqual(page.messages[0].threadId, 500)
        XCTAssertEqual(page.messages[1].mine, true)
        XCTAssertEqual(page.replyThreadId, 500)

        XCTAssertEqual(PmPageParsers.pmRejection(in: #"<span class="alarm">收件人不存在，请检查用户名</span>"#), .pmReceiverNotFound)
        XCTAssertEqual(PmPageParsers.pmRejection(in: #"<span class="alarm">发送频率过快</span>"#), .pmNotSent)
        XCTAssertEqual(PmPageParsers.conversationId(fromLocation: "https://bgm.tv/pm/conversation/999.chii#bottom"), 999)

        let unread = try PmPageParsers.unreadMessages(
            fromJSON: Data(#"{"pm_count":4,"pm_ignore_url":"/pm/ignore.chii?gh=xyz"}"#.utf8)
        )
        XCTAssertEqual(unread, WebUnreadMessages(count: 4, markAllReadLink: "/pm/ignore.chii?gh=xyz"))
        XCTAssertEqual(
            try PmPageParsers.unreadMessages(fromJSON: Data(#"{"pm_count":0,"pm_ignore_url":"/pm/ignore.chii?gh=0"}"#.utf8)),
            WebUnreadMessages(count: 0, markAllReadLink: "/pm/ignore.chii?gh=0")
        )
        XCTAssertEqual(
            try PmPageParsers.unreadMessages(fromJSON: Data(#"{"pm_count":1,"pm_ignore_url":"/pm/ignore.chii?gh=1"}"#.utf8)),
            WebUnreadMessages(count: 1, markAllReadLink: "/pm/ignore.chii?gh=1")
        )
        XCTAssertEqual(
            try PmPageParsers.unreadMessages(fromJSON: Data(#"{"pm_count":"7","pm_ignore_url":"/pm/ignore.chii?gh=7"}"#.utf8)),
            WebUnreadMessages(count: 7, markAllReadLink: "/pm/ignore.chii?gh=7")
        )
        XCTAssertThrowsError(
            try PmPageParsers.unreadMessages(fromJSON: Data(#"{"pm_count":true,"pm_ignore_url":"/pm/ignore.chii?gh=b"}"#.utf8))
        )
        XCTAssertThrowsError(
            try PmPageParsers.unreadMessages(fromJSON: Data(#"{"pm_count":1.5,"pm_ignore_url":"/pm/ignore.chii?gh=f"}"#.utf8))
        )
    }

    func testPmConversationParserSupportsCustomUsernamesDefaultAvatarsAndReadOnlySystemConversations() throws {
        // 1. 真实网页结构：自定义非纯数字用户名 + 自定义头像（msg_receivers 为用户名字符串，头像带数字 UID）
        let customAvatarHTML = Self.realTwoThreadsHTML
            .replacing("/user/400100", with: "/user/alice-dev")
            .replacing(#"name="msg_receivers" type="hidden" value="400100""#, with: #"name="msg_receivers" type="hidden" value="alice-dev""#)
        let customAvatarPage = try XCTUnwrap(try PmPageParsers.conversation(in: customAvatarHTML))
        XCTAssertEqual(customAvatarPage.peerId, 400100)
        XCTAssertEqual(customAvatarPage.peerKey, "alice-dev")
        XCTAssertEqual(customAvatarPage.peerName, "anonymous")
        XCTAssertEqual(customAvatarPage.replyReceiver, "alice-dev")
        XCTAssertEqual(customAvatarPage.replyThreadId, 500003)
        XCTAssertEqual(customAvatarPage.messages.map(\.id), [500001, 500002, 500003])

        // 2. 真实网页结构：自定义非纯数字用户名 + 默认头像（整页无对方数字 UID，不得抛 badResponse）
        let defaultAvatarHTML = customAvatarHTML
            .replacing("/pic/user/l/000/40/01/400100_a1B2c.jpg?r=1700000000&amp;hd=1", with: "/pic/user/l/icon.jpg")
            .replacing(#"href="/user/alice-dev""#, with: #"href="/user/alice%2Ddev""#)
        let defaultAvatarPage = try XCTUnwrap(try PmPageParsers.conversation(in: defaultAvatarHTML))
        XCTAssertNil(defaultAvatarPage.peerId)
        XCTAssertEqual(defaultAvatarPage.peerKey, "alice-dev")
        XCTAssertEqual(defaultAvatarPage.peerName, "anonymous")
        XCTAssertEqual(defaultAvatarPage.replyReceiver, "alice-dev")
        XCTAssertEqual(defaultAvatarPage.replyThreadId, 500003)
        XCTAssertEqual(defaultAvatarPage.messages.map(\.id), [500001, 500002, 500003])

        // 3. 只读系统会话（无回复 <form id="pmReplyForm"> 且标题 <strong> 无用户主页 <a> 链接，不得抛 badResponse 且保留标题）
        let systemReadOnlyHTML = """
        <div id="contentPM"><div class="pm-chat-panel">
        <div class="pm-chat-header">
          <span class="avatarNeue avatarSize32" style="background-image:url('//lain.bgm.tv/pic/user/l/icon.jpg')"></span>
          <div class="pm-chat-title">
            <strong>系统通知</strong>
            <div class="pm-thread-filter"><a href="/pm/conversation/900.chii?thread=9001">条目收录提醒</a></div>
          </div>
        </div>
        <div class="pm-message-list">
          <div class="pm-thread-label">条目收录提醒</div>
          <div id="msg_9001" class="pm-message pm-message-peer">
            <div class="pm-message-body">条目已通过审核</div>
            <div class="pm-message-info"><small>2026-10-26 12:09</small></div>
          </div>
        </div>
        </div></div>
        """
        let systemPage = try XCTUnwrap(try PmPageParsers.conversation(in: systemReadOnlyHTML))
        XCTAssertNil(systemPage.peerId)
        XCTAssertEqual(systemPage.peerKey, "")
        XCTAssertEqual(systemPage.peerName, "系统通知")
        XCTAssertNil(systemPage.replyReceiver)
        XCTAssertNil(systemPage.replyThreadId)
        XCTAssertEqual(systemPage.messages.map(\.id), [9001])

        // 4. 对端有用户链接但网页未渲染回复表单（受限/只读对端）：保留对端身份且 replyReceiver/replyThreadId 为 nil
        let restrictedPeerReadOnlyHTML = """
        <div id="contentPM"><div class="pm-chat-panel">
        <div class="pm-chat-header">
          <a href="/user/restricted_peer" class="avatar"><span class="avatarNeue avatarSize32" style="background-image:url('//lain.bgm.tv/pic/user/l/icon.jpg')"></span></a>
          <div class="pm-chat-title">
            <strong><a href="/user/restricted_peer" class="l">受限用户</a></strong>
            <div class="pm-thread-filter"><a href="/pm/conversation/901.chii?thread=9010">历史来信</a></div>
          </div>
        </div>
        <div class="pm-message-list">
          <div class="pm-thread-label">历史来信</div>
          <div id="msg_9010" class="pm-message pm-message-peer">
            <div class="pm-message-body">旧私信记录</div>
            <div class="pm-message-info"><small>2026-10-26 12:09</small></div>
          </div>
        </div>
        </div></div>
        """
        let restrictedPage = try XCTUnwrap(try PmPageParsers.conversation(in: restrictedPeerReadOnlyHTML))
        XCTAssertNil(restrictedPage.peerId)
        XCTAssertEqual(restrictedPage.peerKey, "restricted_peer")
        XCTAssertEqual(restrictedPage.peerName, "受限用户")
        XCTAssertNil(restrictedPage.replyReceiver)
        XCTAssertNil(restrictedPage.replyThreadId)
    }

    private static let realTwoThreadsHTML = """
    <div id="headerSubject" class="clearit"><div class="subjectNav"><ul class="navTabs">
    <li><a href="/pm/inbox.chii" class="focus">短信</a></li>
    <li><a href="/pm/compose.chii">撰写</a></li>
    </ul></div></div>
    <div class="mainWrapper">
    <div id="contentPM" class="clearit pm-conversation-page">
    <div class="pm-layout clearit pm-layout-chat">
    <div class="pm-chat-panel">
    <div class="pm-chat-header">
    <a href="/user/400100" class="avatar"><span class="avatarNeue avatarSize32" style="background-image:url('//lain.bgm.tv/pic/user/l/000/40/01/400100_a1B2c.jpg?r=1700000000&amp;hd=1')"></span></a>
    <div class="pm-chat-title">
    <strong><a href="/user/400100" class="l">anonymous</a><span>
                </span></strong>
    <div class="pm-thread-filter">
    <a href="/pm/conversation/300003.chii" class="focus">全部</a><a href="/pm/conversation/300003.chii?thread=500003" class="">Chogumi 测试新主题</a><a href="/pm/conversation/300003.chii?thread=500001" class="">Chogumi 测试</a></div>
    </div>
    </div>
    <div class="pm-message-list" data-before="0">
    <div class="pm-thread-label">Chogumi 测试</div><div id="msg_500001" class="pm-message pm-message-self clearit">
    <a href="/user/400200" class="avatar"><span class="avatarNeue avatarSize32" style="background-image:url('//lain.bgm.tv/pic/user/l/000/40/02/400200.jpg?r=1700000000&amp;hd=1')"></span></a>
    <div class="pm-message-bubble">
    <div class="pm-message-body"><span style="font-weight:bold;">粗体</span></div>
    <div class="pm-message-info"><small>2026-10-26 12:09 / <a href="#;" onclick="erasePM('500001', 'FORMHASH')">del</a></small></div>
    </div>
    </div><div id="msg_500002" class="pm-message pm-message-self clearit">
    <a href="/user/400200" class="avatar"><span class="avatarNeue avatarSize32" style="background-image:url('//lain.bgm.tv/pic/user/l/000/40/02/400200.jpg?r=1700000000&amp;hd=1')"></span></a>
    <div class="pm-message-bubble">
    <div class="pm-message-body">Chogumi 测试回复：普通回复一次。</div>
    <div class="pm-message-info"><small>2026-10-26 12:10 / <a href="#;" onclick="erasePM('500002', 'FORMHASH')">del</a></small></div>
    </div>
    </div><div class="pm-thread-label">Chogumi 测试新主题</div><div id="msg_500003" class="pm-message pm-message-self clearit">
    <a href="/user/400200" class="avatar"><span class="avatarNeue avatarSize32" style="background-image:url('//lain.bgm.tv/pic/user/l/000/40/02/400200.jpg?r=1700000000&amp;hd=1')"></span></a>
    <div class="pm-message-bubble">
    <div class="pm-message-body">Chogumi 新主题选项测试。</div>
    <div class="pm-message-info"><small>2026-10-26 12:10 / <a href="#;" onclick="erasePM('500003', 'FORMHASH')">del</a></small></div>
    </div>
    </div></div>
    <div class="pm-composer">
    <form id="pmReplyForm" name="reply_pm" method="post" action="/pm/create.chii">
    <input type="hidden" name="formhash" value="FORMHASH">
    <input name="msg_receivers" type="hidden" value="400100">
    <input name="related" type="hidden" value="500003">
    <input class="inputBtn pm-send-button" value="发送" name="submit" type="submit">
    </form>
    </div>
    </div>
    </div>
    </div>
    """

    func testWebHTMLParserReplyFormTurnstileGuardAndGroupMembershipLink() {
        let validFormHTML = """
        <form id="ReplyForm" method="post" action="/group/topic/100/new_reply">
            <input type="hidden" name="formhash" value="fh1">
            <input type="hidden" name="lastview" value="1700000000">
            <textarea name="content"></textarea>
            <input type="submit" name="submit" value="加上去">
        </form>
        """
        let mainForm = WebHTMLParser.replyForm(html: validFormHTML, content: "回复正文", parent: nil)
        XCTAssertEqual(mainForm?.action, "/group/topic/100/new_reply")
        XCTAssertEqual(mainForm?.fields.first(where: { $0.name == "content" })?.value, "回复正文")
        XCTAssertNil(mainForm?.fields.first(where: { $0.name == "related" }))

        let subForm = WebHTMLParser.replyForm(
            html: validFormHTML,
            content: "楼中楼",
            parent: WebReplyParent(postId: 200, userId: 77)
        )
        XCTAssertEqual(subForm?.fields.first(where: { $0.name == "related" })?.value, "200")
        XCTAssertEqual(subForm?.fields.first(where: { $0.name == "sub_reply_uid" })?.value, "77")
        XCTAssertEqual(subForm?.fields.first(where: { $0.name == "post_uid" })?.value, "77")

        let turnstileHTML = """
        <form id="ReplyForm" method="post" action="/group/topic/100/new_reply">
            <div class="cf-turnstile"></div>
            <input type="hidden" name="formhash" value="fh1">
            <textarea name="content"></textarea>
        </form>
        """
        XCTAssertNil(WebHTMLParser.replyForm(html: turnstileHTML, content: "不应提交", parent: nil))

        let groupHTML = """
        <a href="/group/dev_test/join?gh=abc">加入这个小组</a>
        <a href="/group/dev_test/bye?gh=abc">退出这个小组</a>
        """
        XCTAssertEqual(WebHTMLParser.groupMembershipLink(in: groupHTML, name: "dev_test", joined: true), "/group/dev_test/join?gh=abc")
        XCTAssertEqual(WebHTMLParser.groupMembershipLink(in: groupHTML, name: "dev_test", joined: false), "/group/dev_test/bye?gh=abc")
        XCTAssertNil(WebHTMLParser.groupMembershipLink(in: groupHTML, name: "other", joined: true))
    }

    func testBgmWebNoticeURLsAndRakuenUnknownFallback() async throws {
        let sender = NoticeSenderBo(id: 42, username: "alice", nickname: "Alice")
        let groupNotice = NoticeBo(id: 1, type: 1, sender: sender, title: "T", mainId: 500, relatedId: 600, createdAtMillis: 0, unread: true)
        let friendNotice = NoticeBo(id: 2, type: 14, sender: sender, title: "", mainId: 0, relatedId: 0, createdAtMillis: 0, unread: true)
        let timelineNotice = NoticeBo(id: 3, type: 22, sender: sender, title: "", mainId: 99, relatedId: 100, createdAtMillis: 0, unread: true)
        XCTAssertEqual(BgmWeb.noticeURL(for: groupNotice), "https://bgm.tv/group/topic/500#post_600")
        XCTAssertEqual(BgmWeb.noticeURL(for: friendNotice), "https://bgm.tv/user/alice")
        XCTAssertNil(BgmWeb.noticeURL(for: timelineNotice))

        let transport = Batch3BNetworkStubTransport { request, _ in
            if request.url?.path == "/p1/rakuen/topics" {
                let json = """
                {
                    "data": [
                        {"type": "character", "id": 10, "name": "Rei", "nameCN": "丽", "comment": 5, "updatedAt": 1700000000},
                        {"type": "future_type_v2", "id": 99}
                    ],
                    "total": 2
                }
                """
                return (Data(json.utf8), Batch3BNetworkStubTransport.response(request, status: 200))
            }
            return (Data(), Batch3BNetworkStubTransport.response(request, status: 404))
        }
        let api = CommunityAPI(client: APIClient(transport: transport, userAgent: "Chogumi/test"))
        let page = try await api.getRakuenTopics(type: "all", limit: 50)
        XCTAssertEqual(page.data.count, 2)
        if case .character(let ch) = page.data[0] {
            XCTAssertEqual(ch.id, 10)
        } else {
            XCTFail("Expected .character")
        }
        XCTAssertEqual(page.data[1], .unknown)
    }

    func testWebHTMLParserAndPmPageParsersPreserveFirstCharacterAfterLeadingCRLF() {
        // Swift 中 "\r\n" 为单 Character；dropFirst(2) 会误删换行后的首字符。
        let formHTML = """
        <form action="/settings" method="post">
            <input type="hidden" name="formhash" value="fh1">
            <input type="text" name="nickname" value="Old">
            <textarea name="bio">\r\nHello Bangumi</textarea>
            <input type="submit" name="submit" value="保存">
        </form>
        """
        let edited = WebHTMLParser.editedPostForm(
            html: formHTML,
            edit: WebFormEdit(values: ["nickname": "New"])
        )
        XCTAssertEqual(
            edited?.fields.first(where: { $0.name == "bio" })?.value,
            "Hello Bangumi",
            "<textarea> 首行 CRLF 剥离后不得吞掉首字母 'H'"
        )

        let pmHTML = "第一行<br>\r\n第二行<div class=\"codeHighlight\"><pre>a<br>\r\nb</pre></div>"
        let bbcode = PmPageParsers.bbcodeOfHtml(pmHTML)
        XCTAssertEqual(
            bbcode,
            "第一行\n第二行[code]a\nb[/code]",
            "<br> 后的 CRLF 剥离后不得吞掉 '第' 或 'b'"
        )
    }
}
