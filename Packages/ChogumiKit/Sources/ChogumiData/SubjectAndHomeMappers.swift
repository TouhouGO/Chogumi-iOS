import ChogumiModel
import ChogumiNetwork
import Foundation

// MARK: - 通用 p1 / v0 领域映射

public extension P1SubjectImagesDTO {
    func toRelatedImagesBo() -> RelatedImagesBo {
        RelatedImagesBo(large: large, common: common, medium: medium, small: small, grid: grid)
    }
}

public extension V0PersonImagesDTO {
    func toRelatedImagesBo() -> RelatedImagesBo {
        RelatedImagesBo(large: large, common: nil, medium: medium, small: small, grid: grid)
    }
}

public extension P1UserDTO {
    func toUserBo() -> UserBo {
        UserBo(
            id: id,
            username: username,
            nickname: WebHTMLParser.unescapeHTMLEntities(nickname),
            avatarLarge: avatar.large,
            avatarMedium: avatar.medium,
            avatarSmall: avatar.small,
            sign: WebHTMLParser.unescapeHTMLEntities(sign),
            joinedAtMillis: joinedAt * 1000
        )
    }
}

public extension P1EpisodeDTO {
    func toEpisodeBo() -> EpisodeBo {
        EpisodeBo(
            id: id,
            subjectId: subjectID,
            type: type,
            name: WebHTMLParser.unescapeHTMLEntities(name),
            nameCn: WebHTMLParser.unescapeHTMLEntities(nameCN),
            sort: sort,
            airdate: airdate,
            comment: comment,
            desc: desc,
            disc: disc,
            duration: duration
        )
    }
}

public extension P1SlimSubjectDTO {
    func toTopicSubjectBo() -> TopicSubjectBo {
        TopicSubjectBo(
            id: id,
            type: SubjectType.from(type) ?? .unknown,
            name: name,
            nameCn: nameCN,
            cover: images?.toRelatedImagesBo().posterURL
        )
    }
}

// MARK: - 条目关联、角色、制作人员与评分拆分映射

public extension P1SubjectRelationDTO {
    func toBo() -> SubjectRelationBo {
        SubjectRelationBo(
            id: subject.id,
            type: SubjectType.from(subject.type) ?? .unknown,
            name: subject.name,
            nameCn: subject.nameCN,
            images: subject.images?.toRelatedImagesBo(),
            relationId: relation.id,
            order: order,
            nsfw: subject.nsfw,
            score: subject.rating.score
        )
    }
}

public extension P1SubjectCharacterDTO {
    func toBo() -> RelatedCharacterBo {
        let base = character.toBo()
        return RelatedCharacterBo(
            id: base.id,
            name: base.name,
            summary: base.summary,
            type: base.type,
            role: CastRole.from(type),
            images: base.images,
            actors: casts.map { $0.person.toBo() },
            nameCn: base.nameCn
        )
    }
}

public extension V0RelatedPersonDTO {
    func toDomain() -> RelatedPersonBo {
        RelatedPersonBo(
            id: id,
            name: name,
            type: type,
            images: images?.toRelatedImagesBo(),
            relation: relation
        )
    }
}

private let byCollectionChartKey = "interest_type"
private let byAirPhaseChartKey = "airdate"
private let byTotalCollectsChartKey = "total_collects"
private let byRegdateChartKey = "regdate"

/// 网页「透视」页图表集合 -> `SubjectRatingSplit`；未知组编号静默丢弃。
public func ratingSplitOf(_ charts: [String: StatsChartSet]) -> SubjectRatingSplit {
    let validChoices = Set(CollectionType.choices)
    let validTotalCollects = Set(totalCollectGroups)
    let validRegdate = Set(regdateGroups)
    let phases = AirPhase.allCases

    return SubjectRatingSplit(
        byCollection: mapChartGroups(charts[byCollectionChartKey]) { value in
            guard let type = CollectionType.from(value), validChoices.contains(type) else { return nil }
            return type
        },
        byAirPhase: mapChartGroups(charts[byAirPhaseChartKey]) { value in
            let index = value - 1
            guard phases.indices.contains(index) else { return nil }
            return phases[index]
        },
        byTotalCollects: mapChartGroups(charts[byTotalCollectsChartKey]) { value in
            validTotalCollects.contains(value) ? value : nil
        },
        byRegdate: mapChartGroups(charts[byRegdateChartKey]) { value in
            validRegdate.contains(value) ? value : nil
        }
    )
}

private func mapChartGroups<Key: Hashable>(
    _ chart: StatsChartSet?,
    keyOf: (Int) -> Key?
) -> [Key: [Int]] {
    guard let chart else { return [:] }
    var mapped: [Key: [Int]] = [:]
    for (rawGroup, counts) in chart.counts {
        guard let intGroup = Int(rawGroup), let key = keyOf(intGroup) else { continue }
        mapped[key] = counts
    }
    return mapped
}

