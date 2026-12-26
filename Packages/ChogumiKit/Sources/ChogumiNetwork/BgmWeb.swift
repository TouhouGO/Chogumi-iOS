import ChogumiModel
import Foundation

/// bgm.tv 网页端路径与直达资源地址拼装的唯一入口（归属网络层，避免领域模型感知网页路由）。
public enum BgmWeb {
    public static func encodePathSegment(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#&%+")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    public static func subjectPath(id: Int) -> String {
        "/subject/\(id)"
    }

    public static func subjectURL(id: Int) -> String {
        "\(BangumiSite.webBaseURL.absoluteString)\(subjectPath(id: id))"
    }

    public static func subjectUncollectPath(id: Int, formhash: String) -> String {
        "\(subjectPath(id: id))/remove?gh=\(formhash)"
    }

    /// 作品「透视」统计页地址（`/subject/{id}/stats`）。
    public static func subjectStatsURL(id: Int) -> URL {
        BangumiSite.webBaseURL.appending(path: "\(subjectPath(id: id))/stats")
    }

    public static func userURL(userKey: String) -> String {
        "\(BangumiSite.webBaseURL.absoluteString)/user/\(encodePathSegment(userKey))"
    }

    /// 用户时间线网页地址（网页分页从 1 起）。
    public static func userTimelineURL(userKey: String, page: Int) -> URL {
        let suffix = page > 1 ? "?page=\(page)" : ""
        return URL(string: "\(userURL(userKey: userKey))/timeline\(suffix)")!
    }

    /// 站点首页地址（`https://bgm.tv`）。
    public static var homeURL: URL {
        BangumiSite.webBaseURL
    }

    public static var accountSettingsURL: URL {
        BangumiSite.webBaseURL.appending(path: "/settings")
    }

    /// 全部小组目录网页地址（`/group/all`）。
    public static var allGroupsURL: URL {
        URL(string: "\(BangumiSite.webBaseURL.absoluteString)/group/all")!
    }

    /// 每日放送网页地址（`/calendar`）。
    public static var calendarURL: URL {
        URL(string: "\(BangumiSite.webBaseURL.absoluteString)/calendar")!
    }

    /// 社区通知中心网页地址（`/notify`）。
    public static var notificationsURL: URL {
        URL(string: "\(BangumiSite.webBaseURL.absoluteString)/notify")!
    }

    public static func groupURL(name: String) -> String {
        "\(BangumiSite.webBaseURL.absoluteString)/group/\(encodePathSegment(name))"
    }

    public static func episodeURL(id: Int) -> String {
        "\(BangumiSite.webBaseURL.absoluteString)/ep/\(id)"
    }

    public static func blogURL(id: Int) -> String {
        "\(BangumiSite.webBaseURL.absoluteString)/blog/\(id)"
    }

    public static func indexURL(id: Int) -> String {
        "\(BangumiSite.webBaseURL.absoluteString)/index/\(id)"
    }

    /// 社区组件介绍页地址（`/dev/app/{id}`，如贴贴投票组件 `3792`）。
    public static func devAppURL(id: Int) -> String {
        "\(BangumiSite.webBaseURL.absoluteString)/dev/app/\(id)"
    }

    public static func monoURL(type: MonoType, id: Int) -> String {
        let segment = type == .character ? "character" : "person"
        return "\(BangumiSite.webBaseURL.absoluteString)/\(segment)/\(id)"
    }

    public static func topicURL(type: TopicType, id: Int) -> String {
        let parent = type == .subject ? "subject" : "group"
        return "\(BangumiSite.webBaseURL.absoluteString)/\(parent)/topic/\(id)"
    }

    public static func floorURL(page: String, postId: Int) -> String {
        postId > 0 ? "\(page)#post_\(postId)" : page
    }

