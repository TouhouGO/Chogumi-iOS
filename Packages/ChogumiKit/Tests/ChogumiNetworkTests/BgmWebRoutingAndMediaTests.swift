import ChogumiModel
import ChogumiNetwork
import XCTest

final class BgmWebRoutingAndMediaTests: XCTestCase {
    func testParseInAppRouteAndIndexLinks() {
        XCTAssertEqual(BgmWeb.parseInAppRoute("https://bgm.tv/subject/265"), .subject(id: 265))
        XCTAssertEqual(BgmWeb.parseInAppRoute("//next.bgm.tv/group/topic/9#post_42"), .topic(type: .group, id: 9, focusPostId: 42))
        XCTAssertEqual(BgmWeb.parseInAppRoute("/ep/7?foo=1#post_12"), .episode(id: 7, focusPostId: 12))
        XCTAssertEqual(BgmWeb.parseInAppRoute("https://chii.in/character/10"), .mono(type: .character, id: 10))
        XCTAssertEqual(BgmWeb.parseInAppRoute("https://bangumi.tv/person/20"), .mono(type: .person, id: 20))
        XCTAssertEqual(BgmWeb.parseInAppRoute("https://bgm.tv/user/sai"), .user(userKey: "sai"))
        XCTAssertEqual(BgmWeb.parseInAppRoute("https://bgm.tv/group/boring"), .group(name: "boring"))
        XCTAssertEqual(BgmWeb.parseInAppRoute("https://bgm.tv/group/all"), .allGroups)
        XCTAssertEqual(BgmWeb.parseInAppRoute("https://bgm.tv/calendar"), .calendar)
        XCTAssertEqual(BgmWeb.parseInAppRoute("https://bgm.tv/pm/conversation/88.chii"), .pmConversation(id: 88))
        XCTAssertEqual(BgmWeb.parseInAppRoute("https://bgm.tv/blog/33#post_5"), .blog(id: 33, focusPostId: 5))
        XCTAssertEqual(BgmWeb.parseInAppRoute("https://bgm.tv/index/12"), .index(id: 12))

        // 集中构造的站点网页地址与反向路由一致
        XCTAssertEqual(BgmWeb.homeURL.absoluteString, "https://bgm.tv")
        XCTAssertEqual(BgmWeb.allGroupsURL.absoluteString, "https://bgm.tv/group/all")
        XCTAssertEqual(BgmWeb.calendarURL.absoluteString, "https://bgm.tv/calendar")
        XCTAssertEqual(BgmWeb.notificationsURL.absoluteString, "https://bgm.tv/notify")
        XCTAssertEqual(BgmWeb.parseInAppRoute(BgmWeb.allGroupsURL.absoluteString), .allGroups)
        XCTAssertEqual(BgmWeb.parseInAppRoute(BgmWeb.calendarURL.absoluteString), .calendar)
        XCTAssertEqual(BgmWeb.indexUncollectPath(id: 80526, formhash: "abc123"), "/index/80526/erase_collect?gh=abc123")

        // 拒绝非站内域名、站点保留页与非法 slug
        XCTAssertNil(BgmWeb.parseInAppRoute("https://example.com/subject/1"))
        XCTAssertNil(BgmWeb.parseInAppRoute("https://bgm.tv/group/discover"))
        XCTAssertNil(BgmWeb.parseInAppRoute("https://bgm.tv/user/bad..slug"))
        XCTAssertNil(BgmWeb.parseInAppRoute("https://bgm.tv/subject/0"))

        // 粘贴文本提取首个可收录链接（跳过用户页与目录自身）
        let pasted = "分享标题\nhttps://bgm.tv/user/sai https://bgm.tv/index/1 https://bgm.tv/blog/66"
        XCTAssertEqual(
            BgmWeb.parseIndexLink(pasted),
            IndexLink(url: "https://bgm.tv/blog/66", target: IndexTarget(category: .blog, id: 66))
        )
    }

