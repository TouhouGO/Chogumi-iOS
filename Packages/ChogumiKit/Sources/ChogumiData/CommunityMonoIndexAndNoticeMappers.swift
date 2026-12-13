import ChogumiModel
import ChogumiNetwork
import Foundation

// MARK: - 小组与社区帖子流映射

public extension P1AvatarDTO {
    var groupIconURL: String? {
        userAvatarURL(large: large, medium: medium, small: small)
    }
}

public extension P1SlimGroupDTO {
    func toGroupSummaryBo() -> GroupSummaryBo {
        GroupSummaryBo(
            name: name,
            title: WebHTMLParser.unescapeHTMLEntities(title),
            icon: icon.groupIconURL,
            members: members
        )
    }
}

public extension P1GroupDTO {
    /// `membership.role >= 0`（成员、组长、管理员、禁言成员）均视为已加入；负数或缺失视为未加入。
    func toGroupBo() -> GroupBo {
        GroupBo(
            summary: GroupSummaryBo(
                name: name,
                title: WebHTMLParser.unescapeHTMLEntities(title),
                icon: icon.groupIconURL,
                members: members
            ),
            description: description,
            topics: topics,
            createdAtMillis: createdAt * 1000,
            joined: (membership?.role ?? -1) >= 0
        )
    }
}

public extension P1RakuenTopicDTO {
    func toCommunityTopicBo() -> CommunityTopicBo? {
        switch self {
        case .group(let dto):
            return makeGroupTopicBo(
                id: dto.id,
                title: dto.title,
                group: dto.group.toGroupSummaryBo(),
                author: dto.creator.toUserBo(),
                replies: dto.replyCount,
                updatedAtSeconds: dto.updatedAt
            )
        case .subject(let dto):
            return CommunityTopicBo(
                key: "subject:\(dto.id)",
                webURL: BgmWeb.topicURL(type: .subject, id: dto.id),
                title: WebHTMLParser.unescapeHTMLEntities(dto.title),
                episode: nil,
                source: .subject(dto.subject.toTopicSubjectBo()),
                author: dto.creator.toUserBo(),
                replies: dto.replyCount,
                updatedAtMillis: dto.updatedAt * 1000
            )
        case .episode(let dto):
            let episode = EpisodeBo(
                id: dto.episode.id,
                subjectId: dto.subject.id,
                type: dto.episode.type,
                name: WebHTMLParser.unescapeHTMLEntities(dto.episode.name),
                nameCn: WebHTMLParser.unescapeHTMLEntities(dto.episode.nameCN),
                sort: dto.episode.sort,
                comment: dto.episode.comment
            )
            return CommunityTopicBo(
                key: "episode:\(dto.id)",
                webURL: BgmWeb.episodeURL(id: dto.id),
                title: episode.displayName,
                episode: episode,
                source: .subject(dto.subject.toTopicSubjectBo()),
                author: nil,
                replies: episode.comment,
                updatedAtMillis: dto.updatedAt * 1000
            )
        case .character(let dto):
            return makeMonoTopicBo(
                type: .character,
                id: dto.id,
                name: dto.name,
                nameCn: dto.nameCN,
                images: dto.images,
                comments: dto.comment,
                updatedAtSeconds: dto.updatedAt
            )
        case .person(let dto):
            return makeMonoTopicBo(
                type: .person,
                id: dto.id,
                name: dto.name,
                nameCn: dto.nameCN,
                images: dto.images,
                comments: dto.comment,
                updatedAtSeconds: dto.updatedAt
            )
        case .unknown:
            return nil
        }
    }
}

public extension P1GroupTopicDTO {
    func toCommunityTopicBo() -> CommunityTopicBo {
        makeGroupTopicBo(
            id: id,
            title: title,
            group: group.toGroupSummaryBo(),
            author: creator?.toUserBo(),
            replies: replyCount,
            updatedAtSeconds: updatedAt
        )
    }

    func toDetailBo(currentUserId: Int? = nil) -> TopicDetailBo {
        makeTopicDetailBo(
            id: id,
            title: title,
            parent: .group(group.toGroupSummaryBo()),
            creatorId: creatorID,
            replyCount: replyCount,
            createdAtSeconds: createdAt,
            replies: replies,
            currentUserId: currentUserId
        )
    }
}

