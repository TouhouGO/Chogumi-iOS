import ChogumiModel
import Foundation
import Testing

struct PmAndNoticeModelsTests {
    // MARK: - InboxTab 智能落地

    @Test
    func inboxInitialTabLandsOnMessagesOnlyWhenMessagesUnreadAndNoticesZero() {
        #expect(InboxTab.initialTab(unreadNotices: 0, unreadMessages: 0) == .notices)
        #expect(InboxTab.initialTab(unreadNotices: 3, unreadMessages: 0) == .notices)
        #expect(InboxTab.initialTab(unreadNotices: 3, unreadMessages: 2) == .notices)
        #expect(InboxTab.initialTab(unreadNotices: 0, unreadMessages: 2) == .messages)
        #expect(InboxTab.initialTab(unreadNotices: -1, unreadMessages: 1) == .messages)
    }

    // MARK: - NoticeBo 路由解析

    @Test
    func noticeDestinationRouteCoversAllPlacesAndRejectsInvalidIds() {
        let sender = NoticeSenderBo(id: 99, username: "alice", nickname: "爱丽丝")
        let numericSender = NoticeSenderBo(id: 77, username: "", nickname: "路人")
        let emptySender = NoticeSenderBo(id: 0, username: "", nickname: "")

        func makeNotice(type: Int, mainId: Int = 100, relatedId: Int = 555, sender: NoticeSenderBo = sender) -> NoticeBo {
            NoticeBo(
                id: 1,
                type: type,
                sender: sender,
                title: "测试标题",
                mainId: mainId,
                relatedId: relatedId,
                createdAtMillis: 1_700_000_000_000,
                unread: true
            )
        }

        // 小组话题 (1, 2, 23)
        #expect(makeNotice(type: 1).destinationRoute == .topic(type: .group, id: 100, focusPostId: 555))
        #expect(makeNotice(type: 2, relatedId: 0).destinationRoute == .topic(type: .group, id: 100, focusPostId: nil))
        #expect(makeNotice(type: 23, mainId: 0).destinationRoute == nil)

        // 条目讨论 (3, 4, 24)
        #expect(makeNotice(type: 3).destinationRoute == .topic(type: .subject, id: 100, focusPostId: 555))
        #expect(makeNotice(type: 24).destinationRoute == .topic(type: .subject, id: 100, focusPostId: 555))

        // 日志 (7, 8, 29)
        #expect(makeNotice(type: 7).destinationRoute == .blog(id: 100, focusPostId: 555))
        #expect(makeNotice(type: 29, relatedId: 0).destinationRoute == .blog(id: 100, focusPostId: nil))

        // 角色与人物 (5, 6, 25 -> character; 13, 26 -> person)
        #expect(makeNotice(type: 5).destinationRoute == .mono(type: .character, id: 100))
        #expect(makeNotice(type: 13).destinationRoute == .mono(type: .person, id: 100))

        // 单集章节 (9, 10, 30)
        #expect(makeNotice(type: 9).destinationRoute == .episode(id: 100, focusPostId: 555))

        // 目录 (11, 12, 27)
        #expect(makeNotice(type: 11).destinationRoute == .index(id: 100))

        // 好友请求与通过 (14, 15) -> sender
        #expect(makeNotice(type: 14, mainId: 0).destinationRoute == .user(userKey: "alice"))
        #expect(makeNotice(type: 15, mainId: 0, sender: numericSender).destinationRoute == .user(userKey: "77"))
        #expect(makeNotice(type: 15, mainId: 0, sender: emptySender).destinationRoute == nil)

        // 无站内目标类型（时间线/同人/维基补丁/未知）
        #expect(makeNotice(type: 22).destinationRoute == nil)
        #expect(makeNotice(type: 35).destinationRoute == nil)
        #expect(makeNotice(type: 999).destinationRoute == nil)
    }

    @Test
    func noticeWithUnreadPreservesIdentityAndFields() {
        let original = NoticeBo(
            id: 42,
            type: 2,
            sender: NoticeSenderBo(id: 1, username: "u", nickname: "n", avatar: "a"),
            title: "t",
            mainId: 10,
            relatedId: 20,
            createdAtMillis: 1234,
            unread: true
        )
        let read = original.withUnread(false)
        #expect(read.id == 42)
        #expect(!read.unread)
        #expect(read.sender == original.sender)
        #expect(read.title == original.title)
        #expect(read.withUnread(true) == original)
    }

