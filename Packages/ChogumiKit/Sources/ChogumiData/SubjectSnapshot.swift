import ChogumiModel
import ChogumiNetwork
import Foundation

/// 条目缓存合并字段掩码：仅允许写入来源接口实际承诺的字段。
public enum SubjectField: Sendable, Equatable, Hashable, CaseIterable {
    case type
    case name
    case nameCn
    case summary
    case nsfw
    case date
    case imageLarge
    case imageCommon
    case ratingScore
    case ratingRank
    case ratingTotal
    case collectionTotal
    case eps
    case volumes
    case totalEpisodes
    case collectionCounts
    case metaTags
    case tags
    case platform
    case infobox
    case ratingCounts
}

/// 本地 SQLite `subjects` 表对应的持久化行模型。
public struct SubjectRecord: Sendable, Equatable {
    public let id: Int
    public let type: Int
    public let name: String
    public let nameCn: String
    public let summary: String
    public let nsfw: Bool
    public let date: String?
    public let imageLarge: String?
    public let imageCommon: String?
    public let ratingScore: Double
    public let ratingRank: Int
    public let ratingTotal: Int
    public let collectionTotal: Int
    public let eps: Int?
    public let volumes: Int?
    public let totalEpisodes: Int?
    public let collectionWish: Int
    public let collectionCollect: Int
    public let collectionDoing: Int
    public let collectionOnHold: Int
    public let collectionDropped: Int
    public let metaTagsJson: String
    public let tagsJson: String
    public let updatedAtMillis: Int64
    public let platform: String
    public let infoboxJson: String
    public let touchedAtMillis: Int64
    public let ratingCountsJson: String

    public init(
        id: Int,
        type: Int,
        name: String,
        nameCn: String,
        summary: String = "",
        nsfw: Bool = false,
        date: String? = nil,
        imageLarge: String? = nil,
        imageCommon: String? = nil,
        ratingScore: Double = 0.0,
        ratingRank: Int = 0,
        ratingTotal: Int = 0,
        collectionTotal: Int = 0,
        eps: Int? = nil,
        volumes: Int? = nil,
        totalEpisodes: Int? = nil,
        collectionWish: Int = 0,
        collectionCollect: Int = 0,
        collectionDoing: Int = 0,
        collectionOnHold: Int = 0,
        collectionDropped: Int = 0,
        metaTagsJson: String = "[]",
        tagsJson: String = "[]",
        updatedAtMillis: Int64,
        platform: String = "",
        infoboxJson: String = "[]",
        touchedAtMillis: Int64 = 0,
        ratingCountsJson: String = "[]"
    ) {
        self.id = id
        self.type = type
        self.name = name
        self.nameCn = nameCn
        self.summary = summary
        self.nsfw = nsfw
        self.date = date
        self.imageLarge = imageLarge
        self.imageCommon = imageCommon
        self.ratingScore = ratingScore
        self.ratingRank = ratingRank
        self.ratingTotal = ratingTotal
        self.collectionTotal = collectionTotal
        self.eps = eps
        self.volumes = volumes
        self.totalEpisodes = totalEpisodes
        self.collectionWish = collectionWish
        self.collectionCollect = collectionCollect
        self.collectionDoing = collectionDoing
        self.collectionOnHold = collectionOnHold
        self.collectionDropped = collectionDropped
        self.metaTagsJson = metaTagsJson
        self.tagsJson = tagsJson
        self.updatedAtMillis = updatedAtMillis
        self.platform = platform
        self.infoboxJson = infoboxJson
        self.touchedAtMillis = touchedAtMillis
        self.ratingCountsJson = ratingCountsJson
    }

    public func toBo() -> SubjectBo {
        let metaTags = Self.decodeJSON([String].self, from: metaTagsJson) ?? []
        let tags = Self.decodeJSON([TagBo].self, from: tagsJson) ?? []
        let infobox = Self.decodeJSON([SubjectInfoboxBo].self, from: infoboxJson) ?? []
        let ratingCounts = Self.decodeJSON([Int].self, from: ratingCountsJson) ?? []
        return SubjectBo(
            id: id,
            type: SubjectType.from(type) ?? .unknown,
            name: name,
            nameCn: nameCn,
            summary: summary,
            nsfw: nsfw,
            date: date,
            imageLarge: imageLarge,
            imageCommon: imageCommon,
            ratingScore: ratingScore,
            ratingRank: ratingRank,
            ratingTotal: ratingTotal,
            ratingCounts: ratingCounts,
            collectionTotal: collectionTotal,
            eps: eps,
            volumes: volumes,
            totalEpisodes: totalEpisodes,
            collectionWish: collectionWish,
            collectionCollect: collectionCollect,
            collectionDoing: collectionDoing,
            collectionOnHold: collectionOnHold,
            collectionDropped: collectionDropped,
            metaTags: metaTags,
            tags: tags,
            rawType: type,
            platform: platform,
            infobox: infobox,
            hasFullDetail: updatedAtMillis != 0
        )
    }