public extension P1SubjectTopicDTO {
    func toDetailBo(currentUserId: Int? = nil) -> TopicDetailBo {
        makeTopicDetailBo(
            id: id,
            title: title,
            parent: .subject(subject.toTopicSubjectBo()),
            creatorId: creatorID,
            replyCount: replyCount,
            createdAtSeconds: createdAt,
            replies: replies,
            currentUserId: currentUserId
        )
    }
}

public extension P1TopicDTO {
    /// 小组新帖归并流中带来源小组的帖子。
    func toCommunityTopicBo(group: GroupSummaryBo) -> CommunityTopicBo {
        makeGroupTopicBo(
            id: id,
            title: title,
            group: group,
            author: creator?.toUserBo(),
            replies: replyCount,
            updatedAtSeconds: updatedAt
        )
    }

    /// 小组详情页内自身的帖子（无需重复带小组来源）。
    func toGroupPageTopicBo() -> CommunityTopicBo {
        makeGroupTopicBo(
            id: id,
            title: title,
            group: nil,
            author: creator?.toUserBo(),
            replies: replyCount,
            updatedAtSeconds: updatedAt
        )
    }
}

// MARK: - 话题楼层映射（被删楼层强制置空正文）

public extension P1ReplyBaseDTO {
    func toCommentItemBo(topicId: Int, relatedId: Int, currentUserId: Int? = nil) -> CommentItemBo {
        let mappedState = commentState(from: state)
        let safeContent: String
        if mappedState == .deleted {
            safeContent = ""
        } else {
            let decoded = WebHTMLParser.unescapeHTMLEntities(content)
            let isBlank = decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            safeContent = (isBlank && ![0, 3, 4, 8].contains(state)) ? "" : decoded
        }
        return CommentItemBo(
            id: id,
            mainId: topicId,
            relatedId: relatedId,
            creatorId: creatorID,
            creatorNickname: creator.map { WebHTMLParser.unescapeHTMLEntities($0.nickname) } ?? "",
            creatorUsername: creator?.username ?? "",
            creatorAvatar: creator.flatMap { userAvatarURL(large: $0.avatar.large, medium: $0.avatar.medium, small: $0.avatar.small) },
            content: safeContent,
            createdAtMillis: createdAt * 1000,
            state: mappedState,
            reactions: (reactions ?? []).map { $0.toReactionBo(currentUserId: currentUserId) },
            creatorSign: creator.map { WebHTMLParser.unescapeHTMLEntities($0.sign) } ?? "",
            collection: nil,
            isOwn: currentUserId != nil && creatorID == currentUserId
        )
    }
}

public extension P1ReplyDTO {
    func toCommentThreadBo(topicId: Int, currentUserId: Int? = nil) -> CommentThreadBo {
        let anchor = P1ReplyBaseDTO(
            id: id,
            creatorID: creatorID,
            creator: creator,
            createdAt: createdAt,
            content: content,
            state: state,
            reactions: reactions
        ).toCommentItemBo(topicId: topicId, relatedId: 0, currentUserId: currentUserId)
        let children = replies.map {
            $0.toCommentItemBo(topicId: topicId, relatedId: id, currentUserId: currentUserId)
        }
        return CommentThreadBo(anchor: anchor, replies: children)
    }
}

// MARK: - 角色与人物映射

public extension P1InfoboxItemDTO {
    func toSubjectInfoboxBo() -> SubjectInfoboxBo? {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { return nil }
        let displayValues = values.compactMap { infoboxValueText(subKey: $0.k, value: $0.v) }
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !displayValues.isEmpty else { return nil }
        return SubjectInfoboxBo(key: trimmedKey, values: displayValues)
    }
}

public extension P1CharacterDTO {
    func toBo() -> MonoDetailsBo {
        MonoDetailsBo(
            id: id,
            name: name,
            nameCn: nameCN,
            careers: [],
            summary: summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? info : summary,
            image: images?.toRelatedImagesBo().posterURL,
            infobox: infobox.compactMap { $0.toSubjectInfoboxBo() },
            collectCount: collects,
            isCollected: (collectedAt ?? 0) > 0
        )
    }
}

public extension P1PersonDTO {
    func toBo() -> MonoDetailsBo {
        MonoDetailsBo(
            id: id,
            name: name,
            nameCn: nameCN,
            careers: career,
            summary: summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? info : summary,
            image: images?.toRelatedImagesBo().posterURL,
            infobox: infobox.compactMap { $0.toSubjectInfoboxBo() },
            collectCount: collects,
            isCollected: (collectedAt ?? 0) > 0
        )
    }
}

