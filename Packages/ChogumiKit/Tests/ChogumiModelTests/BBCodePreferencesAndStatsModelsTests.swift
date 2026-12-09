import ChogumiModel
import Foundation
import XCTest

final class BBCodePreferencesAndStatsModelsTests: XCTestCase {
    // MARK: - SmileyCatalog

    func testSmileyCatalogFamiliesPathsMissingAndKaomoji() {
        XCTAssertEqual(SmileyCatalog.entry(of: "bgm01")?.remotePath, "bgm/01.png")
        XCTAssertEqual(SmileyCatalog.entry(of: "bgm11")?.remotePath, "bgm/11.gif")
        XCTAssertEqual(SmileyCatalog.entry(of: "bgm23")?.remotePath, "bgm/23.gif")
        XCTAssertEqual(SmileyCatalog.entry(of: "bgm24")?.remotePath, "tv/01.gif")
        XCTAssertEqual(SmileyCatalog.entry(of: "bgm38")?.remotePath, "tv/15.gif")
        XCTAssertEqual(SmileyCatalog.entry(of: "bgm125")?.remotePath, "tv/102.gif")
        XCTAssertNil(SmileyCatalog.entry(of: "bgm126"))

        XCTAssertEqual(SmileyCatalog.entry(of: "bgm200")?.remotePath, "tv_vs/bgm_200.png")
        XCTAssertEqual(SmileyCatalog.entry(of: "bgm500")?.remotePath, "tv_500/bgm_500.gif")
        XCTAssertEqual(SmileyCatalog.entry(of: "bgm502")?.remotePath, "tv_500/bgm_502.png")

        XCTAssertEqual(SmileyCatalog.entry(of: "musume_01")?.remotePath, "musume/musume_01.gif")
        XCTAssertNil(SmileyCatalog.entry(of: "musume_97"))
        XCTAssertNil(SmileyCatalog.entry(of: "musume_98"))
        XCTAssertEqual(SmileyCatalog.entry(of: "blake_97")?.remotePath, "blake/blake_97.gif")
        XCTAssertEqual(SmileyCatalog.codes(of: .musume).count, 116)
        XCTAssertEqual(SmileyCatalog.codes(of: .blake).count, 118)
        XCTAssertEqual(SmileyCatalog.name(of: "musume_01"), "Bits")
        XCTAssertEqual(SmileyCatalog.name(of: "blake_118"), "主意")
        XCTAssertNil(SmileyCatalog.name(of: "bgm38"))

        // 颜文字区分大小写与宽度比
        XCTAssertEqual(SmileyCatalog.entry(of: "=w=")?.remotePath, "2.gif")
        XCTAssertEqual(SmileyCatalog.entry(of: "=W=")?.remotePath, "7.gif")
        XCTAssertNil(SmileyCatalog.detectBare("=z="))
        XCTAssertEqual(SmileyCatalog.widthRatio(of: "TAT"), 33.0 / 21.0, accuracy: 0.001)
        XCTAssertEqual(SmileyCatalog.widthRatio(of: "=.,="), 1.0, accuracy: 0.001)

        // 缩放档位：bgm124/125 虽然原生 42px，仍归入 small
        XCTAssertEqual(SmileyCatalog.scale(of: "bgm124"), .small)
        XCTAssertEqual(SmileyCatalog.scale(of: "musume_01"), .large)

        // 贴贴正反映射
        XCTAssertEqual(SmileyCatalog.code(ofReaction: 54), "bgm38")
        XCTAssertEqual(SmileyCatalog.reaction(ofCode: "(BGM38)"), 54)
        XCTAssertEqual(SmileyCatalog.code(fromImagePath: "/img/smiles/tv/15.gif?v=2"), "bgm38")
        XCTAssertEqual(SmileyCatalog.code(fromImagePath: "https://lain.bgm.tv/img/smiles/2.gif"), "=w=")
    }

    // MARK: - BBCodeParser & Helpers