    fileprivate static func encodeJSON<T: Encodable>(_ value: T, fallback: String) -> String {
        guard let data = try? bangumiJSONEncoder().encode(value),
              let string = String(data: data, encoding: .utf8) else {
            return fallback
        }
        return string
    }

    fileprivate static func decodeJSON<T: Decodable>(_ type: T.Type, from raw: String) -> T? {
        guard let data = raw.data(using: .utf8) else { return nil }
        return try? bangumiJSONDecoder().decode(type, from: data)
    }
}

public extension SubjectBo {
    func toRecord(updatedAtMillis: Int64, touchedAtMillis: Int64 = 0) -> SubjectRecord {
        SubjectRecord(
            id: id,
            type: rawType,
            name: name,
            nameCn: nameCn,
            summary: summary,
            nsfw: nsfw,
            date: date,
            imageLarge: imageLarge,
            imageCommon: imageCommon,
            ratingScore: ratingScore,
            ratingRank: ratingRank,
            ratingTotal: ratingTotal,
            collectionTotal: collectionTotal,
            eps: eps,
            volumes: volumes,
            totalEpisodes: totalEpisodes,
            collectionWish: collectionWish,
            collectionCollect: collectionCollect,
            collectionDoing: collectionDoing,
            collectionOnHold: collectionOnHold,
            collectionDropped: collectionDropped,
            metaTagsJson: SubjectRecord.encodeJSON(metaTags, fallback: "[]"),
            tagsJson: SubjectRecord.encodeJSON(tags, fallback: "[]"),
            updatedAtMillis: updatedAtMillis,
            platform: platform,
            infoboxJson: SubjectRecord.encodeJSON(infobox, fallback: "[]"),
            touchedAtMillis: touchedAtMillis,
            ratingCountsJson: SubjectRecord.encodeJSON(ratingCounts, fallback: "[]")
        )
    }
}

/// 摘要与详情并发写入时的字段安全合并快照：
/// 搜索与列表摘要（`detail == false`）绝不覆盖已有完整详情的 `summary / tags / infobox` 与 `updatedAtMillis`；
/// `eps / volumes` 由明确承诺总集数与卷数的来源（完整详情、首页 `ProgressSubject`、正值 v0 收藏摘要）经 `fields` 显式更新。
public struct SubjectSnapshot: Sendable, Equatable {
    public static let touchStepMillis: Int64 = 24 * 60 * 60 * 1000

    public let value: SubjectRecord
    public let fields: Set<SubjectField>
    public let detail: Bool

    public init(
        value: SubjectRecord,
        fields: Set<SubjectField> = Set(SubjectField.allCases),
        detail: Bool = false
    ) {
        self.value = value
        self.fields = fields
        self.detail = detail
    }

