import ChogumiModel
@testable import ChogumiUI
import SwiftUI
import XCTest

final class B32MonoPresentationTests: XCTestCase {
    private static let forbiddenMiddleDots: [Character] = [
        "·", "•", "・", "⋅", "∙", "‧", "･",
    ]

    // MARK: - monoTypeSpec 分支与默认规则核验

    func testMonoTypeSpecBranchingForCharacterAndPerson() {
        let charSpec = monoTypeSpec(.character)
        XCTAssertEqual(charSpec.factKinds, [.gender, .birthday])
        XCTAssertEqual(charSpec.facetBy, .role)
        XCTAssertEqual(charSpec.defaultSort, .time)
        XCTAssertFalse(charSpec.hasCastCharacters)
        XCTAssertEqual(charSpec.replyReportType, .characterReply)
        XCTAssertEqual(charSpec.indexCategory, .character)
        XCTAssertEqual(MonoPresentation.worksSectionTitle(for: .character), "出演作品")
        XCTAssertEqual(MonoPresentation.relationsSectionTitle(for: .character), "关联角色")

        let personSpec = monoTypeSpec(.person)
        XCTAssertEqual(personSpec.factKinds, [.birthday, .birthplace, .agency])
        XCTAssertEqual(personSpec.facetBy, .position)
        XCTAssertEqual(personSpec.defaultSort, .rating)
        XCTAssertTrue(personSpec.hasCastCharacters)
        XCTAssertEqual(personSpec.replyReportType, .personReply)
        XCTAssertEqual(personSpec.indexCategory, .person)
        XCTAssertEqual(MonoPresentation.worksSectionTitle(for: .person), "参与作品")
        XCTAssertEqual(MonoPresentation.relationsSectionTitle(for: .person), "关联人物")
        XCTAssertEqual(MonoPresentation.representativeCharactersSectionTitle, "代表角色")
    }

    // MARK: - 50 票阈值排序与公共评分关闭强制回退按时间

    func testProjectWorksEnforcesFiftyVoteThresholdAndPublicRatingsFallbackToTime() {
        let works: [MonoWorkBo] = [
            MonoWorkBo(
                id: 101,
                name: "Special OVA",
                nameCn: "特典小剧场",
                image: "https://lain.bgm.tv/pic/cover/l/01.jpg",
                subjectType: .anime,
                ratingScore: 9.6,
                ratingTotal: 49,
                date: SubjectYearMonth(year: 2025, month: 4),
                positions: ["导演", "分镜"]
            ),
            MonoWorkBo(
                id: 102,
                name: "Sousou no Frieren",
                nameCn: "葬送的芙莉莲",
                image: "https://lain.bgm.tv/pic/cover/l/02.jpg",
                subjectType: .anime,
                ratingScore: 8.7,
                ratingTotal: 28_410,
                date: SubjectYearMonth(year: 2023, month: 9),
                positions: ["导演"]
            ),
            MonoWorkBo(
                id: 103,
                name: "Bocchi the Rock!",
                nameCn: "孤独摇滚！",
                image: "https://lain.bgm.tv/pic/cover/l/03.jpg",
                subjectType: .anime,
                ratingScore: 8.7,
                ratingTotal: 35_000,
                date: SubjectYearMonth(year: 2022, month: 10),
                positions: ["导演"]
            ),
            MonoWorkBo(
                id: 104,
                name: "Undated Work",
                nameCn: "未定档企划",
                image: nil,
                subjectType: .game,
                ratingScore: 9.9,
                ratingTotal: 12,
                date: nil,
                positions: ["脚本"]
            ),
        ]

        let marks = CollectionMarks(types: [102: .doing, 104: .wish])

        // 1. 人物默认按评分：满 50 票在前（同分按评分人数降序 103 > 102），不足 50 票沉底后按人数降序（101(49) > 104(12)）
        let ratedProjection = MonoPresentation.projectWorks(
            owner: .person,
            works: works,
            requestedSort: nil,
            publicRatings: true,
            marks: marks
        )
        XCTAssertEqual(ratedProjection.effectiveSort, .rating)
        XCTAssertEqual(ratedProjection.sortOptions, [.rating, .time])
        XCTAssertTrue(ratedProjection.showsMinVotesHint)
        XCTAssertEqual(ratedProjection.cards.map(\.subjectId), [103, 102, 101, 104])
        XCTAssertEqual(ratedProjection.cards[0].primaryBadge, "导演")
        XCTAssertEqual(ratedProjection.cards[0].ratingScore ?? 0, 8.7, accuracy: 0.001)
        XCTAssertEqual(
            ratedProjection.cards[1].collectionType?.displayLabel(for: ratedProjection.cards[1].subjectType),
            "在看"
        )
        XCTAssertEqual(
            ratedProjection.cards[3].collectionType?.displayLabel(for: ratedProjection.cards[3].subjectType),
            "想玩"
        )

        // 2. 公共评分关闭（publicRatings == false）：即使显式请求 .rating 也必须回退 .time，且隐藏全部分数角标与 50 票提示
        let noRatingsProjection = MonoPresentation.projectWorks(
            owner: .person,
            works: works,
            requestedSort: .rating,
            publicRatings: false,
            marks: marks
        )
        XCTAssertEqual(noRatingsProjection.effectiveSort, .time)
        XCTAssertEqual(noRatingsProjection.sortOptions, [.time])
        XCTAssertFalse(noRatingsProjection.showsMinVotesHint)
        XCTAssertEqual(noRatingsProjection.cards.map(\.subjectId), [101, 102, 103, 104])
        XCTAssertTrue(noRatingsProjection.cards.allSatisfy { $0.ratingScore == nil })

        // 3. 角色默认按时间且左上角徽标取 CastRole.displayLabel，支持按定位与类型交叉筛选
        let charWorks: [MonoWorkBo] = [
            MonoWorkBo(
                id: 201,
                name: "Frieren S1",
                nameCn: "葬送的芙莉莲",
                subjectType: .anime,
                ratingScore: 8.7,
                ratingTotal: 500,
                date: SubjectYearMonth(year: 2023, month: 9),
                role: .main
            ),
            MonoWorkBo(
                id: 202,
                name: "Frieren Anth",
                nameCn: "芙莉莲短篇集",
                subjectType: .book,
                ratingScore: 8.1,
                ratingTotal: 120,
                date: SubjectYearMonth(year: 2024, month: 3),
                role: .guest
            ),
        ]
        let charProjection = MonoPresentation.projectWorks(
            owner: .character,
            works: charWorks,
            filter: MonoWorkFilter(type: nil, facet: .role(.main)),
            publicRatings: true
        )
        XCTAssertEqual(charProjection.effectiveSort, .time)
        XCTAssertEqual(charProjection.cards.map(\.subjectId), [201])
        XCTAssertEqual(charProjection.cards.first?.primaryBadge, "主角")
        XCTAssertEqual(charProjection.filterOptions.types.map(\.count), [1, 0])
    }