    func testBBCodeParserHealingNestingCodeAndLists() {
        // 交叠标签治愈：[s][mask]abc[/s][/mask]
        let overlap = BBCodeParser.parse("[s][mask]abc[/s][/mask]")
        XCTAssertEqual(overlap.nodes, [.strike([.mask([.text("abc")])])])

        // 手误闭合标签治愈：[color=red]hi[/size] tail
        let typo = BBCodeParser.parse("[color=red]hi[/size] tail")
        XCTAssertEqual(typo.nodes, [.color("red", [.text("hi")]), .text(" tail")])

        // [code] 逐字捕获不解析内部标签
        let code = BBCodeParser.parse("[code][b]raw[/b] (bgm38)[/code]")
        XCTAssertEqual(code.nodes, [.codeBlock("[b]raw[/b] (bgm38)")])

        // 中文方括号与未闭合未知标签按字面文本保留，且不触发指数回溯
        let wiki = String(repeating: "[foo]", count: 30) + "[动画]"
        let parsedWiki = BBCodeParser.parse(wiki)
        XCTAssertEqual(parsedWiki.nodes, [.text(wiki)])

        // [subject=12] 生成语义节点，[url][img] 传递 link，[img]/img/smiles 归一为 smiley
        let rich = BBCodeParser.parse("[subject=42]测试[/subject][url=https://a.com][img=200,100]a/b.jpg[/img][/url][img]/img/smiles/tv/15.gif[/img]")
        XCTAssertEqual(
            rich.nodes,
            [
                .subjectLink(42, [.text("测试")]),
                .url("https://a.com", [.image(source: "a/b.jpg", width: 200, height: 100, link: "https://a.com")]),
                .smiley("bgm38"),
            ]
        )

        // [list] 与 interactiveLists（跳过 quote 内列表）
        let listSource = "[quote][list][*]quoted[/list][/quote]\n[list]\n[*]第一项\n[*]第二项\n[/list]"
        let interactive = BBCodeParser.interactiveLists(listSource)
        XCTAssertEqual(interactive.count, 1)
        XCTAssertEqual(interactive[0].items, [[.text("第一项")], [.text("第二项")]])
        XCTAssertEqual(String(listSource[interactive[0].range]), "[list]\n[*]第一项\n[*]第二项\n[/list]")

        // literal / literalText 往返并保护标记起点
        let rawLiteral = "[b]x[/b] (bgm38) (=w=) [*] &nbsp; [动画]"
        let escaped = BBCodeParser.literal(rawLiteral)
        XCTAssertEqual(BBCodeParser.parse(escaped).nodes, [.text(escaped)])
        XCTAssertEqual(BBCodeParser.literalText(escaped), rawLiteral)
        XCTAssertFalse(escaped.contains("[\u{2060}动画]"))

        // excerptOf：剥离截断半标签、遮罩剧透、去掉图片和表情
        let excerpt = excerptOf("前文[mask]核心剧透[/mask](bgm38)[img]a.jpg[/img]\n后文[url=https://ex")
        XCTAssertEqual(excerpt, "前文██ 后文")
    }

    func testBBCodeParserHandlesMalformedDelimitersInLinearTime() {
        let count = 20_000
        let unmatchedBrackets = String(repeating: "[", count: count)
        let unmatchedClosers = String(repeating: "[/", count: count / 2)
        let unmatchedParens = String(repeating: "(", count: count)
        let nestedAttrs = String(repeating: "[b=", count: count / 3) + "]"
        let nestedParens = String(repeating: "(", count: count) + ")"

        let start = ContinuousClock.now

        XCTAssertEqual(BBCodeParser.parse(unmatchedBrackets).nodes, [.text(unmatchedBrackets)])
        XCTAssertEqual(BBCodeParser.literal(unmatchedBrackets), unmatchedBrackets)
        XCTAssertEqual(BBCodeParser.parse(unmatchedClosers).nodes, [.text(unmatchedClosers)])
        XCTAssertEqual(BBCodeParser.literal(unmatchedClosers), unmatchedClosers)
        XCTAssertEqual(BBCodeParser.parse(unmatchedParens).nodes, [.text(unmatchedParens)])
        XCTAssertEqual(BBCodeParser.literal(unmatchedParens), unmatchedParens)
        XCTAssertEqual(BBCodeParser.parse(nestedParens).nodes, [.text(nestedParens)])
        XCTAssertEqual(BBCodeParser.literal(nestedParens), nestedParens)
        let escapedAttrs = BBCodeParser.literal(nestedAttrs)
        XCTAssertEqual(BBCodeParser.literalText(escapedAttrs), nestedAttrs)
        XCTAssertEqual(BBCodeParser.parse(escapedAttrs).nodes, [.text(escapedAttrs)])

        let elapsed = ContinuousClock.now - start
        XCTAssertLessThan(elapsed, .seconds(1), "畸形未闭合分隔符退化为平方级扫描：耗时 \(elapsed)")

        // 验证 [url=...] 含尾部方括号与嵌套括号表情语义不变
        let urlBracket = BBCodeParser.parse("[url=https://example.com/a[1]]文本[/url]((bgm38))")
        XCTAssertEqual(
            urlBracket.nodes,
            [
                .url("https://example.com/a[1]", [.text("文本")]),
                .text("("),
                .smiley("bgm38"),
                .text(")"),
            ]
        )
    }