    func testBBCodeImageSmileyAndCoverQualityURLs() {
        XCTAssertEqual(BgmWeb.resolveBBCodeImageURL("d6/c4/xxx.jpg"), "https://lain.bgm.tv/pic/photo/l/d6/c4/xxx.jpg")
        XCTAssertEqual(BgmWeb.resolveBBCodeImageURL("/img/smiles/tv/15.gif"), "https://lain.bgm.tv/img/smiles/tv/15.gif")
        XCTAssertEqual(BgmWeb.resolveBBCodeImageURL("//lain.bgm.tv/pic/cover/l/a.jpg"), "https://lain.bgm.tv/pic/cover/l/a.jpg")
        XCTAssertEqual(BgmWeb.resolveBBCodeImageURL("http://bgm.tv/pic/a.jpg"), "https://bgm.tv/pic/a.jpg")
        XCTAssertEqual(BgmWeb.resolveBBCodeImageURL("http://other.example/a.jpg"), "http://other.example/a.jpg")
        XCTAssertEqual(BgmWeb.resolveBBCodeImageURL("http://lain.bgm.tv.evil.test/a.jpg"), "http://lain.bgm.tv.evil.test/a.jpg")
        XCTAssertNil(BgmWeb.resolveBBCodeImageURL("   "))

        XCTAssertEqual(BgmWeb.normalizeMediaURL("//lain.bgm.tv/pic/cover/l/a.jpg"), "https://lain.bgm.tv/pic/cover/l/a.jpg")
        XCTAssertEqual(BgmWeb.normalizeMediaURL("/pic/cover/l/a.jpg"), "https://lain.bgm.tv/pic/cover/l/a.jpg")
        XCTAssertEqual(BgmWeb.normalizeMediaURL("http://lain.bgm.tv/pic/cover/l/a.jpg"), "https://lain.bgm.tv/pic/cover/l/a.jpg")
        XCTAssertEqual(BgmWeb.normalizeMediaURL("http://lain.bgm.tv.evil.test/a.jpg"), "http://lain.bgm.tv.evil.test/a.jpg")
        XCTAssertNil(BgmWeb.normalizeMediaURL("d6/c4/xxx.jpg"))
        XCTAssertNil(BgmWeb.normalizeMediaURL("   "))

        // 全 7 家族表情 URL（覆盖扩展名特例、缺失编号与颜文字大小写）
        XCTAssertEqual(BgmWeb.smileyURL(code: "bgm01")?.absoluteString, "https://lain.bgm.tv/img/smiles/bgm/01.png")
        XCTAssertEqual(BgmWeb.smileyURL(code: "bgm11")?.absoluteString, "https://lain.bgm.tv/img/smiles/bgm/11.gif")
        XCTAssertEqual(BgmWeb.smileyURL(code: "bgm38")?.absoluteString, "https://lain.bgm.tv/img/smiles/tv/15.gif")
        XCTAssertEqual(BgmWeb.smileyURL(code: "bgm200")?.absoluteString, "https://lain.bgm.tv/img/smiles/tv_vs/bgm_200.png")
        XCTAssertEqual(BgmWeb.smileyURL(code: "bgm500")?.absoluteString, "https://lain.bgm.tv/img/smiles/tv_500/bgm_500.gif")
        XCTAssertEqual(BgmWeb.smileyURL(code: "bgm502")?.absoluteString, "https://lain.bgm.tv/img/smiles/tv_500/bgm_502.png")
        XCTAssertEqual(BgmWeb.smileyURL(code: "musume_01")?.absoluteString, "https://lain.bgm.tv/img/smiles/musume/musume_01.gif")
        XCTAssertNil(BgmWeb.smileyURL(code: "musume_97"))
        XCTAssertNil(BgmWeb.smileyURL(code: "musume_98"))
        XCTAssertEqual(BgmWeb.smileyURL(code: "blake_01")?.absoluteString, "https://lain.bgm.tv/img/smiles/blake/blake_01.gif")
        XCTAssertEqual(BgmWeb.smileyURL(code: "=w=")?.absoluteString, "https://lain.bgm.tv/img/smiles/2.gif")
        XCTAssertEqual(BgmWeb.smileyURL(code: "=W=")?.absoluteString, "https://lain.bgm.tv/img/smiles/7.gif")
        XCTAssertEqual(BgmWeb.smileyURL(code: "LOL")?.absoluteString, "https://lain.bgm.tv/img/smiles/16.gif")
        XCTAssertNil(BgmWeb.smileyURL(code: "bgm0"))

        let original = "https://lain.bgm.tv/pic/cover/l/ab/cd/12345.jpg"
        XCTAssertEqual(BgmWeb.coverURL(for: original, widthPx: 260, quality: .auto), "https://lain.bgm.tv/r/400/pic/cover/l/ab/cd/12345.jpg")
        XCTAssertEqual(BgmWeb.coverURL(for: "//lain.bgm.tv/pic/cover/l/ab/cd/12345.jpg", widthPx: 260, quality: .auto), "https://lain.bgm.tv/r/400/pic/cover/l/ab/cd/12345.jpg")
        XCTAssertEqual(BgmWeb.coverURL(for: "/pic/cover/l/ab/cd/12345.jpg", widthPx: 260, quality: .auto), "https://lain.bgm.tv/r/400/pic/cover/l/ab/cd/12345.jpg")
        XCTAssertEqual(BgmWeb.coverURL(for: "http://lain.bgm.tv/pic/cover/l/ab/cd/12345.jpg", widthPx: 260, quality: .original), original)
        XCTAssertEqual(BgmWeb.coverURL(for: original, widthPx: 260, quality: .large), "https://lain.bgm.tv/r/800/pic/cover/l/ab/cd/12345.jpg")
        XCTAssertEqual(BgmWeb.coverURL(for: original, widthPx: 1200, quality: .auto), original)
        XCTAssertEqual(BgmWeb.coverURL(for: original, widthPx: 200, quality: .original), original)
        XCTAssertEqual(
            BgmWeb.coverURL(for: "https://lain.bgm.tv/r/400/pic/cover/l/ab/cd/12345.jpg", widthPx: 1200, quality: .original),
            original
        )
        XCTAssertEqual(
            BgmWeb.coverURL(for: "https://lain.bgm.tv/r/100x100/pic/cover/l/ab/cd/12345.jpg", widthPx: 400, quality: .original),
            original
        )
        XCTAssertEqual(
            BgmWeb.coverURL(for: "https://lain.bgm.tv/pic/cover/c/ab/cd/12345.jpg", widthPx: 400, quality: .original),
            original
        )
        XCTAssertEqual(
            BgmWeb.thumbnailURLs(for: "https://lain.bgm.tv/r/400/pic/cover/l/ab/cd/12345.jpg"),
            [
                original,
                "https://lain.bgm.tv/r/800/pic/cover/l/ab/cd/12345.jpg",
                "https://lain.bgm.tv/r/400/pic/cover/l/ab/cd/12345.jpg",
                "https://lain.bgm.tv/r/200/pic/cover/l/ab/cd/12345.jpg",
                "https://lain.bgm.tv/r/100/pic/cover/l/ab/cd/12345.jpg",
            ]
        )
        XCTAssertEqual(
            BgmWeb.thumbnailURLs(for: original),
            [
                original,
                "https://lain.bgm.tv/r/800/pic/cover/l/ab/cd/12345.jpg",
                "https://lain.bgm.tv/r/400/pic/cover/l/ab/cd/12345.jpg",
                "https://lain.bgm.tv/r/200/pic/cover/l/ab/cd/12345.jpg",
                "https://lain.bgm.tv/r/100/pic/cover/l/ab/cd/12345.jpg",
            ]
        )

        // PmPageParsers 与 BBCodeParser 共享同一套字面保护
        let literal = "[b]raw[/b] (=w=) [动画]"
        XCTAssertEqual(PmPageParsers.escapeBBCodeLiteral(literal), BBCodeParser.literal(literal))
        XCTAssertEqual(PmPageParsers.unescapeBBCodeLiteral(PmPageParsers.escapeBBCodeLiteral(literal)), literal)
    }