    // MARK: - 无图纹章回退（绝不借用作品海报）、monoFacts、monoInfoRows 与零中点校验

    func testHeroPresentationCrestFallbackFactsInfoRowsAndZeroMiddleDots() {
        let works = [
            MonoWorkBo(
                id: 400_602,
                name: "Sousou no Frieren",
                nameCn: "葬送的芙莉莲",
                image: "https://lain.bgm.tv/pic/cover/l/work_poster.jpg",
                subjectType: .anime,
                ratingScore: 8.7,
                ratingTotal: 10_000,
                role: .supporting,
                actors: [MonoPersonRefBo(id: 4990, name: "东地宏树")]
            ),
        ]

        // image == nil 或空白时，portraitURL 必须为 nil、usesPortraitCrestFallback == true，绝不借用 works[0].image
        let heiterDetails = MonoDetailsBo(
            id: 109_876,
            name: "ハイター",
            nameCn: "海塔",
            careers: [],
            summary: "  昔日勇者一行中的僧侣。 ",
            image: "   ",
            infobox: [
                SubjectInfoboxBo(key: "简体中文名", values: ["海塔"]),
                SubjectInfoboxBo(key: "性别", values: ["男"]),
                SubjectInfoboxBo(key: "生日", values: ["3月12日"]),
                SubjectInfoboxBo(key: "身高", values: ["182cm"]),
            ],
            collectCount: 1_612,
            isCollected: false
        )

        let charHero = MonoPresentation.heroPresentation(
            type: .character,
            details: heiterDetails,
            works: works
        )
        XCTAssertEqual(charHero.title, "海塔")
        XCTAssertEqual(charHero.originalName, "ハイター")
        XCTAssertNil(charHero.portraitURL, "无角色立绘时不得借用作品封面充当肖像")
        XCTAssertTrue(charHero.usesPortraitCrestFallback)
        XCTAssertEqual(charHero.metaParts, ["男", "3月12日", "收藏 1612"])
        XCTAssertEqual(charHero.infoRows.map(\.key), ["性别", "生日", "身高"])
        XCTAssertTrue(charHero.showsInfoMenuAction)
        XCTAssertEqual(charHero.billingRole, .supporting)
        XCTAssertEqual(charHero.primaryVoiceActor?.name, "东地宏树")
        XCTAssertEqual(charHero.voiceActors.count, 1)
        XCTAssertFalse(charHero.hasMultipleVoiceActors)
        XCTAssertEqual(charHero.voiceActorPillTitle, "CV 东地宏树")
        XCTAssertNil(charHero.voiceActorPillCountSuffix)
        XCTAssertEqual(charHero.voiceActorPillAccessibilityLabel, "配音 东地宏树")
        XCTAssertEqual(charHero.collectIndexTarget, IndexTarget(category: .character, id: 109_876))
        XCTAssertEqual(charHero.collectButtonTitle, "＋ 收藏")

        let joinedCharMeta = MetaText.joined(charHero.metaParts)
        assertZeroMiddleDotsAndCommas(in: joinedCharMeta)

        // 人物：职业映射 + 生日/出身地/事务所提取 + 原名与显示名相同时不重复显示原名 + 乐观收藏态覆盖
        let personDetails = MonoDetailsBo(
            id: 7575,
            name: "種﨑敦美",
            nameCn: "种崎敦美",
            careers: ["seiyu", "artist", "seiyu"],
            summary: "日本女性配音员。",
            image: "https://lain.bgm.tv/pic/crt/l/person.jpg",
            infobox: [
                SubjectInfoboxBo(key: "简体中文名", values: ["种崎敦美"]),
                SubjectInfoboxBo(key: "生日", values: ["9月27日"]),
                SubjectInfoboxBo(key: "出身地", values: ["大分县"]),
                SubjectInfoboxBo(key: "所属事务所", values: ["俳协"]),
            ],
            collectCount: 9240,
            isCollected: false
        )

        let personHero = MonoPresentation.heroPresentation(
            type: .person,
            details: personDetails,
            isCollected: true,
            collectCount: MonoPresentation.collectCountAfter(current: 9240, collected: true)
        )
        XCTAssertEqual(personHero.portraitURL, "https://lain.bgm.tv/pic/crt/l/person.jpg")
        XCTAssertFalse(personHero.usesPortraitCrestFallback)
        XCTAssertEqual(personHero.metaParts, ["声优", "歌手", "9月27日", "大分县", "俳协", "收藏 9241"])
        XCTAssertEqual(personHero.collectButtonTitle, "✓ 已收藏")
        XCTAssertEqual(personHero.collectIndexTarget, IndexTarget(category: .person, id: 7575))
        assertZeroMiddleDotsAndCommas(in: MetaText.joined(personHero.metaParts))

        // 仅含重复简体中文名时隐藏「资料详情」菜单项
        let duplicateOnly = MonoDetailsBo(
            id: 1,
            name: "同名",
            nameCn: "同名",
            infobox: [SubjectInfoboxBo(key: "简体中文名", values: ["同名"])]
        )
        let minimalHero = MonoPresentation.heroPresentation(type: .person, details: duplicateOnly)
        XCTAssertNil(minimalHero.originalName)
        XCTAssertTrue(minimalHero.infoRows.isEmpty)
        XCTAssertFalse(minimalHero.showsInfoMenuAction)
    }

    // MARK: - 人物配音双端行配对、无角色图纹章隔离、关联归并与留言楼层屏蔽