    public static func floorURL(surface: CommentSurface, postId: Int, isPost: Bool) -> String? {
        let page: String
        switch surface {
        case .topic(let type, let topicId):
            page = topicURL(type: type, id: topicId)
        case .episode(let episodeId):
            page = episodeURL(id: episodeId)
        case .blog(let blogId):
            page = blogURL(id: blogId)
        case .index(let indexId):
            page = indexURL(id: indexId)
        case .mono(let type, let id):
            page = monoURL(type: type, id: id)
        case .subjectComments, .timeline:
            return nil
        }
        return floorURL(page: page, postId: isPost ? 0 : postId)
    }

    /// 对象评论区所在网页（目录留言在 `/index/{id}/comments`，其余在对象自身页面）。
    public static func commentsPageURL(for box: CommentBox) -> URL {
        let raw: String = switch box {
        case .episode(let episodeId): episodeURL(id: episodeId)
        case .blog(let blogId): blogURL(id: blogId)
        case .index(let indexId): "\(indexURL(id: indexId))/comments"
        case .mono(let type, let id): monoURL(type: type, id: id)
        }
        return URL(string: raw)!
    }

    /// 取消收藏角色/人物的网页操作路径（`/{character|person}/{id}/erase_collect?gh={formhash}`）。
    public static func monoUncollectPath(type: MonoType, id: Int, formhash: String) -> String {
        let segment = type == .character ? "character" : "person"
        return "/\(segment)/\(id)/erase_collect?gh=\(formhash)"
    }

    /// 取消收藏目录的网页操作路径（`/index/{id}/erase_collect?gh={formhash}`）。
    public static func indexUncollectPath(id: Int, formhash: String) -> String {
        "/index/\(id)/erase_collect?gh=\(formhash)"
    }

    public static var dollarsURL: URL { BangumiSite.webBaseURL.appending(path: "dollars") }

    public static func dollarsUpdatesURL(since: Int64) -> URL {
        dollarsURL.appending(queryItems: [URLQueryItem(name: "since_id", value: String(since))])
    }

    public static var dollarsPostURL: URL {
        dollarsURL.appending(queryItems: [URLQueryItem(name: "ajax", value: "1")])
    }

    public static func dollarsAvatar(_ path: String) -> String? {
        let key = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        if key.hasPrefix("/user/") { return imageSiteOrigin + "/pic" + key }
        if let url = normalizeMediaURL(key) {
            return url.hasPrefix(imageSiteOrigin + "/pic/user/") ? url : nil
        }
        return "\(imageSiteOrigin)/pic/user/m/\(key)"
    }

    public static func pmInboxURL(page: Int) -> URL {
        URL(string: "\(BangumiSite.webBaseURL.absoluteString)/pm/inbox.chii?page=\(page)")!
    }

    public static func pmConversationURL(id: Int) -> URL {
        URL(string: "\(BangumiSite.webBaseURL.absoluteString)/pm/conversation/\(id).chii")!
    }

    public static func pmComposeURL(userId: Int) -> URL {
        URL(string: "\(BangumiSite.webBaseURL.absoluteString)/pm/compose/\(userId).chii")!
    }

    /// 无预设数字 UID 收件人时的通用写短信页地址（`/pm/compose.chii`）。
    public static var pmComposeURL: URL {
        URL(string: "\(BangumiSite.webBaseURL.absoluteString)/pm/compose.chii")!
    }

    public static var pmCreateURL: URL {
        URL(string: "\(BangumiSite.webBaseURL.absoluteString)/pm/create.chii")!
    }

    public static func pmErasePath(messageId: Int, formhash: String) -> String {
        "/pm/erase/\(messageId).chii?gh=\(formhash)"
    }

    public static var webNotifyURL: URL {
        URL(string: "\(BangumiSite.webBaseURL.absoluteString)/json/notify")!
    }