    func testUnclosedPairedAndImageTagsFallbackToLiteralWithoutSwallowingBody() {
        let reply = """
        感谢反馈，逐条回复一下：

        1. [mask] 里嵌套 [img] 只显示 [图片]：确认是问题
        2. 第二条回复
        3. 第三条回复
        4. 第四条回复
        """
        let replyAst = BBCodeParser.parse(reply)
        let hasMaskOrImage = replyAst.nodes.contains { node in
            if case .mask = node { return true }
            if case .image = node { return true }
            return false
        }
        XCTAssertFalse(hasMaskOrImage, "未闭合的 [mask] / [img] 不得吞掉后续正文：\(replyAst.nodes)")
        XCTAssertEqual(replyAst.plainText, reply)

        for sample in [
            "关于 [img] 的说明\n第二行",
            "关于 [photo=123] 的说明\n第二行",
            "关于 [mask] 的说明\n第二行",
            "关于 [url=https://bgm.tv] 的说明\n第二行",
            "关于 [user=alice] 的说明\n第二行",
            "关于 [subject=12] 的说明\n第二行",
        ] {
            let ast = BBCodeParser.parse(sample)
            XCTAssertEqual(ast.nodes, [.text(sample)], "\(sample) 必须完整保留为字面文本")
        }

        // 前文有未闭合 [mask]/[img]，后文有真实闭合 [img]：前文保字面，后文正常成图
        let multiline = "1. [mask] 里嵌套 [img] 只显示 [图片]\n2. 附图：[img]https://example.invalid/real.png[/img]\n3. 结束"
        let multiAst = BBCodeParser.parse(multiline)
        let multiImages = multiAst.nodes.compactMap { node -> String? in
            if case .image(let src, _, _, _) = node { return src }
            return nil
        }
        XCTAssertEqual(multiImages, ["https://example.invalid/real.png"])
        XCTAssertFalse(multiAst.nodes.contains { if case .mask = $0 { return true }; return false })
        XCTAssertTrue(multiAst.plainText.contains("1. [mask] 里嵌套 [img] 只显示 [图片]"))
        XCTAssertTrue(multiAst.plainText.contains("3. 结束"))

        // 多余未闭合 [mask] 后跟闭合 [mask]...[/mask]，闭合后正文不被吞入遮罩
        let extraMask = "1. [mask] 说明\n2. [mask]真剧透[/mask]\n3. 后文"
        let extraMaskAst = BBCodeParser.parse(extraMask)
        XCTAssertEqual(extraMaskAst.nodes.last, .text("\n3. 后文"))

        // [img] 首尾换行裁剪后仍成图；正文跨行、夹杂闭合标签或同名开标签退回字面
        let trimmedNewlineImg = BBCodeParser.parse("[img]\nhttps://example.invalid/trimmed.png\n[/img]")
        XCTAssertEqual(trimmedNewlineImg.nodes, [.image(source: "https://example.invalid/trimmed.png", width: nil, height: nil, link: nil)])

        let multilineImg = BBCodeParser.parse("[img]第一行\n第二行[/img]")
        XCTAssertFalse(multilineImg.nodes.contains { if case .image = $0 { return true }; return false })
        XCTAssertTrue(multilineImg.plainText.contains("[img]第一行\n第二行"))

        let imgWithClose = BBCodeParser.parse("[img]前[b]粗[/b][/img]")
        XCTAssertFalse(imgWithClose.nodes.contains { if case .image = $0 { return true }; return false })
        XCTAssertTrue(imgWithClose.nodes.contains(.bold([.text("粗")])))

        let nestedOpen = BBCodeParser.parse("[img]说明[IMG=120,80]https://example.invalid/real.png[/img]")
        XCTAssertEqual(
            nestedOpen.nodes,
            [
                .text("[img]说明"),
                .image(source: "https://example.invalid/real.png", width: 120, height: 80, link: nil),
            ]
        )

        // 对抗样本：2 万个重复未闭合 [img] / [photo] 后接合法尾图，零平方级后缀拷贝
        let repeatCount = 20_000
        let heavyImg = String(repeating: "[img]", count: repeatCount) + "https://example.invalid/a.png[/img]"
        let heavyPhoto = String(repeating: "[photo]", count: repeatCount) + "d6/c4/xxx.jpg[/photo]"
        _ = BBCodeParser.parse("[img]warmup[/img]")
        let clockStart = ContinuousClock.now
        let heavyImgAst = BBCodeParser.parse(heavyImg)
        let heavyPhotoAst = BBCodeParser.parse(heavyPhoto)
        let heavyElapsed = ContinuousClock.now - clockStart
        XCTAssertEqual(
            heavyImgAst.nodes,
            [
                .text(String(repeating: "[img]", count: repeatCount - 1)),
                .image(source: "https://example.invalid/a.png", width: nil, height: nil, link: nil),
            ]
        )
        XCTAssertEqual(
            heavyPhotoAst.nodes,
            [
                .text(String(repeating: "[photo]", count: repeatCount - 1)),
                .image(source: "d6/c4/xxx.jpg", width: nil, height: nil, link: nil),
            ]
        )
        XCTAssertLessThan(heavyElapsed, .milliseconds(800), "重复未闭合 img/photo 解析耗时过长：\(heavyElapsed)")
    }