    func testCanonicalCoverKeyNormalizesResizeVariantsToSingleKey() {
        let canonical = "https://lain.bgm.tv/pic/cover/l/ab/cd/12345.jpg"
        let variants = [
            canonical,
            "https://lain.bgm.tv/r/800/pic/cover/l/ab/cd/12345.jpg",
            "https://lain.bgm.tv/r/400/pic/cover/l/ab/cd/12345.jpg",
            "https://lain.bgm.tv/r/200/pic/cover/l/ab/cd/12345.jpg",
            "https://lain.bgm.tv/r/100/pic/cover/l/ab/cd/12345.jpg",
            "//lain.bgm.tv/r/400/pic/cover/l/ab/cd/12345.jpg",
            "http://lain.bgm.tv/r/200/pic/cover/l/ab/cd/12345.jpg",
            "/r/400/pic/cover/l/ab/cd/12345.jpg",
            "/pic/cover/l/ab/cd/12345.jpg",
        ]
        for variant in variants {
            XCTAssertEqual(
                BgmWeb.canonicalCoverKey(for: variant),
                canonical,
                "变体 \(variant) 应归一为同一封面缓存键"
            )
        }

        // 非数字路径段与非缩放路径保持原样
        XCTAssertEqual(
            BgmWeb.canonicalCoverKey(for: "https://lain.bgm.tv/r/abc/pic/cover/l/ab/cd/12345.jpg"),
            "https://lain.bgm.tv/r/abc/pic/cover/l/ab/cd/12345.jpg"
        )
        XCTAssertNil(BgmWeb.canonicalCoverKey(for: "   "))
        XCTAssertNil(BgmWeb.canonicalCoverKey(for: "d6/c4/xxx.jpg"))

        let canonicalIcon = "https://lain.bgm.tv/pic/icon/l/000/00/03/364.jpg"
        let iconVariants = [
            canonicalIcon,
            "https://lain.bgm.tv/pic/icon/m/000/00/03/364.jpg",
            "https://lain.bgm.tv/pic/icon/s/000/00/03/364.jpg",
            "https://lain.bgm.tv/r/200/pic/icon/l/000/00/03/364.jpg",
            "//lain.bgm.tv/pic/icon/s/000/00/03/364.jpg",
        ]
        for variant in iconVariants {
            XCTAssertEqual(
                BgmWeb.canonicalCoverKey(for: variant),
                canonicalIcon,
                "小组图标变体 \(variant) 应归一为同一调色板缓存键"
            )
        }
    }