public extension P1CharacterSubjectDTO {
    func toBo() -> MonoWorkBo {
        MonoWorkBo(
            id: subject.id,
            name: subject.name,
            nameCn: subject.nameCN,
            image: subject.images?.toRelatedImagesBo().posterURL,
            subjectType: SubjectType.from(subject.type) ?? .unknown,
            ratingScore: subject.rating.score,
            ratingTotal: subject.rating.total,
            date: parseSubjectYearMonth(subject.info),
            role: CastRole.from(type),
            actors: casts.map { cast in
                MonoPersonRefBo(
                    id: cast.person.id,
                    name: displayNameOf(name: cast.person.name, nameCn: cast.person.nameCN),
                    avatarURL: cast.person.images?.toRelatedImagesBo().avatarURL,
                    summary: cast.summary
                )
            }
        )
    }
}

public extension P1PersonWorkDTO {
    func toBo() -> MonoWorkBo {
        var seen = Set<String>()
        var labels: [String] = []
        for pos in positions {
            let candidate = [pos.type.cn, pos.type.en, pos.type.jp, pos.summary]
                .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
            if !candidate.isEmpty, seen.insert(candidate).inserted {
                labels.append(candidate)
            }
        }
        return MonoWorkBo(
            id: subject.id,
            name: subject.name,
            nameCn: subject.nameCN,
            image: subject.images?.toRelatedImagesBo().posterURL,
            subjectType: SubjectType.from(subject.type) ?? .unknown,
            ratingScore: subject.rating.score,
            ratingTotal: subject.rating.total,
            date: parseSubjectYearMonth(subject.info),
            positions: labels
        )
    }
}

public extension P1PersonCharacterDTO {
    func toBo() -> MonoCharacterRefBo {
        let subjectName = relations.first.map {
            displayNameOf(name: $0.subject.name, nameCn: $0.subject.nameCN)
        } ?? ""
        return MonoCharacterRefBo(
            id: character.id,
            name: character.name,
            nameCn: character.nameCN,
            avatarURL: character.images?.toRelatedImagesBo().avatarURL,
            subjectName: subjectName
        )
    }
}

public extension P1CharacterRelationDTO {
    func toBo() -> MonoRelationBo {
        let rel = relation.cn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? relation.desc : relation.cn
        return MonoRelationBo(
            id: character.id,
            name: character.name,
            nameCn: character.nameCN,
            relation: rel,
            image: character.images?.toRelatedImagesBo().avatarURL
        )
    }
}

public extension P1PersonRelationDTO {
    func toBo() -> MonoRelationBo {
        let rel = relation.cn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? relation.desc : relation.cn
        return MonoRelationBo(
            id: person.id,
            name: person.name,
            nameCn: person.nameCN,
            relation: rel,
            image: person.images?.toRelatedImagesBo().avatarURL
        )
    }
}

// MARK: - 目录详情与收录映射

public extension P1IndexDTO {
    func toDetailsBo(currentUserId: Int? = nil) -> IndexDetailsBo {
        let typePairs: [(SubjectType, Int?)] = [
            (.book, stats.subject.book),
            (.anime, stats.subject.anime),
            (.music, stats.subject.music),
            (.game, stats.subject.game),
            (.real, stats.subject.real),
        ]
        let typeCounts = typePairs.compactMap { type, count -> SubjectTypeCount? in
            guard let count, count > 0 else { return nil }
            return SubjectTypeCount(type: type, count: count)
        }
        let subjectSum = typeCounts.reduce(0) { $0 + $1.count }
        let rawCategories: [(IndexCategory, Int)] = [
            (.subject, subjectSum),
            (.character, stats.character ?? 0),
            (.person, stats.person ?? 0),
            (.episode, stats.episode ?? 0),
            (.blog, stats.blog ?? 0),
            (.groupTopic, stats.groupTopic ?? 0),
            (.subjectTopic, stats.subjectTopic ?? 0),
        ]
        let categoryCounts = rawCategories.compactMap { category, count in
            count > 0 ? IndexCategoryCount(category: category, count: count) : nil
        }
        return IndexDetailsBo(
            id: id,
            title: WebHTMLParser.unescapeHTMLEntities(title),
            description: desc,
            total: total,
            collects: collects,
            replies: replies,
            typeCounts: typeCounts,
            categoryCounts: categoryCounts,
            createdAtMillis: createdAt * 1000,
            updatedAtMillis: updatedAt * 1000,
            creator: user?.toUserBo(),
            isCollected: (collectedAt ?? 0) > 0,
            isPrivate: isPrivate,
            isOwn: currentUserId != nil && uid == currentUserId
        )
    }
}