    func testBBCodeParserPreservesSingleMaskAcrossMixedTextSmallLargeSmileysBMOAndImages() {
        let source = "[mask]文字(bgm38)(bgm101)(musume_06)(bmoCAIAlgEQ)[img]https://bgm.tv/pic/cover/l/01.jpg[/img][img]/img/smiles/tv/15.gif[/img][photo]d6/c4/02.jpg[/photo]后文[/mask]"
        let ast = BBCodeParser.parse(source)
        XCTAssertEqual(
            ast.nodes,
            [
                .mask([
                    .text("文字"),
                    .smiley("bgm38"),
                    .smiley("bgm101"),
                    .smiley("musume_06"),
                    .text("(bmoCAIAlgEQ)"),
                    .image(source: "https://bgm.tv/pic/cover/l/01.jpg", width: nil, height: nil, link: nil),
                    .smiley("bgm38"),
                    .image(source: "d6/c4/02.jpg", width: nil, height: nil, link: nil),
                    .text("后文"),
                ]),
            ]
        )
    }

    func testBBCodeTextEditAndQuoteTargets() {
        let edit = BBCodeTextEdit(text: "hello world", selectionStart: 11, selectionEnd: 6)
        XCTAssertEqual(edit.selected, "world")
        let wrapped = edit.wrap(with: .bold)
        XCTAssertEqual(wrapped.text, "hello [b]world[/b]")
        XCTAssertEqual(wrapped.selectionStart, wrapped.text.count)

        let emptyWrap = BBCodeTextEdit(text: "hi ", selectionStart: 3, selectionEnd: 3).wrap(with: .mask)
        XCTAssertEqual(emptyWrap.text, "hi [mask][/mask]")
        XCTAssertEqual(emptyWrap.selectionStart, 9)

        let quoted = quoteOf(author: "Alice", content: "[quote][b]Old[/b] 说: hi[/quote]第一句 正文")
        let split = splitLeadingQuote(quoted + "回复内容")
        XCTAssertEqual(split.quote?.author, "Alice")
        XCTAssertEqual(split.quote?.excerpt, "第一句 正文")
        XCTAssertEqual(split.body, "回复内容")
        XCTAssertEqual(floorCopyTextOf(quoted + "[b]回复[/b]"), "回复")

        let posts = [
            QuotablePost(id: 1, threadId: 1, author: "Alice", content: "大家好这是一段正文"),
            QuotablePost(id: 2, threadId: 1, author: "Bob", content: "大家好这是一段正文"),
            QuotablePost(id: 3, threadId: 1, author: "Carol", content: "[quote][b]Alice[/b] 说: 大家好这是...[/quote]\n同意"),
            QuotablePost(id: 4, threadId: 1, author: "Dave", content: "[quote][b]未知旧昵称[/b] 说: 大家好这是[/quote]\n也同意"),
            QuotablePost(id: 5, threadId: 10, author: "Eve", content: "[quote][b]Nobody[/b] 说: 大家好这是[/quote]\n跨串引用"),
        ]
        let targets = resolveQuoteTargets(posts)
        XCTAssertEqual(targets[3], 1)
        XCTAssertEqual(targets[4], 2)
        XCTAssertEqual(targets[5], 2)
    }