    /// 社区通知对应的网页跳转地址（含楼层锚点）；无对应页面或未知类型返回 `nil`。
    public static func noticeURL(for notice: NoticeBo) -> String? {
        let main = notice.mainId
        let page: String
        switch noticeKindOf(notice.type).place {
        case .groupTopic:
            page = topicURL(type: .group, id: main)
        case .subjectTopic:
            page = topicURL(type: .subject, id: main)
        case .blog:
            page = blogURL(id: main)
        case .character:
            page = monoURL(type: .character, id: main)
        case .person:
            page = monoURL(type: .person, id: main)
        case .episode:
            page = episodeURL(id: main)
        case .index:
            page = indexURL(id: main)
        case .sender:
            guard let key = userKeyOrNull(username: notice.sender.username, uid: notice.sender.id) else {
                return nil
            }
            return userURL(userKey: key)
        case .none:
            return nil
        }
        return main > 0 ? floorURL(page: page, postId: notice.relatedId) : nil
    }

    /// 网页解除好友操作路径（`/disconnect/{userId}?gh={formhash}`）。
    public static func unfriendPath(userId: Int, formhash: String) -> String {
        "/disconnect/\(userId)?gh=\(formhash)"
    }

    /// 仅凭用户名拼装的 v0 大图头像直链（贴贴名单只给 id/username/nickname 时使用）。
    public static func userAvatarURL(username: String) -> URL? {
        let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let encoded = encodePathSegment(trimmed)
        return URL(string: "\(BangumiSite.apiV0BaseURL.absoluteString)/v0/users/\(encoded)/avatar?type=large")
    }

    // MARK: - 反向路由解析、BBCode 图片与表情/封面图床归一

    private static let inAppHosts: Set<String> = [
        "bgm.tv", "www.bgm.tv", "m.bgm.tv", "next.bgm.tv",
        "bangumi.tv", "www.bangumi.tv",
        "chii.in",
    ]
    private static let groupSitePages: Set<String> = [
        "category", "discover", "my", "my_topic", "my_reply", "search", "topic",
    ]
    private static let siteImageHosts: Set<String> = [
        "lain.bgm.tv", "bgm.tv", "www.bgm.tv", "bangumi.tv", "www.bangumi.tv",
    ]
    private static let photoPrefix = "https://lain.bgm.tv/pic/photo/l/"
    private static let imageSiteOrigin = "https://lain.bgm.tv"
    private static let smileyPrefix = "https://lain.bgm.tv/img/smiles/"
    private static let coverSteps: [Int] = [100, 200, 400, 800]
    private static let postAnchorPrefix = "post_"
    private static let defaultAvatarPathSuffixes: [String] = [
        "/pic/user/l/icon.jpg",
        "/pic/user/m/icon.jpg",
        "/pic/user/s/icon.jpg",
        "/pic/user/c/icon.jpg",
        "/pic/user/icon.jpg",
        "/img/no_icon_subject.png",
    ]

