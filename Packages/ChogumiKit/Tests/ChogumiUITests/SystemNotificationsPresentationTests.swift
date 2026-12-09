import ChogumiModel
import ChogumiUI
import Foundation
import Testing

struct SystemNotificationsPresentationTests {
    @Test
    func intervalModeAndChannelLabelsAreNonEmptyAndFreeOfMiddleDots() {
        let forbiddenDots = CharacterSet(charactersIn: "·•・⋅∙‧･")
        for interval in CommunityCheckInterval.allCases {
            #expect(!interval.displayLabel.isEmpty)
            #expect(interval.displayLabel.rangeOfCharacter(from: forbiddenDots) == nil)
        }
        for mode in AiringReminderMode.allCases {
            #expect(!mode.displayLabel.isEmpty)
            #expect(mode.displayLabel.rangeOfCharacter(from: forbiddenDots) == nil)
        }
        for channel in NoticeChannel.allCases {
            #expect(!channel.displayLabel.isEmpty)
            #expect(channel.displayLabel.rangeOfCharacter(from: forbiddenDots) == nil)
        }
        #expect(SettingsSection.notifications.title == "通知")
        #expect(SettingsSection.notifications.systemImage == "bell")
    }

    @Test
    func notificationCopyUsesEpisodeCharacterAndFormatsAllVariants() {
        let noticeWithTitle = NoticeBo(
            id: 1,
            type: 2,
            sender: NoticeSenderBo(id: 9, username: "bob", nickname: "阿博"),
            title: "新番讨论",
            mainId: 100,
            relatedId: 200,
            createdAtMillis: 0,
            unread: true
        )
        let copy1 = SystemNotificationCopy.communityNotice(noticeWithTitle)
        #expect(copy1.title == "阿博")
        #expect(copy1.body.contains("「新番讨论」"))

        let noticeWithoutTitle = NoticeBo(
            id: 2,
            type: 14,
            sender: NoticeSenderBo(id: 9, username: "bob", nickname: ""),
            title: "   ",
            mainId: 0,
            relatedId: 0,
            createdAtMillis: 0,
            unread: true
        )
        let copy2 = SystemNotificationCopy.communityNotice(noticeWithoutTitle)
        #expect(copy2.title == "bob")
        #expect(!copy2.body.contains("「"))

        let msgCopy = SystemNotificationCopy.unreadMessages(count: 3)
        #expect(msgCopy.title == "3 封未读短信")

        let subject = SubjectBo(id: 50, type: .anime, name: "Frieren", nameCn: "葬送的芙莉莲")
        let ep = EpisodeBo(id: 500, subjectId: 50, type: 0, name: "", nameCn: "", sort: 8, airdate: "2026-12-01")
        let atTime = AiringMinute(minutes: 23 * 60)

        #expect(SystemNotificationCopy.airingReminder(AiringReminder(subject: subject, episode: ep, airing: atTime)).body == "第 8 集 23:00 开播")
        #expect(SystemNotificationCopy.airingReminder(AiringReminder(subject: subject, episode: ep, airing: nil)).body == "第 8 集 今天更新")
        #expect(SystemNotificationCopy.airingReminder(AiringReminder(subject: subject, episode: nil, airing: atTime)).body == "23:00 开播")
        #expect(SystemNotificationCopy.airingReminder(AiringReminder(subject: subject, episode: nil, airing: nil)).body == "今天更新")

        let digest = SystemNotificationCopy.airingDigest([
            AiringReminder(subject: subject, episode: ep, airing: atTime),
            AiringReminder(subject: subject, episode: nil, airing: nil),
        ])
        #expect(digest.title == "今天要播 2 部")
        #expect(digest.body == "23:00 葬送的芙莉莲 第 8 集\n时间待定 葬送的芙莉莲")
        #expect(!digest.body.contains("话"))
    }