    func testQuoteOfPreservesMaskTagsAcrossPlainNestedAndTruncatedSpoilersAndResolvesTarget() {
        let spoilerPost = "结局是 [mask][b]镜莲华真相[/b][/mask] 太刀了"
        let spoilerQuote = quoteOf(author: "Alice", content: spoilerPost)
        XCTAssertEqual(spoilerQuote, "[quote][b]Alice[/b] 说: 结局是 [mask]镜莲华真相[/mask] 太刀了[/quote]\n")

        let prefix75 = String(repeating: "あ", count: 75)
        let longSpoilerPost = "\(prefix75)[mask]一二三四五六七八九十[/mask]后续"
        let truncatedQuote = quoteOf(author: "Bob", content: longSpoilerPost)
        XCTAssertEqual(truncatedQuote, "[quote][b]Bob[/b] 说: \(prefix75)[mask]一二三四五[/mask]...[/quote]\n")

        let unclosedQuote = quoteOf(author: "Carol", content: "小心 [mask]未闭合剧透")
        XCTAssertEqual(unclosedQuote, "[quote][b]Carol[/b] 说: 小心 [mask]未闭合剧透[/mask][/quote]\n")

        let threadPosts = [
            QuotablePost(id: 10, threadId: 1, author: "Alice", content: spoilerPost),
            QuotablePost(id: 11, threadId: 1, author: "Bob", content: longSpoilerPost),
            QuotablePost(id: 12, threadId: 1, author: "Dave", content: spoilerQuote + "附议"),
            QuotablePost(id: 13, threadId: 1, author: "Eve", content: truncatedQuote + "同感"),
        ]
        let resolved = resolveQuoteTargets(threadPosts)
        XCTAssertEqual(resolved[12], 10)
        XCTAssertEqual(resolved[13], 11)
    }

    // MARK: - Preferences, InAppRoute, Progress Sorting & Career Stats

    func testAppFeaturesAndInAppRouteIndexTargets() {
        XCTAssertEqual(
            appFeatures(mode: .focus, showPublicRatings: true, showCoverScores: true, showFriendMarks: true),
            AppFeatures(community: false, publicRatings: true, coverScores: true, friendMarks: false)
        )
        XCTAssertEqual(
            appFeatures(mode: .full, showPublicRatings: false, showCoverScores: true, showFriendMarks: true),
            AppFeatures(community: true, publicRatings: false, coverScores: false, friendMarks: true)
        )
        XCTAssertEqual(ToWatchLimit.coerceOr(12), 12)
        XCTAssertEqual(ToWatchLimit.coerceOr(99), ToWatchLimit.default)

        XCTAssertEqual(indexTargetOf(.subject(id: 10)), IndexTarget(category: .subject, id: 10))
        XCTAssertEqual(indexTargetOf(.mono(type: .character, id: 2)), IndexTarget(category: .character, id: 2))
        XCTAssertEqual(indexTargetOf(.topic(type: .group, id: 9, focusPostId: 3)), IndexTarget(category: .groupTopic, id: 9))
        XCTAssertNil(indexTargetOf(.index(id: 1)))
        XCTAssertNil(indexTargetOf(.user(userKey: "sai")))
    }