    /// 将 bgm.tv 系链接解析为 App 内强类型路由；非站内链接或未支持的页面返回 `nil`（交由浏览器打开）。
    public static func parseInAppRoute(_ url: String) -> InAppRoute? {
        let text = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let path: String
        if text.hasPrefix("https://") || text.hasPrefix("http://") || text.hasPrefix("//") {
            guard let marker = text.range(of: "//") else { return nil }
            let rest = text[marker.upperBound...]
            guard let slash = rest.firstIndex(of: "/") else { return nil }
            let host = String(rest[..<slash]).lowercased()
            guard inAppHosts.contains(host) else { return nil }
            path = String(rest[slash...])
        } else if text.hasPrefix("/") {
            path = text
        } else {
            return nil
        }

        let beforeHash = path.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? Substring(path)
        let beforeQuery = beforeHash.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first ?? beforeHash
        let segments = beforeQuery.split(separator: "/").map(String.init)

        let focusPostId: Int?
        if let hashIndex = path.firstIndex(of: "#") {
            let fragment = String(path[path.index(after: hashIndex)...])
            if fragment.hasPrefix(postAnchorPrefix),
               let parsed = Int(fragment.dropFirst(postAnchorPrefix.count)),
               parsed > 0 {
                focusPostId = parsed
            } else {
                focusPostId = nil
            }
        } else {
            focusPostId = nil
        }

        if segments.count == 3, segments[1] == "topic" {
            let type: TopicType?
            switch segments[0] {
            case "subject": type = .subject
            case "group": type = .group
            default: type = nil
            }
            if let type, let id = Int(segments[2]), id > 0 {
                return .topic(type: type, id: id, focusPostId: focusPostId)
            }
            return nil
        }

        if segments.count == 3, segments[0] == "pm", segments[1] == "conversation" {
            let rawId = segments[2].hasSuffix(".chii") ? String(segments[2].dropLast(5)) : segments[2]
            if let id = Int(rawId), id > 0 {
                return .pmConversation(id: id)
            }
            return nil
        }

        if segments.count == 1 {
            return segments[0] == "calendar" ? .calendar : nil
        }

        guard segments.count == 2 else { return nil }
        switch segments[0] {
        case "user":
            return isSafeSlug(segments[1]) ? .user(userKey: segments[1]) : nil
        case "group":
            if segments[1] == "all" {
                return .allGroups
            }
            if groupSitePages.contains(segments[1]) {
                return nil
            }
            return isSafeSlug(segments[1]) ? .group(name: segments[1]) : nil
        case "character":
            guard let id = Int(segments[1]), id > 0 else { return nil }
            return .mono(type: .character, id: id)
        case "person":
            guard let id = Int(segments[1]), id > 0 else { return nil }
            return .mono(type: .person, id: id)
        case "subject":
            guard let id = Int(segments[1]), id > 0 else { return nil }
            return .subject(id: id)
        case "ep":
            guard let id = Int(segments[1]), id > 0 else { return nil }
            return .episode(id: id, focusPostId: focusPostId)
        case "index":
            guard let id = Int(segments[1]), id > 0 else { return nil }
            return .index(id: id)
        case "blog":
            guard let id = Int(segments[1]), id > 0 else { return nil }
            return .blog(id: id, focusPostId: focusPostId)
        default:
            return nil
        }
    }

    /// 从粘贴的自由文本中提取第一个可收录进目录的站内链接。
    public static func parseIndexLink(_ text: String) -> IndexLink? {
        for part in text.split(whereSeparator: \.isWhitespace) {
            let raw = String(part)
            if let route = parseInAppRoute(raw), let target = indexTargetOf(route) {
                return IndexLink(url: raw, target: target)
            }
        }
        return nil
    }