    // MARK: - PmConversationTimeline 分组与多主题切换

    @Test
    func pmConversationTimelineGroupsTenMinuteRunsAndInsertsTopicDividersOnSwitch() {
        let t1 = PmThread(id: 10, title: "关于秋季新番")
        let t2 = PmThread(id: 20, title: "线下见面时间")
        let base: Int64 = 1_700_000_000_000
        let messages = [
            // t1: 连续两条我发，相隔 3 分钟 -> 同组
            PmMessage(id: 1, threadId: 10, mine: true, body: "第一条", sentAtMillis: base),
            PmMessage(id: 2, threadId: 10, mine: true, body: "第二条", sentAtMillis: base + 3 * 60_000),
            // t1: 间隔 11 分钟 -> 断组
            PmMessage(id: 3, threadId: 10, mine: true, body: "隔了很久", sentAtMillis: base + 14 * 60_000),
            // 换线到 t2，同人但不同线 -> 插入主题行且断组
            PmMessage(id: 4, threadId: 20, mine: true, body: "换个主题", sentAtMillis: base + 15 * 60_000),
            // t2: 对方回复 -> 断组
            PmMessage(id: 5, threadId: 20, mine: false, body: "收到", sentAtMillis: base + 16 * 60_000),
            // 切回 t1 -> 再次插入 t1 主题行且 ID 唯一
            PmMessage(id: 6, threadId: 10, mine: false, body: "补一句新番", sentAtMillis: base + 17 * 60_000),
        ]
        let conversation = PmConversation(
            id: 88,
            peer: UserBo(id: 2, username: "bob", nickname: "Bob"),
            threads: [t1, t2],
            messages: messages,
            replyReceiver: "bob",
            replyThreadId: 10
        )

        let rows = PmConversationTimeline.buildRows(from: conversation)
        let ids = rows.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(rows == [
            .topic(thread: t1, firstMessageId: 1),
            .bubble(message: messages[0], startsRun: true, endsRun: false),
            .bubble(message: messages[1], startsRun: false, endsRun: true),
            .bubble(message: messages[2], startsRun: true, endsRun: true),
            .topic(thread: t2, firstMessageId: 4),
            .bubble(message: messages[3], startsRun: true, endsRun: true),
            .bubble(message: messages[4], startsRun: true, endsRun: true),
            .topic(thread: t1, firstMessageId: 6),
            .bubble(message: messages[5], startsRun: true, endsRun: true),
        ])
    }

    // MARK: - userKeyOrNull、只读会话与 PmReplyTarget 草稿键兼容隔离

    @Test
    func userKeyOrNullPrefersTrimmedUsernameFallsBackToPositiveUidAndRejectsEmptyOrZero() {
        #expect(userKeyOrNull(username: " alice-dev ", uid: 400100) == "alice-dev")
        #expect(userKeyOrNull(username: "   ", uid: 400100) == "400100")
        #expect(userKeyOrNull(username: nil, uid: 42) == "42")
        #expect(userKeyOrNull(username: "", uid: 0) == nil)
        #expect(userKeyOrNull(username: "   ", uid: -1) == nil)
    }

    @Test
    func pmReplyTargetBuildsDraftKeyAndNewTopicFlagCorrectly() {
        let first = PmReplyTarget(receiver: "500", receiverId: 500, threadId: nil)
        #expect(first.draftKey == "500/0")
        let firstDraft = first.makeDraft(title: "你好", body: "第一次发信")
        #expect(firstDraft == PmDraft(receiver: "500", receiverId: 500, body: "第一次发信", title: "你好", replyTo: nil, newTopic: false))

        let reply = PmReplyTarget(receiver: "500", receiverId: 500, threadId: 33, threadTitle: "旧主题", quoteExcerpt: "摘要")
        #expect(reply.draftKey == "500/33")
        let replyDraft = reply.makeDraft(title: "   ", body: "顺着聊")
        #expect(replyDraft == PmDraft(receiver: "500", receiverId: 500, body: "顺着聊", title: "", replyTo: 33, newTopic: false))

        let newTopicDraft = reply.makeDraft(title: "  新话题  ", body: "另开一条线")
        #expect(newTopicDraft == PmDraft(receiver: "500", receiverId: 500, body: "另开一条线", title: "新话题", replyTo: 33, newTopic: true))
    }