    func testProgressSortingFilteringAndCommitClock() {
        let today = BangumiSite.CalendarDay(year: 2026, month: 11, day: 25)
        let s1 = SubjectBo(id: 1, type: .anime, name: "B", nameCn: "星际牛仔", date: "1998-04-03", ratingScore: 9.1)
        let s2 = SubjectBo(id: 2, type: .anime, name: "A", nameCn: "阿基拉", date: "1988-07-16", ratingScore: 0)
        let s3 = SubjectBo(id: 3, type: .anime, name: "C", nameCn: "魔法少女小圆", date: "2011-01-07", ratingScore: 8.7)
        let c1 = UserCollectionBo(subjectId: 1, subjectType: .anime, type: .done, rate: 10, tags: ["科幻", "经典"], updatedAtMillis: 100, subject: s1)
        let c2 = UserCollectionBo(subjectId: 2, subjectType: .anime, type: .doing, rate: 0, tags: ["科幻"], updatedAtMillis: 200, subject: s2)
        let c3 = UserCollectionBo(subjectId: 3, subjectType: .anime, type: .done, rate: 9, tags: ["治愈"], updatedAtMillis: 150, subject: s3)

        // 最近操作结合 latestWatchedAt
        let byRecent = sortProgress(
            items: [c1, c2, c3],
            order: ProgressOrder(sort: .recent),
            today: today,
            latestWatchedAt: [1: 500],
            episodes: [:]
        )
        XCTAssertEqual(byRecent.map(\.subjectId), [1, 2, 3])

        // 未评分项无论升序降序都在末尾
        let byPublicAsc = sortProgress(
            items: [c1, c2, c3],
            order: ProgressOrder(sort: .publicRating, reversed: true),
            today: today,
            latestWatchedAt: [:],
            episodes: [:]
        )
        XCTAssertEqual(byPublicAsc.map(\.subjectId), [3, 1, 2])

        // 名称排序默认按拼音 A→Z（阿基拉 < 魔法少女小圆 < 星际牛仔）
        let byTitle = sortProgress(
            items: [c1, c2, c3],
            order: ProgressOrder(sort: .title),
            today: today,
            latestWatchedAt: [:],
            episodes: [:]
        )
        XCTAssertEqual(byTitle.map(\.subjectId), [2, 3, 1])

        // 书籍不允许 latestAired，关闭大众评分不允许 publicRating
        XCTAssertEqual(ProgressOrder(sort: .latestAired).on(type: .book, publicRatings: true).sort, .recent)
        XCTAssertEqual(ProgressOrder(sort: .publicRating).on(type: .anime, publicRatings: false).sort, .recent)

        // 空章节列表视作已就绪，nil 视作加载中/失败
        XCTAssertEqual(episodeDataState(subjectType: .anime, episodes: [], watchStates: [:], loadFailed: false), .ready)
        XCTAssertEqual(episodeDataState(subjectType: .anime, episodes: nil, watchStates: [:], loadFailed: true), .failed)
        XCTAssertEqual(episodeDataState(subjectType: .book, episodes: nil, watchStates: nil, loadFailed: true), .ready)

        // 标签筛选与面板置顶
        let tagOptions = availableProgressTags(collections: [c1, c2, c3], latestWatchedAt: [:])
        XCTAssertEqual(tagOptions.first?.key, "科幻")
        XCTAssertEqual(tagOptions.first?.count, 2)
        let pinned = progressPanelTags(options: tagOptions, pinned: ["治愈"])
        XCTAssertEqual(pinned.first?.key, "治愈")
        XCTAssertTrue(matchesTagFilter(tags: ["科幻"], selected: ["治愈", "科幻"]))

        // CommitClock 剩余比例
        XCTAssertEqual(CommitClock.remainingFraction(commitAtNanos: 2_000, nowNanos: 1_500, windowNanos: 1_000), 0.5, accuracy: 0.001)
        XCTAssertEqual(CommitClock.remainingFraction(commitAtNanos: 1_000, nowNanos: 1_500, windowNanos: 1_000), 0.0, accuracy: 0.001)
    }