    public func mergeInto(_ previous: SubjectRecord?) -> SubjectRecord {
        guard let old = previous else {
            return SubjectRecord(
                id: value.id,
                type: value.type,
                name: value.name,
                nameCn: value.nameCn,
                summary: value.summary,
                nsfw: value.nsfw,
                date: value.date,
                imageLarge: value.imageLarge,
                imageCommon: value.imageCommon,
                ratingScore: value.ratingScore,
                ratingRank: value.ratingRank,
                ratingTotal: value.ratingTotal,
                collectionTotal: value.collectionTotal,
                eps: value.eps,
                volumes: value.volumes,
                totalEpisodes: value.totalEpisodes,
                collectionWish: value.collectionWish,
                collectionCollect: value.collectionCollect,
                collectionDoing: value.collectionDoing,
                collectionOnHold: value.collectionOnHold,
                collectionDropped: value.collectionDropped,
                metaTagsJson: value.metaTagsJson,
                tagsJson: value.tagsJson,
                updatedAtMillis: detail ? value.updatedAtMillis : 0,
                platform: value.platform,
                infoboxJson: value.infoboxJson,
                touchedAtMillis: value.updatedAtMillis,
                ratingCountsJson: value.ratingCountsJson
            )
        }

        func has(_ field: SubjectField) -> Bool {
            fields.contains(field)
        }
        func detailField(_ field: SubjectField) -> Bool {
            has(field) && (detail || old.updatedAtMillis == 0)
        }

        let nextTouchedAt = (value.updatedAtMillis - old.touchedAtMillis >= Self.touchStepMillis)
            ? value.updatedAtMillis
            : old.touchedAtMillis

        return SubjectRecord(
            id: old.id,
            type: has(.type) ? value.type : old.type,
            name: has(.name) ? value.name : old.name,
            nameCn: has(.nameCn) ? value.nameCn : old.nameCn,
            summary: detailField(.summary) ? value.summary : old.summary,
            nsfw: has(.nsfw) ? value.nsfw : old.nsfw,
            date: has(.date) ? value.date : old.date,
            imageLarge: has(.imageLarge) ? value.imageLarge : old.imageLarge,
            imageCommon: has(.imageCommon) ? value.imageCommon : old.imageCommon,
            ratingScore: has(.ratingScore) ? value.ratingScore : old.ratingScore,
            ratingRank: has(.ratingRank) ? value.ratingRank : old.ratingRank,
            ratingTotal: has(.ratingTotal) ? value.ratingTotal : old.ratingTotal,
            collectionTotal: has(.collectionTotal) ? value.collectionTotal : old.collectionTotal,
            eps: has(.eps) ? value.eps : old.eps,
            volumes: has(.volumes) ? value.volumes : old.volumes,
            totalEpisodes: has(.totalEpisodes) ? value.totalEpisodes : old.totalEpisodes,
            collectionWish: has(.collectionCounts) ? value.collectionWish : old.collectionWish,
            collectionCollect: has(.collectionCounts) ? value.collectionCollect : old.collectionCollect,
            collectionDoing: has(.collectionCounts) ? value.collectionDoing : old.collectionDoing,
            collectionOnHold: has(.collectionCounts) ? value.collectionOnHold : old.collectionOnHold,
            collectionDropped: has(.collectionCounts) ? value.collectionDropped : old.collectionDropped,
            metaTagsJson: has(.metaTags) ? value.metaTagsJson : old.metaTagsJson,
            tagsJson: detailField(.tags) ? value.tagsJson : old.tagsJson,
            updatedAtMillis: detail ? value.updatedAtMillis : old.updatedAtMillis,
            platform: has(.platform) ? value.platform : old.platform,
            infoboxJson: detailField(.infobox) ? value.infoboxJson : old.infoboxJson,
            touchedAtMillis: nextTouchedAt,
            ratingCountsJson: has(.ratingCounts) ? value.ratingCountsJson : old.ratingCountsJson
        )
    }
}

// MARK: - 网络 DTO → 领域模型与合并快照映射

public extension P1SlimSubjectDTO {
    func toSubjectBo() -> SubjectBo {
        SubjectBo(
            id: id,
            type: SubjectType.from(type) ?? .unknown,
            name: name,
            nameCn: nameCN,
            nsfw: nsfw,
            imageLarge: images?.large,
            imageCommon: images?.common,
            ratingScore: rating.score,
            ratingRank: rating.rank,
            ratingTotal: rating.total,
            metaTags: metaTags,
            rawType: type,
            hasFullDetail: false
        )
    }

    func toSnapshot(updatedAtMillis: Int64) -> SubjectSnapshot {
        var fields: Set<SubjectField> = [
            .type, .name, .nameCn, .ratingScore, .ratingRank, .ratingTotal, .nsfw, .metaTags,
        ]
        if images != nil {
            fields.insert(.imageLarge)
            fields.insert(.imageCommon)
        }
        return SubjectSnapshot(
            value: toSubjectBo().toRecord(updatedAtMillis: updatedAtMillis),
            fields: fields,
            detail: false
        )
    }
}

public extension V0SubjectDTO {
    func toSubjectBo() -> SubjectBo {
        let ratingCounts: [Int] = rating.count.isEmpty
            ? []
            : (1...10).map { rating.count[String($0)] ?? 0 }
        let collectionTotal = collection.wish + collection.collect + collection.doing
            + collection.onHold + collection.dropped
        let infoboxItems: [SubjectInfoboxBo] = (infobox ?? []).compactMap { item in
            let key = item.key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { return nil }
            let rawValues: [String]
            switch item.value {
            case .text(let text):
                rawValues = [text]
            case .list(let entries):
                rawValues = entries.compactMap { infoboxValueText(subKey: $0.k, value: $0.v) }
            }
            let values = rawValues
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            return values.isEmpty ? nil : SubjectInfoboxBo(key: key, values: values)
        }

        return SubjectBo(
            id: id,
            type: SubjectType.from(type) ?? .unknown,
            name: name,
            nameCn: nameCn,
            summary: summary,
            nsfw: nsfw,
            date: date,
            imageLarge: images.large,
            imageCommon: images.common,
            ratingScore: rating.score,
            ratingRank: rating.rank,
            ratingTotal: rating.total,
            ratingCounts: ratingCounts,
            collectionTotal: collectionTotal,
            eps: eps,
            volumes: volumes,
            totalEpisodes: totalEpisodes,
            collectionWish: collection.wish,
            collectionCollect: collection.collect,
            collectionDoing: collection.doing,
            collectionOnHold: collection.onHold,
            collectionDropped: collection.dropped,
            metaTags: metaTags,
            tags: tags.map { TagBo(name: $0.name, count: $0.count) },
            rawType: type,
            platform: platform,
            infobox: infoboxItems,
            hasFullDetail: true
        )
    }