    func testCastRowsDualEndPairingRelationMergingAndCommentFloors() {
        let works = [
            MonoWorkBo(
                id: 400_602,
                name: "Sousou no Frieren",
                nameCn: "葬送的芙莉莲",
                image: "https://lain.bgm.tv/pic/cover/l/frieren_work.jpg",
                subjectType: .anime,
                ratingScore: 8.7,
                ratingTotal: 28_410,
                date: SubjectYearMonth(year: 2023, month: 9),
                positions: ["声优"]
            ),
            MonoWorkBo(
                id: 999_001,
                name: "Sousou no Frieren Mini",
                nameCn: "葬送的芙莉莲",
                image: "https://lain.bgm.tv/pic/cover/l/mini.jpg",
                subjectType: .anime,
                ratingScore: 9.8,
                ratingTotal: 5,
                date: SubjectYearMonth(year: 2024, month: 1),
                positions: ["声优"]
            ),
        ]

        let characters = [
            MonoCharacterRefBo(
                id: 801,
                name: "フリーレン",
                nameCn: "芙莉莲",
                avatarURL: nil,
                subjectName: "葬送的芙莉莲"
            ),
            MonoCharacterRefBo(
                id: 801,
                name: "フリーレン",
                nameCn: "芙莉莲",
                avatarURL: "https://lain.bgm.tv/pic/crt/m/frieren_char.jpg",
                subjectName: "未收录外传"
            ),
        ]

        let rows = MonoPresentation.castRows(
            characters: characters,
            works: works,
            filter: PersonCastFilter(),
            knownRoles: [801: .main],
            publicRatings: true
        )
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].id, "801#0")
        XCTAssertEqual(rows[1].id, "801#1")
        // 同名作品优先匹配满 50 票的主条目 400602，且无角色头像时绝不将作品封面赋给 characterAvatarURL
        XCTAssertEqual(rows[0].workId, 400_602)
        XCTAssertEqual(rows[0].workCoverURL, "https://lain.bgm.tv/pic/cover/l/frieren_work.jpg")
        XCTAssertNil(rows[0].characterAvatarURL)
        XCTAssertTrue(rows[0].usesCharacterCrestFallback)
        XCTAssertEqual(rows[0].roleLabel, "主角")
        XCTAssertEqual(rows[0].workMetaParts, ["2023 年", "★ 8.7"])
        assertZeroMiddleDotsAndCommas(in: MetaText.joined(rows[0].workMetaParts))

        // 关闭公共评分时双端行不展示分数
        let rowsWithoutRatings = MonoPresentation.castRows(
            characters: [characters[0]],
            works: works,
            publicRatings: false
        )
        XCTAssertEqual(rowsWithoutRatings[0].workMetaParts, ["2023 年"])

        // 关联人物按实体 ID 合并重复关系文案
        let mergedRelations = MonoPresentation.mergeRelations([
            MonoRelationBo(id: 10, name: "Fern", nameCn: "菲伦", relation: "弟子", image: nil),
            MonoRelationBo(id: 20, name: "Himmel", nameCn: "辛美尔", relation: "同伴", image: " "),
            MonoRelationBo(id: 10, name: "Fern", nameCn: "菲伦", relation: "旅伴", image: nil),
            MonoRelationBo(id: 10, name: "Fern", nameCn: "菲伦", relation: "弟子", image: nil),
        ])
        XCTAssertEqual(mergedRelations.count, 2)
        XCTAssertEqual(mergedRelations[0].relation, "弟子 / 旅伴")
        XCTAssertNil(mergedRelations[1].image)

        // 留言楼层：blocked == nil 首帧留空防闪现；blocked 就绪后剔除屏蔽用户并经统一楼层头部投影输出无逗号楼层号与日期
        let threads = [
            CommentThreadBo(
                anchor: CommentItemBo(
                    id: 5001,
                    mainId: 801,
                    relatedId: 0,
                    creatorId: 11,
                    creatorNickname: "旅人",
                    creatorUsername: "traveler",
                    creatorAvatar: nil,
                    content: "剧透测试 [mask]镜莲华[/mask]",
                    createdAtMillis: 1_700_000_000_000,
                    state: .normal
                ),
                replies: [
                    CommentItemBo(
                        id: 5002,
                        mainId: 801,
                        relatedId: 5001,
                        creatorId: 99,
                        creatorNickname: "被屏蔽者",
                        creatorUsername: "blocked_user",
                        creatorAvatar: nil,
                        content: "不可见回复",
                        createdAtMillis: 1_700_000_060_000,
                        state: .normal
                    ),
                ]
            ),
            CommentThreadBo(
                anchor: CommentItemBo(
                    id: 5003,
                    mainId: 801,
                    relatedId: 0,
                    creatorId: 99,
                    creatorNickname: "被屏蔽者",
                    creatorUsername: "blocked_user",
                    creatorAvatar: nil,
                    content: "不可见主楼",
                    createdAtMillis: 1_700_000_120_000,
                    state: .normal
                )
            ),
            CommentThreadBo(
                anchor: CommentItemBo(
                    id: 5004,
                    mainId: 801,
                    relatedId: 0,
                    creatorId: 12,
                    creatorNickname: "菲伦",
                    creatorUsername: "fern",
                    creatorAvatar: nil,
                    content: "第三层仍保留原始楼号",
                    createdAtMillis: 1_700_000_180_000,
                    state: .normal
                )
            ),
        ]
        let tz = TimeZone(secondsFromGMT: 8 * 3600)!
        XCTAssertTrue(
            MonoPresentation.commentReading(
                threads: threads,
                blocked: nil
            ).floors.isEmpty
        )

        let visibleFloors = MonoPresentation.commentReading(
            threads: threads,
            blocked: BlockedUsers(ids: [99])
        ).floors
        XCTAssertEqual(visibleFloors.count, 2)
        XCTAssertEqual(visibleFloors[0].number, 1)
        XCTAssertTrue(visibleFloors[0].thread.replies.isEmpty)
        XCTAssertEqual(visibleFloors[1].number, 3, "被屏蔽的 #2 不得改变后续楼层的原始楼号")

        let firstHeader = CommentFloorHeaderPresentation(
            item: visibleFloors[0].thread.anchor,
            floorNumber: visibleFloors[0].number,
            isReply: false,
            publicRatings: true,
            nowMillis: 1_700_003_600_000,
            timeZone: tz
        )
        XCTAssertEqual(firstHeader.floorNumberText, "#1")
        XCTAssertEqual(firstHeader.timeText, "1 小时前")
        assertZeroMiddleDotsAndCommas(in: firstHeader.floorNumberText ?? "")
        assertZeroMiddleDotsAndCommas(in: firstHeader.timeText)
    }

    // MARK: - 滚动阈值、乐观计数与圆形纹章视图渲染校验

    @MainActor
    func testScrollThresholdCollectCountAndCircularCrestRendering() {
        XCTAssertFalse(MonoPresentation.shouldShowInlineTitle(scrollOffsetY: 0))
        XCTAssertFalse(MonoPresentation.shouldShowInlineTitle(scrollOffsetY: 180))
        XCTAssertTrue(MonoPresentation.shouldShowInlineTitle(scrollOffsetY: 181))

        XCTAssertEqual(MonoPresentation.collectCountAfter(current: 0, collected: false), 0)
        XCTAssertEqual(MonoPresentation.collectCountAfter(current: 12, collected: true), 13)
        XCTAssertEqual(MonoPresentation.collectCountAfter(current: 12, collected: false), 11)

        let darkPalette = MonoCircularCrestView.ambientPalette(seed: 109_876)
        XCTAssertEqual(darkPalette.darkAfterglow, AmbientRGB(r: 0, g: 0, b: 0))

        let renderer = ImageRenderer(
            content: MonoCircularAvatarView(
                rawURL: nil,
                name: "海塔",
                seed: 109_876,
                size: MonoLayoutMetrics.heroPortraitSize
            )
            .environment(\.colorScheme, .dark)
        )
        renderer.scale = 2.0
        let rendered = renderer.cgImage
        XCTAssertNotNil(rendered)
        XCTAssertEqual(rendered?.width, Int(MonoLayoutMetrics.heroPortraitSize * 2))
        XCTAssertEqual(rendered?.height, Int(MonoLayoutMetrics.heroPortraitSize * 2))
    }

    @MainActor
    func testMonoCircularAvatarDoesNotFlashTextCrestWhileLoadingRemotePortrait() throws {
        // 加载远程立绘 URL 且尚无本地缓存时，首帧必须呈现中性加载占位，严禁先闪出彩色首字纹章再翻照片。
        let crestRenderer = ImageRenderer(
            content: MonoCircularCrestView(
                name: "芙莉莲",
                seed: 109_874,
                size: MonoLayoutMetrics.heroPortraitSize
            )
            .environment(\.colorScheme, .dark)
        )
        crestRenderer.scale = 1.0
        let crestImage = try XCTUnwrap(crestRenderer.cgImage)

        let loadingAvatarRenderer = ImageRenderer(
            content: MonoCircularAvatarView(
                rawURL: "https://lain.bgm.tv/pic/crt/l/ab/cd/unloaded_portrait_test.jpg",
                name: "芙莉莲",
                seed: 109_874,
                size: MonoLayoutMetrics.heroPortraitSize,
                quality: .large
            )
            .environment(\.colorScheme, .dark)
        )
        loadingAvatarRenderer.scale = 1.0
        let loadingImage = try XCTUnwrap(loadingAvatarRenderer.cgImage)

        let crestCenterRGB = try XCTUnwrap(Self.samplePixelRGB(in: crestImage, x: crestImage.width / 2, y: crestImage.height / 4))
        let loadingCenterRGB = try XCTUnwrap(Self.samplePixelRGB(in: loadingImage, x: loadingImage.width / 2, y: loadingImage.height / 4))
        let delta = abs(crestCenterRGB.r - loadingCenterRGB.r)
            + abs(crestCenterRGB.g - loadingCenterRGB.g)
            + abs(crestCenterRGB.b - loadingCenterRGB.b)
        XCTAssertGreaterThan(
            delta,
            24,
            "远程肖像加载期不应直接渲染彩色首字纹章 MonoCircularCrestView（会导致进入 MonoScreen 先闪首字再变照片）"
        )
    }

    @MainActor
    func testMonoCircularAvatarSynchronouslyDisplaysCachedListThumbnailBeforeHDLoads() throws {
        // 列表页已缓存 /r/200/ 缩略头像（174px），详情页以 112pt (.large, 336px) 请求 /l/ 原图时，
        // 首帧必须同步命中 DecodedImageMemoryCache 展示缓存照片而非纹章或骨架。
        let listURL = URL(string: "https://lain.bgm.tv/r/200/pic/crt/l/99/88/sync_hit_\(UUID().uuidString).jpg")!
        let hdURLString = listURL.absoluteString.replacingOccurrences(of: "/r/200/pic/crt/l/", with: "/pic/crt/l/")
        let hdURL = try XCTUnwrap(URL(string: hdURLString))

        var pixels: [UInt8] = [18, 220, 48, 255]
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let cgImage = try XCTUnwrap(
            CGContext(
                data: &pixels,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )?.makeImage()
        )
        let fingerprint = SourceDataFingerprint.compute(Data([1, 2, 3, 4]))
        DecodedImageMemoryCache.shared.store(
            .staticImage(cgImage),
            sourceFingerprint: fingerprint,
            for: listURL,
            maxPixelSize: 174
        )
        defer { DecodedImageMemoryCache.shared.remove(for: listURL, maxPixelSize: 174) }

        struct TestPortraitResolver: MediaURLResolving {
            let hdURL: URL
            let listURL: URL
            func coverURL(raw: String?, quality: CoverQuality) -> URL? { hdURL }
            func portraitURL(raw: String?, quality: CoverQuality) -> URL? { hdURL }
            func thumbnailURLs(for raw: String?) -> [URL] { [hdURL, listURL] }
            func smileyURL(code: String) -> URL? { nil }
            func resolveBBCodeImageURL(raw: String?) -> URL? { nil }
        }

        let renderer = ImageRenderer(
            content: MonoCircularAvatarView(
                rawURL: listURL.absoluteString,
                name: "芙莉莲",
                seed: 109_874,
                size: MonoLayoutMetrics.heroPortraitSize,
                quality: .large
            )
            .environment(\.chogumiMediaURLResolver, TestPortraitResolver(hdURL: hdURL, listURL: listURL))
            .environment(\.colorScheme, .dark)
        )
        renderer.scale = 1.0
        let rendered = try XCTUnwrap(renderer.cgImage)
        let centerRGB = try XCTUnwrap(Self.samplePixelRGB(in: rendered, x: rendered.width / 2, y: rendered.height / 2))
        XCTAssertGreaterThan(centerRGB.g, 180, "首帧应立即展示已缓存的绿色列表头像，零纹章/零灰圆闪烁")
        XCTAssertLessThan(centerRGB.r, 60)
    }

    func testMonoPortraitHintCachePreservesURLAndBoundsCapacity() {
        let cache = MonoPortraitHintCache(capacity: 2)
        cache.record(type: .character, id: 10, portraitURL: "https://lain.bgm.tv/r/200/pic/crt/l/10.jpg", name: "芙莉莲")
        cache.record(type: .character, id: 10, portraitURL: nil, name: "芙莉莲（更新）")
        XCTAssertEqual(
            cache.hint(type: .character, id: 10),
            MonoPortraitHint(portraitURL: "https://lain.bgm.tv/r/200/pic/crt/l/10.jpg", name: "芙莉莲（更新）")
        )

        cache.record(type: .person, id: 20, portraitURL: "https://lain.bgm.tv/pic/crt/m/20.jpg", name: "种崎敦美")
        cache.record(type: .character, id: 30, portraitURL: "https://lain.bgm.tv/pic/crt/m/30.jpg", name: "菲伦")
        // 超容量淘汰最久未用条目（id 10）。
        XCTAssertNil(cache.hint(type: .character, id: 10))
        XCTAssertNotNil(cache.hint(type: .person, id: 20))
        XCTAssertNotNil(cache.hint(type: .character, id: 30))
    }

    private static func samplePixelRGB(in image: CGImage, x: Int, y: Int) -> (r: Int, g: Int, b: Int)? {
        guard x >= 0, y >= 0, x < image.width, y < image.height else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.draw(
            image,
            in: CGRect(x: -CGFloat(x), y: -CGFloat(image.height - 1 - y), width: CGFloat(image.width), height: CGFloat(image.height))
        )
        return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
    }

    func testProjectWorksResolvesPendingMarkOverStoredCollectionType() {
        let work = MonoWorkBo(
            id: 400_602,
            name: "Sousou no Frieren",
            nameCn: "葬送的芙莉莲",
            image: nil,
            subjectType: .anime,
            ratingScore: 8.7,
            ratingTotal: 28_410,
            date: SubjectYearMonth(year: 2023, month: 9),
            role: .main
        )
        let marks = CollectionMarks(
            types: [400_602: .wish],
            pending: PendingMark(subjectId: 400_602, type: .doing, commitAtNanos: 100_000)
        )

        let projection = MonoPresentation.projectWorks(
            owner: .character,
            works: [work],
            filter: MonoWorkFilter(),
            publicRatings: true,
            marks: marks
        )

        XCTAssertEqual(projection.cards.count, 1)
        XCTAssertEqual(projection.cards[0].collectionType, CollectionType.doing)
        XCTAssertEqual(
            projection.cards[0].collectionType?.displayLabel(for: projection.cards[0].subjectType),
            "在看"
        )
        XCTAssertTrue(projection.cards[0].hasPendingMark)
    }

    func testProjectWorksRespectsSeparateCoverScoresWhileRetainingRatingSort() {
        let lower = MonoWorkBo(
            id: 1,
            name: "Lower",
            nameCn: "低分作",
            image: nil,
            subjectType: .anime,
            ratingScore: 7.4,
            ratingTotal: 500,
            date: SubjectYearMonth(year: 2024, month: 4),
            role: .main
        )
        let higher = MonoWorkBo(
            id: 2,
            name: "Higher",
            nameCn: "高分作",
            image: nil,
            subjectType: .anime,
            ratingScore: 8.9,
            ratingTotal: 500,
            date: SubjectYearMonth(year: 2022, month: 1),
            role: .main
        )

        let hiddenCoverScores = MonoPresentation.projectWorks(
            owner: .character,
            works: [lower, higher],
            requestedSort: .rating,
            publicRatings: true,
            coverScores: false
        )
        XCTAssertEqual(hiddenCoverScores.effectiveSort, .rating)
        XCTAssertEqual(hiddenCoverScores.cards.map(\.subjectId), [2, 1])
        XCTAssertTrue(hiddenCoverScores.cards.allSatisfy { $0.ratingScore == nil })
    }

    // MARK: - 横向海报预览（monoWorksPreview）、代表角色横轨、下拉拉伸与绝交线程过滤

    func testPreviewWorkCardsFollowsMonoWorksPreviewOrderingAndRatingGate() {
        let personWorks: [MonoWorkBo] = [
            MonoWorkBo(
                id: 11,
                name: "Recent Low Votes",
                nameCn: "最新小特典",
                subjectType: .anime,
                ratingScore: 9.5,
                ratingTotal: 20,
                date: SubjectYearMonth(year: 2025, month: 4),
                positions: ["声优"]
            ),
            MonoWorkBo(
                id: 12,
                name: "Older Masterpiece",
                nameCn: "口碑代表作",
                subjectType: .anime,
                ratingScore: 8.9,
                ratingTotal: 24_000,
                date: SubjectYearMonth(year: 2021, month: 10),
                positions: ["导演", "分镜"]
            ),
            MonoWorkBo(
                id: 13,
                name: "Mid Rated Recent",
                nameCn: "次新佳作",
                subjectType: .anime,
                ratingScore: 8.1,
                ratingTotal: 9_800,
                date: SubjectYearMonth(year: 2024, month: 1),
                positions: ["脚本"]
            ),
        ]
        let marks = CollectionMarks(
            types: [12: .done],
            pending: PendingMark(subjectId: 13, type: .doing, commitAtNanos: 100)
        )

        // 人物开启公共评分：按 50 票阈值评分排序（12 > 13 > 11）
        let ratedPreview = MonoPresentation.previewWorkCards(
            owner: .person,
            works: personWorks,
            publicRatings: true,
            coverScores: true,
            marks: marks
        )
        XCTAssertEqual(ratedPreview.map(\.subjectId), [12, 13, 11])
        XCTAssertEqual(ratedPreview[0].primaryBadge, "导演")
        XCTAssertEqual(
            ratedPreview[0].collectionType?.displayLabel(for: ratedPreview[0].subjectType),
            "看过"
        )
        XCTAssertEqual(ratedPreview[0].ratingScore ?? 0, 8.9, accuracy: 0.001)
        XCTAssertEqual(
            ratedPreview[1].collectionType?.displayLabel(for: ratedPreview[1].subjectType),
            "在看"
        )
        XCTAssertTrue(ratedPreview[1].hasPendingMark)

        // 人物关闭 coverScores：顺序仍按评分，但隐藏封面右下角分数
        let hiddenScorePreview = MonoPresentation.previewWorkCards(
            owner: .person,
            works: personWorks,
            publicRatings: true,
            coverScores: false,
            marks: marks
        )
        XCTAssertEqual(hiddenScorePreview.map(\.subjectId), [12, 13, 11])
        XCTAssertTrue(hiddenScorePreview.allSatisfy { $0.ratingScore == nil })

        // 人物关闭公共评分：强制回退按时间降序（11 > 13 > 12），且不展示分数
        let timeFallbackPreview = MonoPresentation.previewWorkCards(
            owner: .person,
            works: personWorks,
            publicRatings: false,
            coverScores: true,
            marks: marks
        )
        XCTAssertEqual(timeFallbackPreview.map(\.subjectId), [11, 13, 12])
        XCTAssertTrue(timeFallbackPreview.allSatisfy { $0.ratingScore == nil })

        // 角色出演作品：按定位主次稳定提前（主角优先于较新的配角），且最多截取 monoWorksPreviewCount 部
        let charWorks: [MonoWorkBo] = [
            MonoWorkBo(
                id: 301,
                name: "Guest Work",
                nameCn: "客串新作",
                subjectType: .anime,
                ratingScore: 8.4,
                ratingTotal: 5_000,
                date: SubjectYearMonth(year: 2025, month: 7),
                role: .guest
            ),
            MonoWorkBo(
                id: 302,
                name: "Main Work",
                nameCn: "主角本篇",
                subjectType: .anime,
                ratingScore: 8.7,
                ratingTotal: 20_000,
                date: SubjectYearMonth(year: 2023, month: 9),
                role: .main
            ),
            MonoWorkBo(
                id: 303,
                name: "Supporting Work",
                nameCn: "配角剧场版",
                subjectType: .anime,
                ratingScore: 8.2,
                ratingTotal: 3_000,
                date: SubjectYearMonth(year: 2024, month: 5),
                role: .supporting
            ),
        ]
        let charPreview = MonoPresentation.previewWorkCards(
            owner: .character,
            works: charWorks,
            publicRatings: true
        )
        XCTAssertEqual(charPreview.map(\.subjectId), [302, 303, 301])
        XCTAssertEqual(charPreview.map(\.primaryBadge), ["主角", "配角", "客串"])

        for card in ratedPreview + charPreview {
            assertZeroMiddleDotsAndCommas(in: card.title)
            if let badge = card.primaryBadge {
                assertZeroMiddleDotsAndCommas(in: badge)
            }
        }
    }

    func testRepresentativeCharactersHorizontalPreviewDerivation() {
        let characters: [MonoCharacterRefBo] = [
            MonoCharacterRefBo(
                id: 109_874,
                name: "フリーレン",
                nameCn: "芙莉莲",
                avatarURL: "https://lain.bgm.tv/pic/crt/m/frieren.jpg",
                subjectName: "葬送的芙莉莲"
            ),
            MonoCharacterRefBo(
                id: 109_874,
                name: "フリーレン",
                nameCn: "芙莉莲",
                avatarURL: "   ",
                subjectName: "  "
            ),
            MonoCharacterRefBo(
                id: 88_102,
                name: "Anya Forger",
                nameCn: "阿尼亚",
                avatarURL: nil,
                subjectName: "间谍过家家"
            ),
        ]

        let items = MonoPresentation.representativeCharacters(from: characters, limit: 2)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].id, "109874#0")
        XCTAssertEqual(items[0].characterId, 109_874)
        XCTAssertEqual(items[0].name, "芙莉莲")
        XCTAssertEqual(items[0].subjectName, "葬送的芙莉莲")
        XCTAssertEqual(items[0].avatarURL, "https://lain.bgm.tv/pic/crt/m/frieren.jpg")
        XCTAssertFalse(items[0].usesCrestFallback)

        XCTAssertEqual(items[1].id, "109874#1")
        XCTAssertNil(items[1].avatarURL)
        XCTAssertTrue(items[1].usesCrestFallback)
        XCTAssertNil(items[1].subjectName)

        let allItems = MonoPresentation.representativeCharacters(from: characters, limit: nil)
        XCTAssertEqual(allItems.count, 3)
        XCTAssertEqual(allItems[2].name, "阿尼亚")
        XCTAssertEqual(allItems[2].subjectName, "间谍过家家")
        XCTAssertTrue(allItems[2].usesCrestFallback)

        for item in allItems {
            assertZeroMiddleDotsAndCommas(in: item.name)
            if let subjectName = item.subjectName {
                assertZeroMiddleDotsAndCommas(in: subjectName)
            }
        }
    }

    func testPullDownBackdropLayoutPortraitScaleIndexesCopyAndResolvedThreads() {
        let stageHeight = MonoLayoutMetrics.heroStageRadialHeight

        // 静止态：背板贴死物理 y = 0 且保持基础高度
        let rest = MonoPresentation.backdropLayout(stageHeight: stageHeight, scrolledY: 0)
        XCTAssertEqual(rest.offsetY, 0, accuracy: 0.0001)
        XCTAssertEqual(rest.effectiveHeight, stageHeight, accuracy: 0.0001)

        // 任意下拉与 .refreshable 悬停（scrolledY < 0）：offsetY 恒为 0 贴死物理 y = 0，背板柔和向下延展（上限 +280pt）
        for pullDown in [CGFloat(12), 60, 145] {
            let layout = MonoPresentation.backdropLayout(stageHeight: stageHeight, scrolledY: -pullDown)
            XCTAssertEqual(layout.offsetY, 0, accuracy: 0.0001)
            XCTAssertEqual(layout.effectiveHeight, stageHeight + pullDown, accuracy: 0.0001)
        }
        let deepPull = MonoPresentation.backdropLayout(stageHeight: stageHeight, scrolledY: -420)
        XCTAssertEqual(deepPull.offsetY, 0, accuracy: 0.0001)
        XCTAssertEqual(
            deepPull.effectiveHeight,
            stageHeight + MonoLayoutMetrics.heroBackdropMaxPullExtension,
            accuracy: 0.0001
        )

        // 上滑浏览作品与留言（scrolledY > 0）：随肖像同步上移且维持基础高度
        let scrolledUp = MonoPresentation.backdropLayout(stageHeight: stageHeight, scrolledY: 164)
        XCTAssertEqual(scrolledUp.offsetY, -164, accuracy: 0.0001)
        XCTAssertEqual(scrolledUp.effectiveHeight, stageHeight, accuracy: 0.0001)

        // 非有限数值安全兜底
        let nanLayout = MonoPresentation.backdropLayout(stageHeight: stageHeight, scrolledY: .nan)
        XCTAssertEqual(nanLayout.offsetY, 0, accuracy: 0.0001)
        XCTAssertEqual(nanLayout.effectiveHeight, stageHeight, accuracy: 0.0001)

        // 正圆肖像微弹缩放：静止与减弱动态下锁定 1.0，下拉平滑放大至上限 1.12
        XCTAssertEqual(MonoPresentation.portraitPullDownScale(pullDown: 0, reduceMotion: false), 1.0, accuracy: 0.0001)
        XCTAssertEqual(MonoPresentation.portraitPullDownScale(pullDown: 90, reduceMotion: true), 1.0, accuracy: 0.0001)
        XCTAssertEqual(MonoPresentation.portraitPullDownScale(pullDown: 90, reduceMotion: false), 1.10, accuracy: 0.0001)
        XCTAssertEqual(MonoPresentation.portraitPullDownScale(pullDown: 240, reduceMotion: false), 1.12, accuracy: 0.0001)

        // 收录目录紧凑入口文案：无千分位逗号、无中点分隔符
        let entryTitle = MonoPresentation.indexesEntryTitle(totalCount: 1_234)
        XCTAssertEqual(entryTitle, "被 1234 个目录收录")
        assertZeroMiddleDotsAndCommas(in: entryTitle)

        // 原始楼层线程绝交过滤：blocked == nil 保守留空，就绪后过滤绝交主楼与楼中楼
        let threads = [
            CommentThreadBo(
                anchor: CommentItemBo(
                    id: 1,
                    mainId: 7575,
                    relatedId: 0,
                    creatorId: 10,
                    creatorNickname: "正常用户",
                    creatorUsername: "ok",
                    creatorAvatar: nil,
                    content: "主楼",
                    createdAtMillis: 1_700_000_000_000,
                    state: .normal
                ),
                replies: [
                    CommentItemBo(
                        id: 2,
                        mainId: 7575,
                        relatedId: 1,
                        creatorId: 99,
                        creatorNickname: "屏蔽者",
                        creatorUsername: "muted",
                        creatorAvatar: nil,
                        content: "屏蔽回复",
                        createdAtMillis: 1_700_000_060_000,
                        state: .normal
                    ),
                ]
            ),
            CommentThreadBo(
                anchor: CommentItemBo(
                    id: 3,
                    mainId: 7575,
                    relatedId: 0,
                    creatorId: 99,
                    creatorNickname: "屏蔽者",
                    creatorUsername: "muted",
                    creatorAvatar: nil,
                    content: "屏蔽主楼",
                    createdAtMillis: 1_700_000_120_000,
                    state: .normal
                )
            ),
        ]
        XCTAssertTrue(MonoPresentation.commentReading(threads: threads, blocked: nil).floors.isEmpty)
        let resolved = MonoPresentation.commentReading(threads: threads, blocked: BlockedUsers(ids: [99])).floors
        XCTAssertEqual(resolved.count, 1)
        XCTAssertEqual(resolved[0].thread.anchor.id, 1)
        XCTAssertTrue(resolved[0].thread.replies.isEmpty)
    }

    // MARK: - 多配音角色聚合、来源作品置顶、头图单枚 CV 胶囊文案与作品角色菜单原语

    func testCharacterVoiceActorsPresentationHeroPillLabelsAndSubjectPeopleHelpers() {
        let nobitaDetails = MonoDetailsBo(
            id: 50_576,
            name: "野比のび太",
            nameCn: "野比大雄",
            collectCount: 80
        )

        // 1. 0 位配音：头图胶囊相关派生全为 nil / 空
        let emptyHero = MonoPresentation.heroPresentation(
            type: .character,
            details: nobitaDetails,
            works: []
        )
        XCTAssertTrue(emptyHero.voiceActors.isEmpty)
        XCTAssertNil(emptyHero.primaryVoiceActor)
        XCTAssertFalse(emptyHero.hasMultipleVoiceActors)
        XCTAssertNil(emptyHero.voiceActorPillTitle)
        XCTAssertNil(emptyHero.voiceActorPillCountSuffix)
        XCTAssertNil(emptyHero.voiceActorPillAccessibilityLabel)

        // 2. 1 位配音：保持 `CV 名字`、无多位后缀、无中点
        let singleWork = [
            MonoWorkBo(
                id: 400_602,
                name: "葬送のフリーレン",
                nameCn: "葬送的芙莉莲",
                subjectType: .anime,
                actors: [MonoPersonRefBo(id: 7575, name: "种崎敦美")]
            ),
        ]
        let singleHero = MonoPresentation.heroPresentation(
            type: .character,
            details: MonoDetailsBo(id: 109_874, name: "フリーレン", nameCn: "芙莉莲"),
            works: singleWork
        )
        XCTAssertEqual(singleHero.voiceActors.count, 1)
        XCTAssertFalse(singleHero.hasMultipleVoiceActors)
        XCTAssertEqual(singleHero.voiceActorPillTitle, "CV 种崎敦美")
        XCTAssertNil(singleHero.voiceActorPillCountSuffix)
        XCTAssertEqual(singleHero.voiceActorPillAccessibilityLabel, "配音 种崎敦美")
        XCTAssertEqual(singleHero.primaryVoiceActor?.workCountText, "出演 1 部")
        XCTAssertEqual(singleHero.primaryVoiceActor?.worksSummaryText, "葬送的芙莉莲")

        // 3. 多位配音：频次排序、代表作最多 2 部加「等」、保留 cast.summary、半角空格与零中点
        let multiWorks: [MonoWorkBo] = [
            MonoWorkBo(
                id: 1979,
                name: "Doraemon 1979",
                nameCn: "哆啦A梦 (1979)",
                subjectType: .anime,
                actors: [
                    MonoPersonRefBo(id: 4001, name: "小原乃梨子", avatarURL: "https://lain.bgm.tv/pic/crt/m/4001.jpg"),
                    MonoPersonRefBo(id: 4004, name: "丸山裕子", summary: "代理演出"),
                ]
            ),
            MonoWorkBo(
                id: 1980,
                name: "Dinosaur",
                nameCn: "剧场版大雄的恐龙",
                subjectType: .anime,
                actors: [MonoPersonRefBo(id: 4001, name: "小原乃梨子")]
            ),
            MonoWorkBo(
                id: 1981,
                name: "Spaceblazer",
                nameCn: "大雄的宇宙开拓史",
                subjectType: .anime,
                actors: [MonoPersonRefBo(id: 4001, name: "小原乃梨子")]
            ),
            MonoWorkBo(
                id: 2006,
                name: "New Dinosaur",
                nameCn: "新大雄的恐龙",
                subjectType: .anime,
                actors: [MonoPersonRefBo(id: 4002, name: "大原惠美")]
            ),
            MonoWorkBo(
                id: 2005,
                name: "Doraemon 2005",
                nameCn: "哆啦A梦 (2005)",
                subjectType: .anime,
                actors: [MonoPersonRefBo(id: 4002, name: "大原惠美", avatarURL: "https://lain.bgm.tv/pic/crt/m/4002.jpg")]
            ),
            MonoWorkBo(
                id: 1973,
                name: "Doraemon 1973",
                nameCn: "哆啦A梦 (1973)",
                subjectType: .anime,
                actors: [MonoPersonRefBo(id: 4003, name: "太田淑子")]
            ),
            MonoWorkBo(
                id: 2011,
                name: "Live CM",
                nameCn: "真人版",
                subjectType: .real,
                actors: [MonoPersonRefBo(id: 4099, name: "妻夫木聪")]
            ),
        ]

        let freqHero = MonoPresentation.heroPresentation(
            type: .character,
            details: nobitaDetails,
            works: multiWorks
        )
        XCTAssertEqual(freqHero.voiceActors.map(\.id), [4001, 4002, 4004, 4003])
        XCTAssertTrue(freqHero.hasMultipleVoiceActors)
        XCTAssertEqual(freqHero.voiceActorPillTitle, "CV 小原乃梨子 等 4 位")
        XCTAssertEqual(freqHero.voiceActorPillCountSuffix, "等 4 位")
        XCTAssertEqual(freqHero.voiceActorPillAccessibilityLabel, "配音 小原乃梨子 等 4 位")
        XCTAssertEqual(freqHero.voiceActors[0].workCount, 3)
        XCTAssertEqual(freqHero.voiceActors[0].workCountText, "出演 3 部")
        XCTAssertEqual(freqHero.voiceActors[0].sampleWorkTitles, ["哆啦A梦 (1979)", "剧场版大雄的恐龙"])
        XCTAssertTrue(freqHero.voiceActors[0].hasMoreWorkTitles)
        XCTAssertEqual(freqHero.voiceActors[0].worksSummaryText, "哆啦A梦 (1979)、剧场版大雄的恐龙等")
        XCTAssertEqual(freqHero.voiceActors[1].workCount, 2)
        XCTAssertFalse(freqHero.voiceActors[1].hasMoreWorkTitles)
        XCTAssertEqual(freqHero.voiceActors[1].worksSummaryText, "新大雄的恐龙、哆啦A梦 (2005)")
        XCTAssertEqual(freqHero.voiceActors[2].summary, "代理演出")
        XCTAssertEqual(freqHero.voiceActors[2].worksSummaryText, "哆啦A梦 (1979) 代理演出")
        XCTAssertTrue(freqHero.voiceActors.allSatisfy { !$0.isOriginatingWork })

        // 4. 指定 preferredSubjectId：来源作品配音置顶、标记 isOriginatingWork 且来源作品名排在代表作首位
        let from2005Hero = MonoPresentation.heroPresentation(
            type: .character,
            details: nobitaDetails,
            works: multiWorks,
            preferredSubjectId: 2005
        )
        XCTAssertEqual(from2005Hero.voiceActors.map(\.id), [4002, 4001, 4004, 4003])
        XCTAssertTrue(from2005Hero.voiceActors[0].isOriginatingWork)
        XCTAssertFalse(from2005Hero.voiceActors[1].isOriginatingWork)
        XCTAssertEqual(from2005Hero.voiceActors[0].sampleWorkTitles, ["哆啦A梦 (2005)", "新大雄的恐龙"])
        XCTAssertEqual(from2005Hero.voiceActors[0].worksSummaryText, "哆啦A梦 (2005)、新大雄的恐龙")
        XCTAssertEqual(from2005Hero.voiceActorPillTitle, "CV 大原惠美 等 4 位")
        XCTAssertEqual(from2005Hero.voiceActorPillAccessibilityLabel, "配音 大原惠美 等 4 位")

        // 人物详情页即使传入 works 也不派生角色声优列表
        let personHero = MonoPresentation.heroPresentation(
            type: .person,
            details: MonoDetailsBo(id: 4002, name: "大原めぐみ", nameCn: "大原惠美"),
            works: multiWorks,
            preferredSubjectId: 2005
        )
        XCTAssertTrue(personHero.voiceActors.isEmpty)

        // 5. 清单总数与作品角色菜单原语（去重、CV +N、无障碍标签）
        let sheetCountText = MonoPresentation.voiceActorsSheetCountText(count: 4)
        XCTAssertEqual(sheetCountText, "共 4 位")

        let rawSubjectActors = [
            RelatedPersonBo(id: 4002, name: "大原惠美", type: 1),
            RelatedPersonBo(id: 4001, name: "小原乃梨子", type: 1),
            RelatedPersonBo(id: 4002, name: "大原惠美", type: 1),
            RelatedPersonBo(id: 4003, name: "太田淑子", type: 1),
        ]
        let uniqueActors = MonoPresentation.uniqueSubjectVoiceActors(rawSubjectActors)
        XCTAssertEqual(uniqueActors.map(\.id), [4002, 4001, 4003])
        XCTAssertEqual(MonoPresentation.subjectVoiceActorBadgeText(count: 1), "CV")
        XCTAssertEqual(MonoPresentation.subjectVoiceActorBadgeText(count: 3), "CV +2")
        let menuTitle = MonoPresentation.subjectCharacterVoiceActorsMenuTitle(characterName: "野比大雄")
        XCTAssertEqual(menuTitle, "野比大雄 全部配音")
        let multiA11y = MonoPresentation.subjectCharacterVoiceActorsAccessibilityLabel(
            characterName: "野比大雄",
            primaryActorName: "大原惠美",
            totalCount: 3
        )
        XCTAssertEqual(multiA11y, "查看 野比大雄 的全部 3 位配音，默认 大原惠美")
        let singleA11y = MonoPresentation.subjectCharacterVoiceActorsAccessibilityLabel(
            characterName: "哆啦A梦",
            primaryActorName: "水田山葵",
            totalCount: 1
        )
        XCTAssertEqual(singleA11y, "配音 水田山葵")

        let formattedTexts: [String] = [
            freqHero.voiceActorPillTitle ?? "",
            freqHero.voiceActorPillCountSuffix ?? "",
            freqHero.voiceActorPillAccessibilityLabel ?? "",
            from2005Hero.voiceActorPillTitle ?? "",
            sheetCountText,
            menuTitle,
            multiA11y,
            singleA11y,
            MonoPresentation.subjectVoiceActorBadgeText(count: 3),
        ] + freqHero.voiceActors.flatMap { [$0.workCountText, $0.worksSummaryText ?? ""] }

        for text in formattedTexts {
            assertZeroMiddleDotsAndCommas(in: text)
        }
    }

    private func assertZeroMiddleDotsAndCommas(in text: String, file: StaticString = #filePath, line: UInt = #line) {
        for dot in Self.forbiddenMiddleDots {
            XCTAssertFalse(text.contains(dot), "发现禁用圆点分隔符 '\(dot)' in: \(text)", file: file, line: line)
        }
        XCTAssertFalse(text.contains(","), "发现禁用千分位逗号 in: \(text)", file: file, line: line)
    }
}