    func testCareerStatisticsWatchRhythmAndStatsLayout() {
        let subjects = (1...5).map { idx in
            SubjectBo(
                id: idx,
                type: .anime,
                name: "Anime \(idx)",
                nameCn: "作品 \(idx)",
                date: "202\(idx)-04-01",
                imageLarge: "https://lain.bgm.tv/pic/cover/l/a\(idx).jpg",
                ratingScore: 8.0,
                ratingRank: idx * 50,
                collectionTotal: idx * 1000,
                eps: idx == 1 ? 12 : 24,
                metaTags: ["TV"],
                tags: [TagBo(name: "SF", count: 100), TagBo(name: "日常", count: 50)]
            )
        }
        let collections = subjects.enumerated().map { offset, subject in
            UserCollectionBo(
                subjectId: subject.id,
                subjectType: .anime,
                type: offset == 4 ? .dropped : .done,
                rate: 9,
                epStatus: 12,
                updatedAtMillis: BangumiSite.CalendarDay(year: 2026, month: 5, day: 10 + offset).startOfDayMillis,
                subject: subject
            )
        }

        // 构造批量补标（同一秒 5 集）+ 2 条正常夜间追更记录
        let batchBaseMillis = BangumiSite.CalendarDay(year: 2026, month: 5, day: 1).startOfDayMillis + 36_000_000
        let night1 = BangumiSite.CalendarDay(year: 2026, month: 5, day: 2).startOfDayMillis + 23 * 3_600_000
        let night2 = BangumiSite.CalendarDay(year: 2026, month: 5, day: 3).startOfDayMillis + 23 * 3_600_000
        let marks = EpisodeMarks(
            bySubject: [
                1: (0..<5).map { _ in EpisodeMark(markedAtMillis: batchBaseMillis, airdate: nil) }
                    + [
                        EpisodeMark(markedAtMillis: night1, airdate: BangumiSite.CalendarDay(year: 2026, month: 5, day: 2)),
                        EpisodeMark(markedAtMillis: night2, airdate: BangumiSite.CalendarDay(year: 2026, month: 5, day: 3)),
                    ]
            ],
            timeZone: BangumiSite.bangumiTimeZone
        )

        let lineups: [Int: SubjectLineup] = [
            1: SubjectLineup(
                voiceActors: [LineupName(id: 99, name: "CV A", avatarURL: nil)],
                studios: [LineupName(id: 88, name: "Studio X", avatarURL: nil)]
            )
        ]

        let stats = StatisticsInput(
            collections: collections,
            watchedMainEpisodes: [1: 12, 2: 24],
            episodesApproximate: false,
            currentYear: 2026,
            episodeMarks: marks,
            lineups: lineups
        ).calculateCollectionStatistics()

        XCTAssertEqual(stats.totalCount, 5)
        XCTAssertEqual(stats.finishRate, 80)
        XCTAssertEqual(stats.ratingVerdict?.ratedCount, 5)
        XCTAssertEqual(stats.ratingVerdict?.gap, 1.0)
        XCTAssertEqual(stats.lengthDistribution, LengthDistribution(upTo13: 1, from14To26: 4, from27To52: 0, over52: 0))
        XCTAssertEqual(stats.episodeProgress, 36)
        XCTAssertEqual(stats.watchTime, WatchTime(minutes: 36 * 24, estimated: true))
        XCTAssertEqual(stats.genreCounts.first?.count, 5)
        XCTAssertEqual(stats.rhythm?.nightShare, 100)
        XCTAssertEqual(stats.rhythm?.chaseShare, 100)
        XCTAssertEqual(stats.rhythm?.rings.first?.longestStreak, 3)
        XCTAssertEqual(stats.lineup?.voiceActors.first?.name.name, "CV A")
        XCTAssertEqual(ringLevelOf(episodes: 0), 0)
        XCTAssertEqual(ringLevelOf(episodes: 9), 4)

        // StatsModule 布局增删排、恢复隐藏与合法画法切换
        var layout = defaultStatsLayout()
        XCTAssertEqual(layout.count, 7)
        layout = layout.withStatsModule(StatsModule(id: "", data: .controversy, drawing: .controversyDial, name: "争议"), isNew: true)
        XCTAssertEqual(layout.last?.id, "module:1")
        layout = layout.withoutStatsModule(id: "default:RATING")
        XCTAssertTrue(layout.first(where: { $0.id == "default:RATING" })?.hidden == true)
        layout = layout.restoringStatsModule(id: "default:RATING")
        XCTAssertTrue(layout.first(where: { $0.id == "default:RATING" })?.hidden == false)

        // 合法画法切换生效，跨维度非法画法被忽略
        layout = layout.withStatsDrawing(id: "default:RATING", drawing: .ratingDots)
        XCTAssertEqual(layout.first(where: { $0.id == "default:RATING" })?.drawing, .ratingDots)
        layout = layout.withStatsDrawing(id: "default:RATING", drawing: .controversyDial)
        XCTAssertEqual(layout.first(where: { $0.id == "default:RATING" })?.drawing, .ratingDots)

        // availableStatsData 准确反映可绘制维度集合
        let sampleSubject = SubjectBo(
            id: 99,
            type: .anime,
            name: "Sample",
            nameCn: "示例",
            ratingScore: 8.5,
            ratingCounts: [5, 5, 5, 5, 10, 20, 40, 80, 90, 60],
            collectionCollect: 300,
            tags: [TagBo(name: "奇幻", count: 40)]
        )
        let subjectStats = subjectStatsOf(
            input: SubjectStatsInput(subject: sampleSubject, split: nil, myRate: 0, episodes: [], watchStates: [:], series: nil),
            today: BangumiSite.CalendarDay(year: 2026, month: 11, day: 30),
            nowMillis: 0
        )
        let available = availableStatsData(stats: subjectStats, hasSeries: true, hasRecommendations: false)
        XCTAssertTrue(available.contains(.rating))
        XCTAssertTrue(available.contains(.controversy))
        XCTAssertTrue(available.contains(.collection))
        XCTAssertTrue(available.contains(.tags))
        XCTAssertTrue(available.contains(.series))
        XCTAssertFalse(available.contains(.recommendations))
        XCTAssertFalse(available.contains(.statusRating))
    }