    @Test
    func pmReplyTargetResolveExtractsLatestExcerptAndStripsBBCode() throws {
        let t1 = PmThread(id: 10, title: "讨论")
        let conversation = PmConversation(
            id: 7,
            peer: UserBo(id: 9, username: "peer", nickname: "对方"),
            threads: [t1],
            messages: [
                PmMessage(id: 1, threadId: 10, mine: false, body: "[b]加粗[/b] [mask]剧透[/mask]", sentAtMillis: 1000),
            ],
            replyReceiver: "peer",
            replyThreadId: 10
        )

        let target = try #require(PmReplyTarget.resolve(in: conversation))
        #expect(target.receiver == "peer")
        #expect(target.receiverId == 9)
        #expect(target.draftKey == "9/10")
        #expect(target.threadId == 10)
        #expect(target.threadTitle == "讨论")
        #expect(target.quoteExcerpt == "加粗 ██")
    }

    @Test
    func pmConversationReadOnlyAndReplyTargetDraftKeyIsolation() throws {
        let thread = PmThread(id: 500003, title: "Chogumi 测试新主题")
        let message = PmMessage(id: 500003, threadId: 500003, mine: false, body: "测试消息", sentAtMillis: 1_700_000_000_000)

        // 1. 已知正数 UID + 自定义用户名：发送使用用户名，但草稿键沿用正数 UID 以兼容旧版草稿
        let knownUidPeer = UserBo(id: 400100, username: "alice-dev", nickname: "Alice")
        let knownUidFirstTarget = try #require(
            PmReplyTarget.resolveForChat(peer: knownUidPeer, conversation: nil, selectedThreadId: nil)
        )
        #expect(knownUidFirstTarget.receiver == "alice-dev")
        #expect(knownUidFirstTarget.receiverId == 400100)
        #expect(knownUidFirstTarget.draftKey == "400100/0")

        // 2. 默认头像 + 自定义用户名（会话内无对方数字 UID）：按用户名隔离草稿键，不落入 "0/..." 碰撞
        let aliceDefaultPeer = UserBo(id: 0, username: "alice-dev", nickname: "Alice")
        let bobDefaultPeer = UserBo(id: 0, username: "bob_2", nickname: "Bob")
        let aliceConv = PmConversation(
            id: 303,
            peer: aliceDefaultPeer,
            threads: [thread],
            messages: [message],
            replyReceiver: "alice-dev",
            replyThreadId: 500003
        )
        let bobConv = PmConversation(
            id: 304,
            peer: bobDefaultPeer,
            threads: [thread],
            messages: [message],
            replyReceiver: "bob_2",
            replyThreadId: 500003
        )
        #expect(aliceConv.canReply)
        #expect(!aliceConv.isReadOnly)
        let aliceTarget = try #require(PmReplyTarget.resolveForChat(peer: aliceDefaultPeer, conversation: aliceConv))
        let bobTarget = try #require(PmReplyTarget.resolveForChat(peer: bobDefaultPeer, conversation: bobConv))
        #expect(aliceTarget.receiver == "alice-dev")
        #expect(aliceTarget.receiverId == nil)
        #expect(aliceTarget.draftKey == "alice-dev/500003")
        #expect(bobTarget.draftKey == "bob_2/500003")
        #expect(aliceTarget.draftKey != bobTarget.draftKey)

        // 若从收件人页已知对方正数 UID，fallbackPeerId 自动补齐 UID 草稿键
        let upgradedTarget = try #require(PmReplyTarget.resolveForChat(peer: knownUidPeer, conversation: aliceConv))
        #expect(upgradedTarget.receiver == "alice-dev")
        #expect(upgradedTarget.receiverId == 400100)
        #expect(upgradedTarget.draftKey == "400100/500003")