    func testIsDefaultAvatarURLDetectsBangumiPlaceholdersAndAllowsCustomAvatars() {
        let defaults: [String] = [
            "https://lain.bgm.tv/pic/user/l/icon.jpg",
            "https://lain.bgm.tv/pic/user/m/icon.jpg",
            "https://lain.bgm.tv/pic/user/s/icon.jpg",
            "https://lain.bgm.tv/pic/user/c/icon.jpg",
            "https://lain.bgm.tv/pic/user/l/icon.jpg?r=1700000000&hd=1",
            "//lain.bgm.tv/pic/user/M/ICON.JPG?t=42",
            "https://lain.bgm.tv/r/200/pic/user/l/icon.jpg",
            "/pic/user/s/icon.jpg#frag",
            "https://bgm.tv/img/no_icon_subject.png",
            "https://lain.bgm.tv/img/NO_ICON_SUBJECT.PNG?v=2",
        ]
        for url in defaults {
            XCTAssertTrue(BgmWeb.isDefaultAvatarURL(url), "默认占位头像应被识别：\(url)")
        }

        let nonDefaults: [String?] = [
            nil,
            "",
            "   ",
            "https://lain.bgm.tv/pic/user/l/000/12/34/123456.jpg",
            "https://lain.bgm.tv/pic/user/l/000/12/34/123456.jpg?r=12345",
            "https://lain.bgm.tv/pic/user/l/000/12/34/myicon.jpg",
        ]
        for url in nonDefaults {
            XCTAssertFalse(BgmWeb.isDefaultAvatarURL(url), "非默认占位地址不应误判：\(String(describing: url))")
        }
    }

    func testDevAppURLFormatsCanonicalCommunityGadgetPath() {
        XCTAssertEqual(BgmWeb.devAppURL(id: ReactionPollSpec.appId), "https://bgm.tv/dev/app/3792")
    }