    func toSnapshot(updatedAtMillis: Int64, detail: Bool = true) -> SubjectSnapshot {
        var fields = Set(SubjectField.allCases)
        if date == nil {
            fields.remove(.date)
        }
        return SubjectSnapshot(
            value: toSubjectBo().toRecord(updatedAtMillis: updatedAtMillis),
            fields: fields,
            detail: detail
        )
    }
}

public extension P1PersonImagesDTO {
    func toRelatedImagesBo() -> RelatedImagesBo {
        RelatedImagesBo(large: large, common: nil, medium: medium, small: small, grid: grid)
    }
}

public extension P1SlimCharacterDTO {
    func toBo() -> RelatedCharacterBo {
        RelatedCharacterBo(
            id: id,
            name: displayNameOf(name: name, nameCn: nameCN),
            summary: info,
            type: role,
            role: nil,
            images: images?.toRelatedImagesBo(),
            nameCn: ""
        )
    }
}

public extension P1SlimPersonDTO {
    func toBo() -> RelatedPersonBo {
        RelatedPersonBo(
            id: id,
            name: displayNameOf(name: name, nameCn: nameCN),
            type: type,
            images: images?.toRelatedImagesBo(),
            relation: ""
        )
    }
}

public extension V0SlimSubjectDTO {
    func toSubjectBo() -> SubjectBo {
        SubjectBo(
            id: id,
            type: SubjectType.from(type) ?? .unknown,
            name: name,
            nameCn: nameCn,
            summary: shortSummary,
            nsfw: false,
            date: date,
            imageLarge: images?.large,
            imageCommon: images?.common,
            ratingScore: score,
            ratingRank: rank,
            collectionTotal: collectionTotal,
            eps: eps > 0 ? eps : nil,
            volumes: volumes > 0 ? volumes : nil,
            tags: tags.map { TagBo(name: $0.name, count: $0.count) },
            rawType: type,
            hasFullDetail: false
        )
    }

    func toSnapshot(updatedAtMillis: Int64) -> SubjectSnapshot {
        var fields: Set<SubjectField> = [
            .type, .name, .nameCn, .summary, .imageLarge, .imageCommon,
            .ratingScore, .ratingRank, .collectionTotal, .tags,
        ]
        if eps > 0 {
            fields.insert(.eps)
        }
        if volumes > 0 {
            fields.insert(.volumes)
        }
        if date != nil {
            fields.insert(.date)
        }
        return SubjectSnapshot(
            value: toSubjectBo().toRecord(updatedAtMillis: updatedAtMillis),
            fields: fields,
            detail: false
        )
    }
}

/// 解析 RFC3339 / ISO8601 时间戳文本（如 v0 收藏的 `updated_at`）为 epoch 毫秒；非法时返回 0。
public func parseISOTimestampMillis(_ text: String) -> Int64 {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return 0 }
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = fractional.date(from: trimmed) {
        return Int64((date.timeIntervalSince1970 * 1000.0).rounded())
    }
    let plain = ISO8601DateFormatter()
    plain.formatOptions = [.withInternetDateTime]
    if let date = plain.date(from: trimmed) {
        return Int64((date.timeIntervalSince1970 * 1000.0).rounded())
    }
    return 0
}

public extension V0UserCollectionDTO {
    func toDomain(subjectBo: SubjectBo? = nil) -> UserCollectionBo {
        UserCollectionBo(
            subjectId: subjectId,
            subjectType: SubjectType.from(subjectType) ?? .unknown,
            type: CollectionType.from(type) ?? .unknown,
            rate: rate,
            tags: tags,
            epStatus: epStatus,
            volStatus: volStatus,
            comment: comment,
            isPrivate: isPrivate,
            updatedAtMillis: parseISOTimestampMillis(updatedAt),
            subject: subjectBo,
            rawSubjectType: subjectType,
            rawType: type
        )
    }
}

/// 在合并摘要及统计之前，按作品 ID 保留服务端第一次返回的收藏行。
func uniquePublicCollectionRows(_ rows: [V0UserCollectionDTO]) -> [V0UserCollectionDTO] {
    var seen = Set<Int>()
    return rows.filter { seen.insert($0.subjectId).inserted }
}

/// 复用本次合并得到的作品摘要，缺少公共缓存时用响应携带的摘要。
func projectPublicCollections(_ rows: [V0UserCollectionDTO], mergedRecords: [SubjectRecord]) -> [UserCollectionBo] {
    let records = Dictionary(mergedRecords.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
    return rows.map { row in
        row.toDomain(subjectBo: records[row.subjectId]?.toBo() ?? row.subject?.toSubjectBo())
    }
}