    /// 归一站点媒体地址（补全协议相对 `//` 与站点相对路径 `/pic/...`，将 bgm.tv 系 `http://` 升级为 `https://`）；空白或无协议相对字符串返回 `nil`。
    public static func normalizeMediaURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("//") {
            return "https:\(trimmed)"
        }
        if trimmed.hasPrefix("https://") {
            return trimmed
        }
        if trimmed.hasPrefix("http://") {
            let rest = trimmed.dropFirst("http://".count)
            let hostPart = rest.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            let host = hostPart.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).first.map { String($0).lowercased() } ?? ""
            if siteImageHosts.contains(host) {
                return "https://\(rest)"
            }
            return trimmed
        }
        if trimmed.hasPrefix("/") {
            return imageSiteOrigin + trimmed
        }
        return nil
    }

    /// 将 BBCode `[img]` / `[photo]` 的原始路径或相对存储键归一为可加载的绝对地址。
    public static func resolveBBCodeImageURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let normalized = normalizeMediaURL(trimmed) {
            return normalized
        }
        return photoPrefix + trimmed
    }

    /// 表情 code → CDN 绝对 URL（`https://lain.bgm.tv/img/smiles/...`）；非法或缺失编号返回 `nil`。
    public static func smileyURL(code: String) -> URL? {
        guard let entry = SmileyCatalog.entry(of: code) else { return nil }
        return URL(string: smileyPrefix + entry.remotePath)
    }

    /// 按画质档位与目标像素宽选择作品封面缩放 URL；支持从任意 `/r/{step}`、`/r/{w}x{h}` 或旧版 `/pic/cover/{c|m|s|g}/` 地址规范还原为 `lain.bgm.tv/pic/cover/l/...` 原图后再按档位缩放。
    public static func coverURL(for rawURL: String, widthPx: Int, quality: CoverQuality) -> String {
        let normalized = normalizeMediaURL(rawURL) ?? rawURL
        let original = canonicalOriginalCoverURL(from: normalized) ?? normalized
        let needed: Int
        switch quality {
        case .auto:
            needed = widthPx
        case .large:
            needed = max(widthPx, coverSteps.last ?? 800)
        case .original:
            return original
        }
        guard let (origin, path) = splitCoverOriginal(original),
              let step = coverSteps.first(where: { $0 >= needed }) else {
            return original
        }
        return "\(origin)/r/\(step)\(path)"
    }

    /// 封面大图对应的候选预览图列表（宽到窄，供原图查看器、详情沉浸头图与正圆肖像先从内存/磁盘缓存命中垫图）。
    /// - 作品封面（`/pic/cover/`）保持 `[原图, /r/800, /r/400, /r/200, /r/100]`；
    /// - 角色/人物/用户/小组图（`/pic/{crt|person|user|icon}/`）覆盖 `/l/`、`/r/{800,400,200,100}/`、`/c/`、`/m/`、`/s/`、`/g/` 与 `/r/100x100/`；
    /// - `api.bgm.tv/v0/users/{username}/avatar?type=...` 覆盖 `large` / `medium` / `small`。
    public static func thumbnailURLs(for rawURL: String) -> [String] {
        let normalized = normalizeMediaURL(rawURL) ?? rawURL
        if let originalCover = canonicalOriginalCoverURL(from: normalized),
           let (origin, path) = splitCoverOriginal(originalCover) {
            return [originalCover] + coverSteps.reversed().map { "\(origin)/r/\($0)\(path)" }
        }
        if let media = splitBangumiMedia(normalized), media.family != .cover {
            let lPath = "/pic/\(media.family.rawValue)/l/\(media.tail)"
            var candidates: [String] = []
            candidates.reserveCapacity(11)
            func appendUnique(_ value: String) {
                if !candidates.contains(value) {
                    candidates.append(value)
                }
            }
            appendUnique("\(media.origin)\(lPath)")
            for step in coverSteps.reversed() {
                appendUnique("\(media.origin)/r/\(step)\(lPath)")
            }
            for sizeCode in ["c", "m", "s", "g"] {
                appendUnique("\(media.origin)/pic/\(media.family.rawValue)/\(sizeCode)/\(media.tail)")
            }
            appendUnique("\(media.origin)/r/100x100\(lPath)")
            appendUnique(normalized)
            return candidates
        }
        if let apiAvatarVariants = apiUserAvatarCandidates(for: normalized) {
            return apiAvatarVariants
        }
        return [normalized]
    }

    /// 角色、人物与用户正圆肖像的画质地址解析：
    /// - `.large` / `.original` 将 `/r/{N}`、`/r/{w}x{h}` 与 `/c/` `/m/` `/s/` `/g/` 升级至高清 `/l/` 原图（以及 `api.bgm.tv` 头像升级为 `type=large`）；
    /// - `.auto` 保留列表已有缩略档位，避免列表小头像额外下载大图。
    public static func portraitURL(for rawURL: String, quality: CoverQuality) -> String {
        let normalized = normalizeMediaURL(rawURL) ?? rawURL
        switch quality {
        case .auto:
            return normalized
        case .large, .original:
            if let media = splitBangumiMedia(normalized) {
                return "\(media.origin)/pic/\(media.family.rawValue)/l/\(media.tail)"
            }
            if let upgraded = apiUserAvatarCandidates(for: normalized)?.first {
                return upgraded
            }
            return normalized
        }
    }

    /// 将同一封面、角色/人物肖像、用户头像或小组图标的不同缩放变体（如 `/r/200`、`/r/400`、`/r/800`、`/r/100x100` 与 `/pic/{cover|icon|crt|person|user}/{c|m|s|g}/`）
    /// 归一为稳定缓存键，使列表缩略图与详情页共享同一调色板缓存。
    public static func canonicalCoverKey(for rawURL: String) -> String? {
        guard let normalized = normalizeMediaURL(rawURL) else {
            return nil
        }
        if let media = splitBangumiMedia(normalized) {
            return "\(media.origin)/pic/\(media.family.rawValue)/l/\(media.tail)"
        }
        guard let schemeRange = normalized.range(of: "://") else {
            return normalized
        }
        let afterScheme = normalized[schemeRange.upperBound...]
        guard let pathStart = afterScheme.firstIndex(of: "/") else {
            return normalized
        }
        let origin = normalized[..<pathStart]
        let pathAndTail = normalized[pathStart...]
        guard let strippedPath = stripNumericResizePrefix(from: pathAndTail) else {
            return normalized
        }
        return "\(origin)\(strippedPath)"
    }

    /// 将任意 Bangumi 站点图片地址升级至原图地址（供全屏看图器与 BBCode 画廊加载、保存、分享）：
    /// - 剥离 `lain.bgm.tv` 的 `/r/{N}` / `/r/{w}x{h}` 缩放前缀并将 `/pic/{cover|icon|crt|person|user|photo}/{c|m|s|g}/` 升级为 `/l/`；
    /// - `api.bgm.tv/v0/users/{username}/avatar?type=...` 升级至 `type=large`；
    /// - 仅处理站点自托管图床域名，第三方外链图片地址原样保留不作改写。
    public static func originalImageURL(for rawURL: String) -> String {
        let normalized = normalizeMediaURL(rawURL) ?? rawURL
        if let media = splitBangumiMedia(normalized) {
            return "\(media.origin)/pic/\(media.family.rawValue)/l/\(media.tail)"
        }
        if let upgraded = apiUserAvatarCandidates(for: normalized)?.first {
            return upgraded
        }
        guard let schemeRange = normalized.range(of: "://") else {
            return normalized
        }
        let afterScheme = normalized[schemeRange.upperBound...]
        guard let pathStart = afterScheme.firstIndex(of: "/") else {
            return normalized
        }
        let hostPart = afterScheme[..<pathStart]
        let host = hostPart.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            .first
            .map { String($0).lowercased() } ?? ""
        guard siteImageHosts.contains(host) else {
            return normalized
        }
        let origin = normalized[..<pathStart]
        let pathAndTail = normalized[pathStart...]
        guard let strippedPath = stripNumericResizePrefix(from: pathAndTail) else {
            return normalized
        }
        return "\(origin)\(strippedPath)"
    }

    /// 检测 Bangumi 默认占位头像路径（忽略大小写、查询串与片段），供堆叠头像簇避开重复默认图标。
    public static func isDefaultAvatarURL(_ rawURL: String?) -> Bool {
        guard let rawURL else { return false }
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let beforeHash = trimmed.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? Substring(trimmed)
        let beforeQuery = beforeHash.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first ?? beforeHash
        let lowercased = beforeQuery.lowercased()
        return defaultAvatarPathSuffixes.contains { lowercased.hasSuffix($0) }
    }

    private enum BangumiMediaFamily: String, CaseIterable {
        case cover
        case icon
        case crt
        case person
        case user
        case photo
    }

    private static let mediaSizeSegments: [String] = ["l", "c", "m", "s", "g"]

    private static func splitBangumiMedia(
        _ url: String
    ) -> (origin: String, family: BangumiMediaFamily, tail: Substring)? {
        let prefixes = ["https://lain.bgm.tv", "http://lain.bgm.tv"]
        for origin in prefixes where url.hasPrefix(origin) {
            let rawPath = url[url.index(url.startIndex, offsetBy: origin.count)...]
            let path = stripNumericResizePrefix(from: rawPath) ?? rawPath
            guard path.hasPrefix("/pic/") else { return nil }
            let afterPic = path.dropFirst("/pic/".count)
            for family in BangumiMediaFamily.allCases {
                let familyPrefix = "\(family.rawValue)/"
                guard afterPic.hasPrefix(familyPrefix) else { continue }
                let afterFamily = afterPic.dropFirst(familyPrefix.count)
                for sizeSeg in mediaSizeSegments {
                    let sizePrefix = "\(sizeSeg)/"
                    if afterFamily.hasPrefix(sizePrefix), afterFamily.count > sizePrefix.count {
                        let tail = afterFamily.dropFirst(sizePrefix.count)
                        return (origin, family, tail)
                    }
                }
            }
            return nil
        }
        return nil
    }

    private static func apiUserAvatarCandidates(for normalized: String) -> [String]? {
        guard var components = URLComponents(string: normalized),
              components.host?.lowercased() == BangumiSite.apiV0BaseURL.host?.lowercased(),
              components.path.hasPrefix("/v0/users/"),
              components.path.hasSuffix("/avatar") else {
            return nil
        }
        let otherItems = (components.queryItems ?? []).filter { $0.name.lowercased() != "type" }
        var candidates: [String] = []
        for size in ["large", "medium", "small"] {
            components.queryItems = otherItems + [URLQueryItem(name: "type", value: size)]
            if let built = components.url?.absoluteString, !candidates.contains(built) {
                candidates.append(built)
            }
        }
        if !candidates.contains(normalized) {
            candidates.append(normalized)
        }
        return candidates.isEmpty ? nil : candidates
    }

    private static func canonicalOriginalCoverURL(from url: String) -> String? {
        guard let media = splitBangumiMedia(url), media.family == .cover else {
            return nil
        }
        return "\(media.origin)/pic/cover/l/\(media.tail)"
    }

    private static func stripNumericResizePrefix(from pathAndTail: Substring) -> Substring? {
        guard pathAndTail.hasPrefix("/r/") else { return nil }
        let afterResizePrefix = pathAndTail.dropFirst(3)
        guard let nextSlash = afterResizePrefix.firstIndex(of: "/") else { return nil }
        let sizeSegment = afterResizePrefix[..<nextSlash]
        guard isNumericResizeSegment(sizeSegment) else { return nil }
        return afterResizePrefix[nextSlash...]
    }

    private static func isNumericResizeSegment(_ segment: Substring) -> Bool {
        guard !segment.isEmpty else { return false }
        let parts = segment.split(separator: "x", maxSplits: 1, omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= 2 else { return false }
        return parts.allSatisfy { part in
            !part.isEmpty && part.unicodeScalars.allSatisfy { (48...57).contains($0.value) }
        }
    }

    private static func splitCoverOriginal(_ url: String) -> (origin: String, path: String)? {
        let prefixes = ["https://lain.bgm.tv", "http://lain.bgm.tv"]
        for origin in prefixes where url.hasPrefix(origin) {
            let path = String(url.dropFirst(origin.count))
            if path.hasPrefix("/pic/cover/l/"), path.count > "/pic/cover/l/".count {
                return (origin, path)
            }
        }
        return nil
    }

    private static func isSafeSlug(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            (65...90).contains(scalar.value)
                || (97...122).contains(scalar.value)
                || (48...57).contains(scalar.value)
                || scalar == "_"
                || scalar == "-"
        }
    }
}