public extension P1IndexRelatedDTO {
    func toEntryBo() -> IndexEntryBo? {
        guard let category = IndexCategory.from(cat) else { return nil }
        switch category {
        case .subject:
            guard let s = subject else { return nil }
            return IndexEntryBo(
                id: id,
                targetId: s.id,
                category: .subject,
                name: s.name,
                nameCn: s.nameCN,
                cover: s.images?.toRelatedImagesBo().posterURL,
                subjectType: SubjectType.from(s.type) ?? .unknown,
                info: s.info,
                comment: comment,
                order: order,
                ratingScore: s.rating.score,
                ratingTotal: s.rating.total,
                date: parseSubjectYearMonth(s.info)
            )
        case .character:
            guard let c = character else { return nil }
            return IndexEntryBo(
                id: id,
                targetId: c.id,
                category: .character,
                name: c.name,
                nameCn: c.nameCN,
                cover: c.images?.toRelatedImagesBo().avatarURL,
                info: c.info,
                comment: comment,
                order: order
            )
        case .person:
            guard let p = person else { return nil }
            return IndexEntryBo(
                id: id,
                targetId: p.id,
                category: .person,
                name: p.name,
                nameCn: p.nameCN,
                cover: p.images?.toRelatedImagesBo().avatarURL,
                info: p.info,
                comment: comment,
                order: order
            )
        case .episode:
            guard let e = episode else { return nil }
            let parentName = e.subject.map { displayNameOf(name: $0.name, nameCn: $0.nameCN) } ?? ""
            return IndexEntryBo(
                id: id,
                targetId: e.id,
                category: .episode,
                name: e.name,
                nameCn: e.nameCN,
                parentName: parentName,
                episodeSort: e.sort,
                comment: comment,
                order: order
            )
        case .blog:
            guard let b = blog else { return nil }
            return IndexEntryBo(
                id: id,
                targetId: b.id,
                category: .blog,
                name: WebHTMLParser.unescapeHTMLEntities(b.title),
                parentName: b.user?.toUserBo().displayName ?? "",
                comment: comment,
                order: order
            )
        case .groupTopic:
            guard let t = groupTopic else { return nil }
            return IndexEntryBo(
                id: id,
                targetId: t.id,
                category: .groupTopic,
                name: WebHTMLParser.unescapeHTMLEntities(t.title),
                parentName: WebHTMLParser.unescapeHTMLEntities(t.group.title),
                comment: comment,
                order: order
            )
        case .subjectTopic:
            guard let t = subjectTopic else { return nil }
            return IndexEntryBo(
                id: id,
                targetId: t.id,
                category: .subjectTopic,
                name: WebHTMLParser.unescapeHTMLEntities(t.title),
                parentName: displayNameOf(name: t.subject.name, nameCn: t.subject.nameCN),
                comment: comment,
                order: order
            )
        }
    }
}

// MARK: - 社区通知与站内短信映射

public extension P1NoticeDTO {
    func toBo() -> NoticeBo {
        NoticeBo(
            id: id,
            type: type,
            sender: NoticeSenderBo(
                id: sender.id,
                username: sender.username,
                nickname: WebHTMLParser.unescapeHTMLEntities(sender.nickname),
                avatar: userAvatarURL(large: sender.avatar.large, medium: sender.avatar.medium, small: sender.avatar.small) ?? ""
            ),
            title: WebHTMLParser.unescapeHTMLEntities(title),
            mainId: mainID,
            relatedId: relatedID,
            createdAtMillis: createdAt * 1000,
            unread: unread
        )
    }
}

public extension PmConversationRow {
    func toSummary() -> PmConversationSummary {
        PmConversationSummary(
            id: id,
            peer: makePmPeerUser(id: peerId ?? 0, username: "", nickname: peerName, avatar: peerAvatar),
            date: CalendarDate.parse(date),
            preview: preview,
            unread: unread
        )
    }
}