        // 3. 只读或系统会话：无 replyReceiver 时 canReply == false、isReadOnly == true 且不产出回复目标
        let systemPeer = UserBo(id: 0, username: "", nickname: "系统通知")
        let readOnlyConv = PmConversation(
            id: 900,
            peer: systemPeer,
            threads: [thread],
            messages: [message],
            replyReceiver: nil,
            replyThreadId: nil
        )
        #expect(!readOnlyConv.canReply)
        #expect(readOnlyConv.isReadOnly)
        #expect(PmReplyTarget.resolve(in: readOnlyConv) == nil)
        #expect(PmReplyTarget.resolveForChat(peer: systemPeer, conversation: readOnlyConv) == nil)
        #expect(PmReplyTarget.resolveForChat(peer: systemPeer, conversation: nil) == nil)

        // 无消息且无回复表单的空壳会话不误判为只读提示条
        let emptyShellConv = PmConversation(
            id: 901,
            peer: systemPeer,
            threads: [],
            messages: [],
            replyReceiver: "   ",
            replyThreadId: nil
        )
        #expect(!emptyShellConv.canReply)
        #expect(!emptyShellConv.isReadOnly)
    }

    // MARK: - PmRecipientFilter 筛选、绝交过滤与直输用户名

    @Test
    func pmRecipientFilterDeduplicatesBlockedAndDetectsDirectUsername() {
        let alice = UserBo(id: 10, username: "alice", nickname: "爱丽丝")
        let bob = UserBo(id: 20, username: "bob", nickname: "鲍勃")
        let blockedUser = UserBo(id: 30, username: "troll", nickname: "屏蔽人")
        let unknownIdPeer = UserBo(id: 0, username: "", nickname: "无UID路人")
        let recent = [
            PmConversationSummary(id: 1, peer: alice),
            PmConversationSummary(id: 2, peer: blockedUser),
            PmConversationSummary(id: 3, peer: unknownIdPeer),
        ]
        let friends = [alice, bob, blockedUser]
        let blocked = BlockedUsers(ids: [30])

        let all = PmRecipientFilter.filter(
            query: "",
            recent: recent,
            friends: friends,
            blocked: blocked,
            viewerId: 999,
            viewerUsername: "me"
        )
        #expect(all.directUsername == nil)
        #expect(all.recent.map(\.id) == [1, 3])
        #expect(all.friends.map(\.id) == [20])

        // 搜索好友已存在的用户名时不重复给 directUsername
        let existingFriendQuery = PmRecipientFilter.filter(
            query: "@BOB",
            recent: recent,
            friends: friends,
            blocked: blocked,
            viewerId: 999,
            viewerUsername: "me"
        )
        #expect(existingFriendQuery.directUsername == nil)
        #expect(existingFriendQuery.friends.map(\.id) == [20])

        // 搜索陌生合法用户名给出 directUsername，自动剥离前导 @
        let strangerQuery = PmRecipientFilter.filter(
            query: " @new_user_42 ",
            recent: recent,
            friends: friends,
            blocked: blocked,
            viewerId: 999,
            viewerUsername: "me"
        )
        #expect(strangerQuery.directUsername == "new_user_42")
        #expect(strangerQuery.recent.isEmpty)
        #expect(strangerQuery.friends.isEmpty)

        // 搜索带连字符的自定义用户名同样给出 directUsername（对齐 BgmWeb.isSafeSlug）
        let hyphenQuery = PmRecipientFilter.filter(
            query: " @alice-dev ",
            recent: recent,
            friends: friends,
            blocked: blocked,
            viewerId: 999,
            viewerUsername: "me"
        )
        #expect(hyphenQuery.directUsername == "alice-dev")

        // 搜索自己或非法字符不给 directUsername
        #expect(
            PmRecipientFilter.filter(query: "me", recent: [], friends: [], blocked: .none, viewerId: 999, viewerUsername: "me").directUsername == nil
        )
        #expect(
            PmRecipientFilter.filter(query: "中文名", recent: [], friends: [], blocked: .none).directUsername == nil
        )
    }
}