// MARK: - 评论楼层与条目社区映射

private let normalAndFoldedRawStates: Set<Int> = [0, 3, 4, 8]

private func sanitizeCommentContent(rawContent: String, state: CommentState, rawState: Int) -> String {
    // DELETED 状态严禁泄露被删原始内容。
    if state == .deleted {
        return ""
    }
    let decoded = WebHTMLParser.unescapeHTMLEntities(rawContent)
    if decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !normalAndFoldedRawStates.contains(rawState) {
        return ""
    }
    return decoded
}

public extension P1ReactionDTO {
    func toReactionBo(currentUserId: Int? = nil) -> CommentReactionBo {
        var seen = Set<Int>()
        var uniqueUsers: [P1SimpleUserDTO] = []
        for user in users where seen.insert(user.id).inserted {
            uniqueUsers.append(user)
        }
        let selected = currentUserId.map { uid in uniqueUsers.contains { $0.id == uid } } ?? false
        let others = uniqueUsers
            .filter { $0.id != currentUserId }
            .map {
                ReactionUserBo(
                    id: $0.id,
                    username: $0.username,
                    nickname: WebHTMLParser.unescapeHTMLEntities($0.nickname)
                )
            }
        return CommentReactionBo(value: value, others: others, selected: selected)
    }
}

private func buildCommentItem(
    id: Int,
    mainId: Int,
    relatedId: Int,
    creatorId: Int,
    user: P1UserDTO?,
    content: String,
    createdAtSeconds: Int64,
    rawState: Int,
    reactions: [P1ReactionDTO]?,
    currentUserId: Int?,
    collection: CommentCollectionBo? = nil
) -> CommentItemBo {
    let state = commentState(from: rawState)
    return CommentItemBo(
        id: id,
        mainId: mainId,
        relatedId: relatedId,
        creatorId: creatorId,
        creatorNickname: user.map { WebHTMLParser.unescapeHTMLEntities($0.nickname) } ?? "",
        creatorUsername: user?.username ?? "",
        creatorAvatar: user.flatMap { userAvatarURL(large: $0.avatar.large, medium: $0.avatar.medium, small: $0.avatar.small) },
        content: sanitizeCommentContent(rawContent: content, state: state, rawState: rawState),
        createdAtMillis: createdAtSeconds * 1000,
        state: state,
        reactions: (reactions ?? []).map { $0.toReactionBo(currentUserId: currentUserId) },
        creatorSign: user.map { WebHTMLParser.unescapeHTMLEntities($0.sign) } ?? "",
        collection: collection,
        isOwn: currentUserId != nil && creatorId == currentUserId
    )
}

public extension P1CommentBaseDTO {
    func toCommentItemBo(currentUserId: Int? = nil) -> CommentItemBo {
        buildCommentItem(
            id: Int(id),
            mainId: Int(mainID),
            relatedId: Int(relatedID),
            creatorId: creatorID,
            user: user,
            content: content,
            createdAtSeconds: createdAt,
            rawState: state,
            reactions: reactions,
            currentUserId: currentUserId
        )
    }
}

public extension P1CommentDTO {
    func toCommentItemBo(currentUserId: Int? = nil) -> CommentItemBo {
        buildCommentItem(
            id: Int(id),
            mainId: Int(mainID),
            relatedId: Int(relatedID),
            creatorId: creatorID,
            user: user,
            content: content,
            createdAtSeconds: createdAt,
            rawState: state,
            reactions: reactions,
            currentUserId: currentUserId
        )
    }

    func toCommentThreadBo(currentUserId: Int? = nil) -> CommentThreadBo {
        CommentThreadBo(
            anchor: toCommentItemBo(currentUserId: currentUserId),
            replies: replies.map { $0.toCommentItemBo(currentUserId: currentUserId) }
        )
    }
}

public extension P1SubjectInterestCommentDTO {
    func toCommentThreadBo(subjectId: Int, currentUserId: Int? = nil) -> CommentThreadBo {
        CommentThreadBo(
            anchor: buildCommentItem(
                id: id,
                mainId: subjectId,
                relatedId: 0,
                creatorId: user.id,
                user: user,
                content: comment,
                createdAtSeconds: updatedAt,
                rawState: 0,
                reactions: reactions,
                currentUserId: currentUserId,
                collection: CommentCollectionBo(type: CollectionType.from(type) ?? .unknown, rate: rate)
            )
        )
    }
}

public extension P1TopicDTO {
    func toBo() -> SubjectTopicBo {
        SubjectTopicBo(
            id: id,
            title: WebHTMLParser.unescapeHTMLEntities(title),
            creator: creator?.toUserBo(),
            replyCount: replyCount,
            createdAtMillis: createdAt * 1000,
            updatedAtMillis: updatedAt * 1000
        )
    }
}