public extension PmConversationPage {
    func toConversation(id: Int, peerUsername: String, timeZone: TimeZone) -> PmConversation {
        PmConversation(
            id: id,
            peer: makePmPeerUser(id: peerId ?? 0, username: peerUsername, nickname: peerName, avatar: peerAvatar),
            threads: threads.map { PmThread(id: $0.id, title: $0.title) },
            messages: messages.map { message in
                PmMessage(
                    id: message.id,
                    threadId: message.threadId,
                    mine: message.mine,
                    body: PmPageParsers.bbcodeOfHtml(message.bodyHTML),
                    sentAtMillis: parseWebDateTimeMillis(message.sentAt, timeZone: timeZone)
                )
            },
            replyReceiver: replyReceiver,
            replyThreadId: replyThreadId
        )
    }
}

// MARK: - Private Helpers

private func makeGroupTopicBo(
    id: Int,
    title: String,
    group: GroupSummaryBo?,
    author: UserBo?,
    replies: Int,
    updatedAtSeconds: Int64
) -> CommunityTopicBo {
    CommunityTopicBo(
        key: "group:\(id)",
        webURL: BgmWeb.topicURL(type: .group, id: id),
        title: WebHTMLParser.unescapeHTMLEntities(title),
        episode: nil,
        source: group.map { .group($0) },
        author: author,
        replies: replies,
        updatedAtMillis: updatedAtSeconds * 1000
    )
}

private func makeMonoTopicBo(
    type: MonoType,
    id: Int,
    name: String,
    nameCn: String,
    images: P1PersonImagesDTO?,
    comments: Int,
    updatedAtSeconds: Int64
) -> CommunityTopicBo {
    let prefix = type == .character ? "character" : "person"
    return CommunityTopicBo(
        key: "\(prefix):\(id)",
        webURL: BgmWeb.monoURL(type: type, id: id),
        title: displayNameOf(
            name: WebHTMLParser.unescapeHTMLEntities(name),
            nameCn: WebHTMLParser.unescapeHTMLEntities(nameCn)
        ),
        episode: nil,
        source: .mono(type: type, imageURL: images?.toRelatedImagesBo().avatarURL),
        author: nil,
        replies: comments,
        updatedAtMillis: updatedAtSeconds * 1000
    )
}

private func makeTopicDetailBo(
    id: Int,
    title: String,
    parent: TopicParent,
    creatorId: Int,
    replyCount: Int,
    createdAtSeconds: Int64,
    replies: [P1ReplyDTO],
    currentUserId: Int?
) -> TopicDetailBo {
    TopicDetailBo(
        id: id,
        title: WebHTMLParser.unescapeHTMLEntities(title),
        parent: parent,
        creatorId: creatorId,
        replyCount: replyCount,
        createdAtMillis: createdAtSeconds * 1000,
        threads: replies.map { $0.toCommentThreadBo(topicId: id, currentUserId: currentUserId) }
    )
}

private func makePmPeerUser(id: Int, username: String, nickname: String, avatar: String) -> UserBo {
    UserBo(
        id: id,
        username: username,
        nickname: nickname,
        avatarLarge: avatar,
        avatarMedium: avatar,
        avatarSmall: avatar
    )
}

/// 解析网页私信时刻 `YYYY-M-D H:mm`（按账号在 bgm.tv 设置的时区解释），解析失败返回 0。
func parseWebDateTimeMillis(_ raw: String, timeZone: TimeZone) -> Int64 {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let parts = trimmed.split(separator: " ", maxSplits: 1)
    guard parts.count == 2,
          let date = CalendarDate.parse(String(parts[0])) else {
        return 0
    }
    let timeParts = parts[1].split(separator: ":")
    guard timeParts.count == 2,
          let hour = Int(timeParts[0]),
          let minute = Int(timeParts[1]),
          (0...23).contains(hour),
          (0...59).contains(minute) else {
        return 0
    }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    var comps = DateComponents()
    comps.calendar = calendar
    comps.timeZone = timeZone
    comps.year = date.year
    comps.month = date.month
    comps.day = date.day
    comps.hour = hour
    comps.minute = minute
    comps.second = 0
    guard let resolved = calendar.date(from: comps) else { return 0 }
    return Int64((resolved.timeIntervalSince1970 * 1000.0).rounded())
}