    func testMonoAndUserAvatarThumbnailCandidatesAndCanonicalKeys() {
        let crtLarge = "https://lain.bgm.tv/pic/crt/l/ab/cd/12345.jpg"
        let crtCandidates = BgmWeb.thumbnailURLs(for: crtLarge)
        XCTAssertEqual(crtCandidates.first, crtLarge)
        XCTAssertTrue(crtCandidates.contains("https://lain.bgm.tv/r/400/pic/crt/l/ab/cd/12345.jpg"))
        XCTAssertTrue(crtCandidates.contains("https://lain.bgm.tv/r/200/pic/crt/l/ab/cd/12345.jpg"))
        XCTAssertTrue(crtCandidates.contains("https://lain.bgm.tv/r/100/pic/crt/l/ab/cd/12345.jpg"))
        XCTAssertTrue(crtCandidates.contains("https://lain.bgm.tv/r/100x100/pic/crt/l/ab/cd/12345.jpg"))
        XCTAssertTrue(crtCandidates.contains("https://lain.bgm.tv/pic/crt/m/ab/cd/12345.jpg"))
        XCTAssertTrue(crtCandidates.contains("https://lain.bgm.tv/pic/crt/s/ab/cd/12345.jpg"))
        XCTAssertTrue(crtCandidates.contains("https://lain.bgm.tv/pic/crt/g/ab/cd/12345.jpg"))

        // 从列表低清 /r/200 或 /pic/crt/m/ 反向推导出的候选链应与大图一致，便于双向零闪烁垫图。
        XCTAssertEqual(
            BgmWeb.thumbnailURLs(for: "https://lain.bgm.tv/r/200/pic/crt/l/ab/cd/12345.jpg"),
            crtCandidates
        )
        XCTAssertEqual(
            BgmWeb.thumbnailURLs(for: "https://lain.bgm.tv/pic/crt/m/ab/cd/12345.jpg"),
            crtCandidates
        )

        // /pic/person/ 同样生成全档位候选与统一规范键。
        let personLarge = "https://lain.bgm.tv/pic/person/l/11/22/99.jpg"
        let personCandidates = BgmWeb.thumbnailURLs(for: personLarge)
        XCTAssertEqual(personCandidates.first, personLarge)
        XCTAssertTrue(personCandidates.contains("https://lain.bgm.tv/r/200/pic/person/l/11/22/99.jpg"))
        XCTAssertTrue(personCandidates.contains("https://lain.bgm.tv/pic/person/m/11/22/99.jpg"))
        XCTAssertTrue(personCandidates.contains("https://lain.bgm.tv/pic/person/s/11/22/99.jpg"))
        XCTAssertTrue(personCandidates.contains("https://lain.bgm.tv/pic/person/g/11/22/99.jpg"))

        // /pic/user/ 保留查询串（如 ?r=1700000000&hd=1）并生成全档位候选，同时支持 api.bgm.tv 头像端点。
        let userLarge = "https://lain.bgm.tv/pic/user/l/000/12/34/123456.jpg?r=1700000000&hd=1"
        let userCandidates = BgmWeb.thumbnailURLs(for: userLarge)
        XCTAssertEqual(userCandidates.first, userLarge)
        XCTAssertTrue(userCandidates.contains("https://lain.bgm.tv/pic/user/m/000/12/34/123456.jpg?r=1700000000&hd=1"))
        XCTAssertTrue(userCandidates.contains("https://lain.bgm.tv/pic/user/s/000/12/34/123456.jpg?r=1700000000&hd=1"))

        let apiAvatarCandidates = BgmWeb.thumbnailURLs(for: "https://api.bgm.tv/v0/users/sai/avatar?type=large")
        XCTAssertEqual(
            apiAvatarCandidates,
            [
                "https://api.bgm.tv/v0/users/sai/avatar?type=large",
                "https://api.bgm.tv/v0/users/sai/avatar?type=medium",
                "https://api.bgm.tv/v0/users/sai/avatar?type=small",
            ]
        )

        // 规范缓存键跨 /r/{N} 与 /m/ /s/ /g/ 归一至 /l/ 原图键，确保调色板缓存命中。
        for variant in [
            crtLarge,
            "https://lain.bgm.tv/r/200/pic/crt/l/ab/cd/12345.jpg",
            "https://lain.bgm.tv/r/100x100/pic/crt/l/ab/cd/12345.jpg",
            "https://lain.bgm.tv/pic/crt/m/ab/cd/12345.jpg",
            "https://lain.bgm.tv/pic/crt/g/ab/cd/12345.jpg",
        ] {
            XCTAssertEqual(BgmWeb.canonicalCoverKey(for: variant), crtLarge)
        }
        XCTAssertEqual(BgmWeb.canonicalCoverKey(for: "https://lain.bgm.tv/pic/person/m/11/22/99.jpg"), personLarge)
        XCTAssertEqual(
            BgmWeb.canonicalCoverKey(for: "https://lain.bgm.tv/pic/user/m/000/12/34/123456.jpg?r=1700000000&hd=1"),
            userLarge
        )

        // portraitURL：列表 .auto 保留原缩略档位，详情 .large/.original 升级至高清 /l/。
        XCTAssertEqual(
            BgmWeb.portraitURL(for: "https://lain.bgm.tv/r/200/pic/crt/l/ab/cd/12345.jpg", quality: .auto),
            "https://lain.bgm.tv/r/200/pic/crt/l/ab/cd/12345.jpg"
        )
        XCTAssertEqual(
            BgmWeb.portraitURL(for: "https://lain.bgm.tv/r/200/pic/crt/l/ab/cd/12345.jpg", quality: .large),
            crtLarge
        )
        XCTAssertEqual(
            BgmWeb.portraitURL(for: "https://lain.bgm.tv/pic/crt/m/ab/cd/12345.jpg", quality: .large),
            crtLarge
        )
        XCTAssertEqual(
            BgmWeb.portraitURL(for: "https://lain.bgm.tv/pic/user/m/000/12/34/123456.jpg?r=1700000000&hd=1", quality: .large),
            userLarge
        )
        XCTAssertEqual(
            BgmWeb.portraitURL(for: "https://api.bgm.tv/v0/users/sai/avatar?type=medium", quality: .large),
            "https://api.bgm.tv/v0/users/sai/avatar?type=large"
        )
    }