public extension P1SlimBlogEntryDTO {
    func toBo() -> SlimBlogBo {
        SlimBlogBo(
            id: id,
            title: WebHTMLParser.unescapeHTMLEntities(title),
            summary: WebHTMLParser.unescapeHTMLEntities(summary),
            replies: replies,
            createdAtMillis: createdAt * 1000,
            author: user?.toUserBo()
        )
    }
}

public extension P1SubjectReviewDTO {
    func toBo() -> SlimBlogBo {
        let base = entry.toBo()
        return SlimBlogBo(
            id: base.id,
            title: base.title,
            summary: base.summary,
            replies: base.replies,
            createdAtMillis: base.createdAtMillis,
            author: user.toUserBo()
        )
    }
}

public extension P1SlimIndexDTO {
    func toBo() -> IndexBo {
        IndexBo(
            id: id,
            title: WebHTMLParser.unescapeHTMLEntities(title),
            total: total,
            creator: user?.toUserBo(),
            createdAtMillis: createdAt * 1000,
            isPrivate: isPrivate
        )
    }
}

public extension P1SubjectCollectDTO {
    func toBo() -> SubjectCollectorBo {
        SubjectCollectorBo(
            user: user.toUserBo(),
            type: CollectionType.from(interest.type) ?? .unknown,
            rate: interest.rate,
            updatedAtMillis: interest.updatedAt * 1000
        )
    }
}

// MARK: - 首页进度映射

public extension P1ProgressSubjectDTO {
    func toSlim() -> P1SlimSubjectDTO {
        P1SlimSubjectDTO(
            id: id,
            name: name,
            nameCN: nameCN,
            type: type,
            images: images,
            info: info,
            metaTags: metaTags,
            rating: rating,
            locked: locked,
            nsfw: nsfw,
            interest: nil
        )
    }

    func toBo() -> SubjectBo {
        let trimmedAirDate = airDate.trimmingCharacters(in: .whitespacesAndNewlines)
        return SubjectBo(
            id: id,
            type: SubjectType.from(type) ?? .unknown,
            name: name,
            nameCn: nameCN,
            summary: info,
            nsfw: nsfw,
            date: trimmedAirDate.isEmpty ? nil : trimmedAirDate,
            imageLarge: images?.large,
            imageCommon: images?.common,
            ratingScore: rating.score,
            ratingRank: rating.rank,
            ratingTotal: rating.total,
            eps: eps,
            volumes: volumes,
            metaTags: metaTags,
            rawType: type,
            hasFullDetail: false
        )
    }

    /// `ProgressSubject` 承诺总集数、总卷数、`info` 摘要行与非空 `airDate`，
    /// 合并快照保留 `.eps` / `.volumes`、非空 `.summary`（不覆写已缓存的完整详情正文）与非空 `.date`。
    func toProgressSnapshot(updatedAtMillis: Int64) -> SubjectSnapshot {
        let base = toSlim().toSnapshot(updatedAtMillis: updatedAtMillis)
        let trimmedAirDate = airDate.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedDate = trimmedAirDate.isEmpty ? nil : trimmedAirDate
        let record = SubjectRecord(
            id: base.value.id,
            type: base.value.type,
            name: base.value.name,
            nameCn: base.value.nameCn,
            summary: info,
            nsfw: base.value.nsfw,
            date: normalizedDate,
            imageLarge: base.value.imageLarge,
            imageCommon: base.value.imageCommon,
            ratingScore: base.value.ratingScore,
            ratingRank: base.value.ratingRank,
            ratingTotal: base.value.ratingTotal,
            collectionTotal: base.value.collectionTotal,
            eps: eps,
            volumes: volumes,
            totalEpisodes: base.value.totalEpisodes,
            collectionWish: base.value.collectionWish,
            collectionCollect: base.value.collectionCollect,
            collectionDoing: base.value.collectionDoing,
            collectionOnHold: base.value.collectionOnHold,
            collectionDropped: base.value.collectionDropped,
            metaTagsJson: base.value.metaTagsJson,
            tagsJson: base.value.tagsJson,
            updatedAtMillis: base.value.updatedAtMillis,
            platform: base.value.platform,
            infoboxJson: base.value.infoboxJson,
            touchedAtMillis: base.value.touchedAtMillis,
            ratingCountsJson: base.value.ratingCountsJson
        )
        var fields = base.fields
        fields.insert(.eps)
        fields.insert(.volumes)
        if !info.isEmpty {
            fields.insert(.summary)
        }
        if normalizedDate != nil {
            fields.insert(.date)
        }
        return SubjectSnapshot(value: record, fields: fields, detail: false)
    }
}

public extension P1ProgressItemDTO {
    func toBo() -> HomeProgressItemBo {
        HomeProgressItemBo(
            subject: subject.toBo(),
            eps: eps.map { $0.toEpisodeBo() },
            updatedAtMillis: interest.updatedAt * 1000
        )
    }
}