    @Test
    func notificationPayloadAndIdentifiersRoundTripAndRejectMalformed() {
        let notice = SystemNotificationPayload.notice(
            accountId: 12,
            sessionGeneration: 7,
            noticeId: 88,
            routeURL: "https://bgm.tv/group/topic/10#post_5"
        )
        #expect(SystemNotificationPayload.from(userInfo: notice.toUserInfo()) == notice)
        #expect(notice.isCommunity)

        let message = SystemNotificationPayload.message(accountId: 12, sessionGeneration: 7)
        #expect(SystemNotificationPayload.from(userInfo: message.toUserInfo()) == message)
        #expect(message.isCommunity)

        let airing = SystemNotificationPayload.airing(
            accountId: 12,
            sessionGeneration: 7,
            subjectId: 300,
            episodeId: 9001
        )
        #expect(SystemNotificationPayload.from(userInfo: airing.toUserInfo()) == airing)
        #expect(!airing.isCommunity)

        let digest = SystemNotificationPayload.airingDigest(accountId: 12, sessionGeneration: 7)
        #expect(SystemNotificationPayload.from(userInfo: digest.toUserInfo()) == digest)
        #expect(!digest.isCommunity)

        #expect(SystemNotificationPayload.from(userInfo: [:]) == nil)
        #expect(SystemNotificationPayload.from(userInfo: ["chogumi_kind": "notice", "chogumi_account_id": 1]) == nil)

        let id = SystemNotificationIdentifiers.noticeIdentifier(id: 456)
        #expect(SystemNotificationIdentifiers.noticeId(fromIdentifier: id) == 456)
        #expect(SystemNotificationIdentifiers.isCommunityIdentifier(id))
        #expect(!SystemNotificationIdentifiers.isAiringIdentifier(id))
        #expect(SystemNotificationIdentifiers.isAiringIdentifier("airing.1.2026-12-01.50"))
        #expect(SystemNotificationIdentifiers.isAiringIdentifier("airing_digest.1.2026-12-01"))

        let parsedSingle = SystemNotificationIdentifiers.airingEntry(fromIdentifier: "airing.42.2026-12-01.500")
        #expect(parsedSingle?.accountId == 42)
        #expect(parsedSingle?.dateISO == "2026-12-01")
        #expect(parsedSingle?.subjectId == 500)

        let parsedDigest = SystemNotificationIdentifiers.airingEntry(fromIdentifier: "airing_digest.42.2026-12-01")
        #expect(parsedDigest?.accountId == 42)
        #expect(parsedDigest?.dateISO == "2026-12-01")
        #expect(parsedDigest?.subjectId == 0)

        #expect(SystemNotificationIdentifiers.airingEntry(fromIdentifier: id) == nil)
        #expect(SystemNotificationIdentifiers.airingEntry(fromIdentifier: "airing.bad.2026-12-01") == nil)
        #expect(SystemNotificationIdentifiers.airingEntry(fromIdentifier: "airing_digest.bad") == nil)
    }

    @Test
    func dailyTimeFormattingAndNotificationSettingsPolicyCoverFocusAndDeniedStates() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let ref = cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 12, minute: 0))!
        for minute in [0, 9 * 60, 23 * 60 + 59] {
            let d = SettingsNotificationTimeFormatting.date(forMinuteOfDay: minute, referenceDate: ref, calendar: cal)
            #expect(SettingsNotificationTimeFormatting.minuteOfDay(from: d, calendar: cal) == minute)
        }

        let bothOn = NotificationSettings(community: true, airing: true)
        // Focus mode disables community while airing remains active.
        #expect(!NotificationSettingsViewPolicy.effectiveCommunityOn(settings: bothOn, permission: .authorized, communityAvailable: false))
        #expect(NotificationSettingsViewPolicy.effectiveAiringOn(settings: bothOn, permission: .authorized))
        #expect(NotificationSettingsViewPolicy.communitySubtitle(settings: bothOn, permission: .authorized, communityAvailable: false) == "专注模式开着")

        // Revoked system permission turns effective switches off and surfaces system guidance.
        #expect(!NotificationSettingsViewPolicy.effectiveCommunityOn(settings: bothOn, permission: .denied, communityAvailable: true))
        #expect(!NotificationSettingsViewPolicy.effectiveAiringOn(settings: bothOn, permission: .denied))
        #expect(NotificationSettingsViewPolicy.communitySubtitle(settings: bothOn, permission: .denied, communityAvailable: true) == "系统里关掉了通知，点这里去打开")
        #expect(NotificationSettingsViewPolicy.airingSubtitle(settings: bothOn, permission: .denied) == "系统里关掉了通知，点这里去打开")

        #expect(NotificationSettingsViewPolicy.backgroundRefreshSubtitle(for: .available) == nil)
        #expect(NotificationSettingsViewPolicy.backgroundRefreshSubtitle(for: .denied) != nil)
        #expect(NotificationSettingsViewPolicy.backgroundRefreshSubtitle(for: .restricted) != nil)
    }
}
