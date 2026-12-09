import ChogumiModel
import ChogumiNetwork
import Foundation

// MARK: - 用户资料与日志映射

public extension MeDTO {
    func toUserBo() -> UserBo {
        UserBo(
            id: id,
            username: username,
            nickname: nickname,
            avatarLarge: avatar.large,
            avatarMedium: avatar.medium,
            avatarSmall: avatar.small,
            sign: sign,
            joinedAtMillis: regTime.map(parseISOTimestampMillis) ?? 0
        )
    }
}

public extension P1FullUserDTO {
    func toFullBo() -> UserBo {
        var subjectStats: [SubjectType: [CollectionType: Int]] = [:]
        for (typeKey, row) in stats.subject {
            guard let rawType = Int(typeKey), let subjectType = SubjectType.from(rawType) else {
                continue
            }
            var counts: [CollectionType: Int] = [:]
            for (statusKey, count) in row {
                guard let rawStatus = Int(statusKey),
                      let status = CollectionType.from(rawStatus),
                      status != .unknown else {
                    continue
                }
                counts[status] = count
            }
            if !counts.isEmpty {
                subjectStats[subjectType] = counts
            }
        }
        return UserBo(
            id: id,
            username: username,
            nickname: WebHTMLParser.unescapeHTMLEntities(nickname),
            avatarLarge: avatar.large,
            avatarMedium: avatar.medium,
            avatarSmall: avatar.small,
            sign: WebHTMLParser.unescapeHTMLEntities(sign),
            site: site,
            location: location,
            bio: bio,
            joinedAtMillis: joinedAt * 1000,
            subjectStats: subjectStats,
            characterCount: stats.mono.character,
            personCount: stats.mono.person,
            blogCount: stats.blog,
            groupCount: stats.group
        )
    }
}

public extension P1SlimUserDTO {
    func toBo() -> UserBo {
        UserBo(
            id: id,
            username: username,
            nickname: WebHTMLParser.unescapeHTMLEntities(nickname),
            avatarLarge: avatar.large,
            avatarMedium: avatar.medium,
            avatarSmall: avatar.small,
            sign: WebHTMLParser.unescapeHTMLEntities(sign)
        )
    }
}

public extension P1BlogEntryDTO {
    func toBo(currentUserId: Int? = nil) -> BlogDetailsBo {
        BlogDetailsBo(
            id: id,
            title: WebHTMLParser.unescapeHTMLEntities(title),
            content: content,
            replies: replies,
            createdAtMillis: createdAt * 1000,
            author: user.toUserBo(),
            isOwn: currentUserId != nil && uid == currentUserId
        )
    }
}

// MARK: - 时间线映射