    func testOriginalImageURLUpgradesBangumiResizedAndLegacyVariantsWithoutAlteringExternalHosts() {
        XCTAssertEqual(
            BgmWeb.originalImageURL(for: "https://lain.bgm.tv/r/200/pic/cover/l/ab/cd/12345.jpg"),
            "https://lain.bgm.tv/pic/cover/l/ab/cd/12345.jpg"
        )
        XCTAssertEqual(
            BgmWeb.originalImageURL(for: "http://lain.bgm.tv/pic/cover/m/ab/cd/12345.jpg"),
            "https://lain.bgm.tv/pic/cover/l/ab/cd/12345.jpg"
        )
        XCTAssertEqual(
            BgmWeb.originalImageURL(for: "https://lain.bgm.tv/r/400/pic/photo/l/ef/gh/67890.jpg"),
            "https://lain.bgm.tv/pic/photo/l/ef/gh/67890.jpg"
        )
        XCTAssertEqual(
            BgmWeb.originalImageURL(for: "https://lain.bgm.tv/pic/photo/m/ef/gh/67890.jpg"),
            "https://lain.bgm.tv/pic/photo/l/ef/gh/67890.jpg"
        )
        XCTAssertEqual(
            BgmWeb.originalImageURL(for: "https://lain.bgm.tv/r/100x100/pic/crt/s/11/22/33.jpg"),
            "https://lain.bgm.tv/pic/crt/l/11/22/33.jpg"
        )
        XCTAssertEqual(
            BgmWeb.originalImageURL(for: "https://api.bgm.tv/v0/users/sai/avatar?type=small"),
            "https://api.bgm.tv/v0/users/sai/avatar?type=large"
        )
        // External image URLs must remain untouched even if their path contains `/r/200/`
        XCTAssertEqual(
            BgmWeb.originalImageURL(for: "https://cdn.example.com/r/200/pic/cover/l/external.png"),
            "https://cdn.example.com/r/200/pic/cover/l/external.png"
        )
    }
}