    func testCareerPortraitAndPersonaClassificationInModel() {
        let strictVerdict = RatingVerdict(ratedCount: 10, myAverage: 7.0, publicAverage: 7.5, gap: -0.5)
        let evenVerdict = RatingVerdict(ratedCount: 10, myAverage: 7.5, publicAverage: 7.5, gap: 0.02)
        let lenientVerdict = RatingVerdict(ratedCount: 10, myAverage: 8.1, publicAverage: 7.5, gap: 0.6)

        XCTAssertEqual(TasteLean.of(gap: -0.06), .stricter)
        XCTAssertEqual(TasteLean.of(gap: 0.0), .same)
        XCTAssertEqual(TasteLean.of(gap: 0.06), .lenient)

        XCTAssertEqual(
            CareerPortrait.classifyPersona(totalCount: 9, topType: .anime, topGenre: "科幻", ratingVerdict: strictVerdict).trait,
            .newcomer
        )
        XCTAssertEqual(
            CareerPortrait.classifyPersona(totalCount: 10, topType: .anime, topGenre: "科幻", ratingVerdict: strictVerdict).trait,
            .strict
        )
        XCTAssertEqual(
            CareerPortrait.classifyPersona(totalCount: 10, topType: .anime, topGenre: "科幻", ratingVerdict: evenVerdict).trait,
            .even
        )
        XCTAssertEqual(
            CareerPortrait.classifyPersona(totalCount: 10, topType: .anime, topGenre: "科幻", ratingVerdict: lenientVerdict).trait,
            .lenient
        )
        XCTAssertNil(
            CareerPortrait.classifyPersona(totalCount: 10, topType: .anime, topGenre: "科幻", ratingVerdict: nil).trait
        )

        let derived = CareerPortrait.derive(
            counts: [.anime: [.done: 12, .doing: 3], .book: [.done: 4]],
            overall: CollectionStatistics(
                totalCount: 19,
                ratedCount: 10,
                averageRating: 7.0,
                genreCounts: [
                    RankedStatistic(label: "科幻", count: 8),
                    RankedStatistic(label: "悬疑", count: 5),
                    RankedStatistic(label: "治愈", count: 4),
                    RankedStatistic(label: "日常", count: 2),
                ],
                ratingVerdict: strictVerdict
            ),
            byType: [.anime: CollectionStatistics(genreCounts: [RankedStatistic(label: "科幻", count: 8)])],
            covers: [],
            publicRatings: false
        )
        XCTAssertEqual(derived?.openType, .anime)
        XCTAssertEqual(derived?.portrait.done, 16)
        XCTAssertEqual(derived?.portrait.doing, 3)
        XCTAssertNil(derived?.portrait.publicGap)
        XCTAssertNil(derived?.portrait.persona.trait)
        XCTAssertEqual(derived?.portrait.likes, ["科幻", "悬疑", "治愈"])
    }
}