public extension P1TimelineDTO {
    func toTimelineItem(currentUserId: Int? = nil, fallbackUser: UserBo? = nil) -> TimelineItemBo {
        var targets: [TimelineTargetBo] = []

        for user in memo.daily?.users ?? [] {
            let unescapedNickname = WebHTMLParser.unescapeHTMLEntities(user.nickname)
            targets.append(
                TimelineTargetBo(
                    title: userDisplayNameOf(username: user.username, nickname: unescapedNickname, uid: user.id),
                    url: BgmWeb.userURL(userKey: userKeyOf(username: user.username, uid: user.id)),
                    description: WebHTMLParser.unescapeHTMLEntities(user.sign),
                    imageURL: userAvatarURL(
                        large: user.avatar.large,
                        medium: user.avatar.medium,
                        small: user.avatar.small
                    )
                )
            )
        }

        for group in memo.daily?.groups ?? [] {
            targets.append(
                TimelineTargetBo(
                    title: WebHTMLParser.unescapeHTMLEntities(group.title),
                    url: BgmWeb.groupURL(name: group.name),
                    segments: [.groupMembers(count: group.members)],
                    imageURL: userAvatarURL(
                        large: group.icon.large,
                        medium: group.icon.medium,
                        small: group.icon.small
                    )
                )
            )
        }

        if let wikiSubject = memo.wiki?.subject {
            targets.append(wikiSubject.toTimelineTarget())
        }

        for collection in memo.subject ?? [] {
            let base = collection.subject.toTimelineTarget()
            targets.append(
                TimelineTargetBo(
                    title: base.title,
                    url: base.url,
                    subject: base.subject,
                    description: WebHTMLParser.unescapeHTMLEntities(collection.comment),
                    rating: collection.rate.flatMap { $0 > 0 ? $0 : nil },
                    segments: base.segments,
                    imageURL: base.imageURL
                )
            )
        }

        if let batchProgress = memo.progress?.batch {
            let base = batchProgress.subject.toTimelineTarget()
            targets.append(
                TimelineTargetBo(
                    title: base.title,
                    url: base.url,
                    subject: base.subject,
                    description: base.description,
                    rating: base.rating,
                    segments: [
                        .progressBatch(
                            epsTotal: batchProgress.epsTotal,
                            epsUpdate: batchProgress.epsUpdate,
                            volsTotal: batchProgress.volsTotal,
                            volsUpdate: batchProgress.volsUpdate
                        ),
                    ],
                    imageURL: base.imageURL
                )
            )
        }

        if let singleProgress = memo.progress?.single {
            let episode = singleProgress.episode
            let epName = WebHTMLParser.unescapeHTMLEntities(
                displayNameOf(name: episode.name, nameCn: episode.nameCN)
            )
            let base = singleProgress.subject.toTimelineTarget()
            targets.append(
                TimelineTargetBo(
                    title: base.title,
                    url: base.url,
                    subject: base.subject,
                    description: base.description,
                    rating: base.rating,
                    segments: [.episodeProgress(sort: episode.sort, name: epName)],
                    imageURL: base.imageURL
                )
            )
            targets.append(
                TimelineTargetBo(
                    title: epName,
                    url: BgmWeb.episodeURL(id: episode.id)
                )
            )
        }

        if let blog = memo.blog {
            targets.append(
                TimelineTargetBo(
                    title: WebHTMLParser.unescapeHTMLEntities(blog.title),
                    url: BgmWeb.blogURL(id: blog.id),
                    description: WebHTMLParser.unescapeHTMLEntities(blog.summary)
                )
            )
        }

        if let index = memo.index {
            targets.append(
                TimelineTargetBo(
                    title: WebHTMLParser.unescapeHTMLEntities(index.title),
                    url: BgmWeb.indexURL(id: index.id),
                    segments: [.indexTotal(count: index.total)]
                )
            )
        }

        for character in memo.mono?.characters ?? [] {
            targets.append(
                TimelineTargetBo(
                    title: WebHTMLParser.unescapeHTMLEntities(
                        displayNameOf(name: character.name, nameCn: character.nameCN)
                    ),
                    url: BgmWeb.monoURL(type: .character, id: character.id),
                    description: WebHTMLParser.unescapeHTMLEntities(character.info),
                    imageURL: character.images?.toRelatedImagesBo().avatarURL
                )
            )
        }

        for person in memo.mono?.persons ?? [] {
            targets.append(
                TimelineTargetBo(
                    title: WebHTMLParser.unescapeHTMLEntities(
                        displayNameOf(name: person.name, nameCn: person.nameCN)
                    ),
                    url: BgmWeb.monoURL(type: .person, id: person.id),
                    description: WebHTMLParser.unescapeHTMLEntities(person.info),
                    imageURL: person.images?.toRelatedImagesBo().avatarURL
                )
            )
        }

        let text: String
        if timelineCategoryOf(cat) == .status {
            var lines: [String] = []
            if let sign = memo.status?.sign { lines.append(sign) }
            if let tsukkomi = memo.status?.tsukkomi { lines.append(tsukkomi) }
            if let nick = memo.status?.nickname { lines.append("\(nick.before) → \(nick.after)") }
            text = WebHTMLParser.unescapeHTMLEntities(lines.joined(separator: "\n"))
        } else {
            text = ""
        }

        let resolvedUser = user?.toUserBo() ?? (fallbackUser?.id == uid ? fallbackUser : nil)
        return TimelineItemBo(
            id: id,
            uid: uid,
            user: resolvedUser,
            cat: cat,
            type: type,
            createdAtMillis: createdAt * 1000,
            text: text,
            targets: targets,
            reactions: (reactions ?? []).map { $0.toReactionBo(currentUserId: currentUserId) },
            replies: replies,
            reactionTarget: resolvedReactionTarget(),
            batch: batch,
            isOwn: currentUserId != nil && uid == currentUserId
        )
    }

    private func resolvedReactionTarget() -> TimelineReactionTarget? {
        if timelineCategoryOf(cat) == .status {
            return .status
        }
        guard !batch,
              let subjects = memo.subject,
              subjects.count == 1,
              let single = subjects.first,
              !single.comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let collectId = single.collectID else {
            return nil
        }
        return .collect(subjectId: single.subject.id, collectId: collectId)
    }
}

private extension P1SlimSubjectDTO {
    func toTimelineTarget() -> TimelineTargetBo {
        let subject = toSubjectBo()
        return TimelineTargetBo(
            title: WebHTMLParser.unescapeHTMLEntities(displayNameOf(name: subject.name, nameCn: subject.nameCn)),
            url: BgmWeb.subjectURL(id: id),
            subject: subject,
            imageURL: subject.imageCommon
        )
    }
}
