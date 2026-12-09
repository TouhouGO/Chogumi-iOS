import ChogumiModel
import SwiftUI

/// 生涯故事专属艺术稿视觉令牌（16 章固定配色、海报字号与 402×874 参考画布比例）。
///
/// 全应用 16 个故事章节仅允许从此文件读取颜色与字体，严禁在 `Chapters/` 中散写色值或 `Font.system(size:)`；
/// 本文件按负责人拍板作为艺术稿例外单独登记于 `tools/guards/check_ui_tokens.py` 白名单。
enum CareerStoryTheme {
    // MARK: - 参考画布（402 × 874pt，iPhone 17 Pro）

    static let referenceWidth: CGFloat = 402
    static let referenceHeight: CGFloat = 874
    static let referenceStatusBarHeight: CGFloat = 54
    static let referenceHomeHeight: CGFloat = 34

    // MARK: - 外壳通用色与材质

    static let stageBackdrop = hex(0x000000)
    static let pauseBadgeFill = Color(red: 0, green: 0, blue: 0, opacity: 0.35)
    static let pauseBadgeIcon = hex(0xFFFFFF)
    static let coverFallbackDark = hex(0x1B1B1F)
    static let coverHairlineBorder = Color(red: 1, green: 1, blue: 1, opacity: 0.12)

    // MARK: - 01 片头 Midnight Flyer

    enum Opening {
        static let background = hex(0x030303)
        static let chrome = hex(0xF2F0EB)
        static let ink = hex(0xF2F0EB)
        static let secondary = hex(0x8E8E8E)
        static let shelfRail = hex(0x1D1D1D)
        static let cartTop = hex(0x3A3A3E)
        static let cartBottom = hex(0x232326)
        static let cartNotch = hex(0x151517)
        static let vinylGrooveDark = hex(0x202022)
        static let vinylGrooveLight = hex(0x2C2C2F)
        static let vinylCenter = hex(0xC8503C)
        static let vinylRim = hex(0x151517)
        static let domainBarFill = Color(red: 1, green: 1, blue: 1, opacity: 0.08)
        static let domainBarStroke = Color(red: 1, green: 1, blue: 1, opacity: 0.14)
        static let domainSelectedFill = Color(red: 1, green: 1, blue: 1, opacity: 0.16)
        static let spinePalette: [Color] = [
            hex(0x5D6322), hex(0xA6841E), hex(0xC8503C), hex(0x2E4057), hex(0x8E9440),
            hex(0x6B3E26), hex(0x3D5A4C), hex(0x9C2F2F), hex(0xB98B2E), hex(0x43386B),
        ]
    }

    // MARK: - 02 看完了多少 Lemon Primer

    enum DoneCount {
        static let paper = hex(0xFFFFFF)
        static let chrome = hex(0x111111)
        static let lemon = hex(0xFFE500)
        static let cobalt = hex(0x1F4FD8)
        static let signalRed = hex(0xE2231A)
        static let ink = hex(0x111111)
        static let subInk = hex(0x1C1C1C)
        static let neutralGray = hex(0xABABAB)
        static let secondary = hex(0x7C7C7C)

        static let circlePalette: [Color] = [cobalt, signalRed, lemon, ink, neutralGray]

        static func domainColor(for type: SubjectType) -> Color {
            switch type {
            case .anime: cobalt
            case .book: signalRed
            case .game: lemon
            case .music: ink
            case .real, .unknown: neutralGray
            }
        }
    }

    // MARK: - 03 投入时长 Brushed Reel

    enum WatchTime {
        static let chrome = hex(0xF5F5F2)
        static let panelTop = hex(0xF4F5F6)
        static let panelMid = hex(0xE7E9EB)
        static let panelBottom = hex(0xDADDE0)
        static let strip = hex(0x141515)
        static let reading = hex(0xF5F5F2)
        static let readingDim = hex(0x7C7F82)
        static let eqCopy = hex(0xC9CBCD)
        static let recRed = hex(0xE8392B)
        static let panelInk = hex(0x1E2022)
        static let engraved = hex(0x7D8287)
        static let note = hex(0xA7ACB1)
        static let ledOff = hex(0x2E3032)
        static let reelHighlight = hex(0xF7F8F9)
        static let reelMid = hex(0xEEF0F2)
        static let reelRim = hex(0xDCDFE2)
        static let reelOuter = hex(0xD3D6D9)
        static let reelHubStroke = hex(0x9EA3A8)
        static let whiteHighlight = hex(0xFFFFFF)
        static let brushedShadow = Color(red: 0, green: 0, blue: 0, opacity: 0.025)
    }

    // MARK: - 书架 Ochre Vellum（仅书籍）

    enum Bookshelf {
        static let chrome = hex(0x29261C)
        static let deskTop = hex(0xFCF4CE)
        static let deskMid = hex(0xE4D08F)
        static let deskBottom = hex(0xCEB86B)
        static let sheet = hex(0xF7F1E1)
        static let shelfBoard = hex(0xE4DBC2)
        static let slip = hex(0xECEDC3)
        static let gold = hex(0xA6841E)
        static let oliveInk = hex(0x5D6322)
        static let ink = hex(0x29261C)
        static let sub = hex(0x5C5641)
        static let sheetShadow = Color(red: 120.0 / 255.0, green: 90.0 / 255.0, blue: 20.0 / 255.0, opacity: 0.25)
        static let spinePalette: [Color] = [
            hex(0x5D6322), hex(0xA6841E), hex(0xC8503C), hex(0x8E9440),
            hex(0x9DBFAE), hex(0x6B5A2E), hex(0xB2B46B), hex(0x29261C),
        ]
    }

    // MARK: - 完成率 Scallop Dial（书籍/游戏）

    enum FinishRate {
        static let stage = hex(0x000000)
        static let chrome = hex(0xF4F4EF)
        static let titleInk = hex(0xF4F4EF)
        static let subInk = hex(0x8E8E88)
        static let paper = hex(0xF1F1EC)
        static let lime = hex(0xDDF65A)
        static let upGreen = hex(0x3FAE3A)
        static let dropRed = hex(0xE5483A)
        static let holdGray = hex(0xA8A8A0)
        static let ink = hex(0x0B0B0B)
        static let secondary = hex(0x77776F)
        static let divider = hex(0xD6D6D0)
        static let track = hex(0xE3E3DD)
    }

    // MARK: - 04 年轮 Lunar Ledger

    enum YearRing {
        static let stage = hex(0x000000)
        static let chrome = hex(0xFFFFFF)
        static let ink = hex(0xFFFFFF)
        static let secondary = hex(0x8C8C8C)
        static let muted = hex(0x555555)
        static let ledgerValue = hex(0xE4E4E4)
        static let dashedRule = hex(0x2A2A2A)
        static let moonLight = hex(0xE6E8EA)
        static let moonMid = hex(0xC9CDD0)
        static let moonDark = hex(0x7D8184)
        static let moonEdge = hex(0x2A2C2E)
        static let levels: [Color] = [
            hex(0x1C1C1C), hex(0x3A3A3A), hex(0x6B6B6B), hex(0xB5B5B5), hex(0xFFFFFF),
        ]
    }

    // MARK: - 05 几点看 Ultraviolet Crest

    enum WatchHours {
        static let chromeNight = hex(0xFFFFFF)
        static let chromeDay = hex(0x161A2E)
        static let ground = hex(0x05020F)
        static let skyZenith = hex(0x160A44)
        static let skyIndigo = hex(0x1D0B55)
        static let skyMid = hex(0x3B1470)
        static let horizonMagenta = hex(0xE0489C)
        static let duskTop = hex(0x2C3F8F)
        static let duskMid = hex(0x6A5FB5)
        static let duskWarm = hex(0xFF9A6B)
        static let duskGlow = hex(0xFFCF8A)
        static let dayTop = hex(0x5B9BFF)
        static let dayMid = hex(0x9BC7FF)
        static let dayHorizon = hex(0xFFE6A7)
        static let dawnTop = hex(0x8E7CC3)
        static let dawnHorizon = hex(0xFFB799)
        static let moonCore = hex(0xF7EFFF)
        static let sunCore = hex(0xFFF3B0)
        static let windowGlow = hex(0xFFE9A8)
        static let violet = hex(0x7B4DFF)
        static let lime = hex(0xC8FF3D)
        static let ink = hex(0xFFFFFF)
        static let chipInk = hex(0x000000)
    }

    // MARK: - 06 追得多紧 Violet Ruler

    enum ChaseLag {
        static let canvas = hex(0xF2F1F6)
        static let chrome = hex(0x15131F)
        static let ink = hex(0x15131F)
        static let violet = hex(0x5B3DF5)
        static let lime = hex(0xD4F23A)
        static let tickBase = hex(0xC9C6D6)
        static let secondary = hex(0x646074)
        static let muted = hex(0x9C98AC)
        static let laneTrack = hex(0x262331)
        static let white = hex(0xFFFFFF)
        static let tierColors: [Color] = [violet, ink, secondary, muted, tickBase]
    }

    // MARK: - 07 打分性格 Duotone Slant

    enum RatingTaste {
        static let chrome = hex(0xFFFFFF)
        static let orange = hex(0xFF4400)
        static let magenta = hex(0xFC20A5)
        static let ground = hex(0xFFFFFF)
        static let ink = hex(0x111111)
        static let secondary = hex(0x757575)
        static let weak = hex(0xB2B2B2)
        static let white = hex(0xFFFFFF)
    }

    // MARK: - 08 满分之作 Garnet Easel

    enum TopRated {
        static let chrome = hex(0xFFFFFF)
        static let wallLight = hex(0x8A0A30)
        static let wallMid = hex(0x6E0222)
        static let wallDark = hex(0x4A0117)
        static let darkOverlay = hex(0x0D0D10)
        static let goldLight = hex(0xD9C38D)
        static let gold = hex(0xBFA56A)
        static let goldDark = hex(0x8F7A45)
        static let plaque = hex(0x17171A)
        static let mat = hex(0xF6F1E8)
        static let secondary = hex(0xB4B4B8)
        static let white = hex(0xFFFFFF)
        static let wallStripe = Color(red: 0, green: 0, blue: 0, opacity: 0.036)
        static let frameHighlight = Color(red: 1, green: 1, blue: 1, opacity: 0.30)
        static let heroShadow = Color(red: 0, green: 0, blue: 0, opacity: 0.50)
        static let miniShadow = Color(red: 0, green: 0, blue: 0, opacity: 0.40)
        static let coneWarm = Color(red: 1.0, green: 240.0 / 255.0, blue: 220.0 / 255.0, opacity: 0.38)
    }

    // MARK: - 09 题材版图 Tinted Pressing

    enum GenreMap {
        static let chrome = hex(0x2A2218)
        static let paper = hex(0xF4EEE2)
        static let ink = hex(0x2A2218)
        static let copySub = hex(0x5C5145)
        static let meta = hex(0x8A7D6C)
        static let grooveInk = Color(red: 0, green: 0, blue: 0, opacity: 0.07)
        static let sheenPrimary = Color(red: 1, green: 1, blue: 1, opacity: 0.35)
        static let sheenSecondary = Color(red: 1, green: 1, blue: 1, opacity: 0.25)
        static let discPalette: [Color] = [
            hex(0xE58A5A), hex(0x2FD6C3), hex(0x8A5BFF),
            hex(0xE8A23A), hex(0xE0607A), hex(0x4F8BE0),
        ]
    }

    // MARK: - 09.5 形式 Airmail Perf

    enum FormStamps {
        static let chrome = hex(0x0D1440)
        static let skyTop = hex(0xD5E4FB)
        static let skyMid = hex(0xE6EFFC)
        static let skyBottom = hex(0xF4F8FF)
        static let stampPaper = hex(0xFDFEFF)
        static let cardPaper = hex(0xFFFFFF)
        static let inkBlue = hex(0x0D1440)
        static let ultramarine = hex(0x1F3BFF)
        static let vermilion = hex(0xFF4B2B)
        static let secondary = hex(0x6C7699)
        static let stampShadow = Color(red: 13.0 / 255.0, green: 20.0 / 255.0, blue: 64.0 / 255.0, opacity: 0.16)
        static let barPalette: [Color] = [
            hex(0x1F3BFF), hex(0x8FA2FF), hex(0xFF4B2B), hex(0xC7CEFF),
        ]
    }

    // MARK: - 10 冷门度 Nocturne Spill

    enum Niche {
        static let chrome = hex(0xFFFFFF)
        static let background = hex(0x0B0A12)
        static let ink = hex(0xFFFFFF)
        static let tierColors: [Color] = [
            hex(0xC8FF3D), hex(0x7B4DFF), hex(0x4FE3FF), hex(0xFF4FA3),
        ]
    }

    // MARK: - 11 时光机 Spine Still

    enum TimeMachine {
        static let chrome = hex(0x1C1C1C)
        static let paper = hex(0xEBEAE8)
        static let silver = hex(0xC3C4C3)
        static let pewter = hex(0x8E8F8E)
        static let graphite = hex(0x5A5A5A)
        static let ink = hex(0x1C1C1C)
        static let stillBacking = hex(0x0A0A0A)
    }

    // MARK: - 12 阵容 Marquee Pennant

    enum Lineup {
        static let chrome = hex(0xFFFFFF)
        static let charcoal = hex(0x121212)
        static let row = hex(0x1F1F1F)
        static let chip = hex(0x2B2B2B)
        static let gold = hex(0xF5C518)
        static let bulbLit = hex(0xFFE27A)
        static let bulbOff = hex(0x5A4A12)
        static let blue = hex(0x5799EF)
        static let secondary = hex(0xB3B3B3)
        static let weak = hex(0x7A7A7A)
        static let white = hex(0xFFFFFF)
    }

    // MARK: - 13 生涯画像 Cranberry Seal

    enum Persona {
        static let chrome = hex(0xFFFFFF)
        static let jacketLight = hex(0xB8265A)
        static let jacket = hex(0xA31C47)
        static let jacketDark = hex(0x8C173E)
        static let wax = hex(0x621934)
        static let sheet = hex(0xFFFFFF)
        static let ink = hex(0x1B1B1D)
        static let body = hex(0x3A3A3E)
        static let secondary = hex(0x8C8C90)
        static let divider = hex(0xDCE2E6)
        static let actionTeal = hex(0x2FC4B8)
        static let actionInk = hex(0x083F3A)
        static let replayFill = hex(0xEEF1F2)
        static let replayInk = hex(0x3B3B40)
        static let shadowTint = Color(red: 60.0 / 255.0, green: 10.0 / 255.0, blue: 25.0 / 255.0, opacity: 0.35)
        static let favShadowTint = Color(red: 60.0 / 255.0, green: 10.0 / 255.0, blue: 25.0 / 255.0, opacity: 0.18)
    }

    // MARK: - 章节外壳色与状态栏映射

    static func chromeColor(for chapter: CareerStoryChapterID, isDaytimeWatchHours: Bool = false) -> Color {
        switch chapter {
        case .opening: Opening.chrome
        case .doneCount: DoneCount.chrome
        case .watchTime: WatchTime.chrome
        case .bookshelf: Bookshelf.chrome
        case .finishRate: FinishRate.chrome
        case .yearRing: YearRing.chrome
        case .watchHours: isDaytimeWatchHours ? WatchHours.chromeDay : WatchHours.chromeNight
        case .chaseLag: ChaseLag.chrome
        case .ratingTaste: RatingTaste.chrome
        case .topRated: TopRated.chrome
        case .genreMap: GenreMap.chrome
        case .formStamps: FormStamps.chrome
        case .niche: Niche.chrome
        case .timeMachine: TimeMachine.chrome
        case .lineup: Lineup.chrome
        case .persona: Persona.chrome
        }
    }

    /// 供 `.toolbarColorScheme(_:for: .statusBar)` 使用：深背景章返 `.dark`（亮字状态栏），浅背景章返 `.light`（暗字状态栏）。
    static func statusBarScheme(for chapter: CareerStoryChapterID, isDaytimeWatchHours: Bool = false) -> ColorScheme {
        switch chapter {
        case .opening, .watchTime, .finishRate, .yearRing, .ratingTaste, .topRated, .niche, .lineup, .persona:
            return .dark
        case .watchHours:
            return isDaytimeWatchHours ? .light : .dark
        case .doneCount, .bookshelf, .chaseLag, .genreMap, .formStamps, .timeMachine:
            return .light
        }
    }

    // MARK: - 集中字体表（规格 §0.4）

    enum Fonts {
        // 外壳
        static let chromeLabel = Font.system(size: 13, weight: .semibold)
        static let chromeIcon = Font.system(size: 14, weight: .semibold)

        // 01 片头
        static let openingRange = Font.system(size: 15, weight: .medium, design: .monospaced)
        static let openingTitle = Font.system(size: 60, weight: .ultraLight)
        static let openingSub = Font.system(size: 17, weight: .regular)
        static let openingSubBold = Font.system(size: 17, weight: .semibold)
        static let openingSpine = Font.system(size: 11, weight: .semibold)
        static let openingDomainIcon = Font.system(size: 18, weight: .medium)

        // 02 看完了多少
        static let doneKicker = Font.system(size: 26, weight: .heavy)
        static let doneFigure = Font.system(size: 132, weight: .black).monospacedDigit()
        static let doneUnit = Font.system(size: 30, weight: .heavy)
        static let doneMeta = Font.system(size: 17, weight: .semibold)
        static let doneLegendTitle = Font.system(size: 20, weight: .bold)
        static let doneLegendCount = Font.system(size: 16, weight: .regular).monospacedDigit()

        // 03 投入时长
        static let watchTimeStripLabel = Font.system(size: 11, weight: .semibold, design: .monospaced)
        static let watchTimeOdometer = Font.system(size: 76, weight: .ultraLight).monospacedDigit()
        static let watchTimeEq = Font.system(size: 15, weight: .regular)
        static let watchTimeEqBold = Font.system(size: 15, weight: .semibold)
        static let watchTimeMeterValue = Font.system(size: 24, weight: .light).monospacedDigit()
        static let watchTimeMeterLabel = Font.system(size: 10, weight: .semibold, design: .monospaced)

        // 书架
        static let bookshelfTitle = Font.system(size: 40, weight: .regular, design: .serif)
        static let bookshelfTitleItalic = Font.system(size: 40, weight: .regular, design: .serif).italic().monospacedDigit()
        static let bookshelfSub = Font.system(size: 15, weight: .regular)
        static let bookshelfSlipLabel = Font.system(size: 13, weight: .regular)
        static let bookshelfSlipValue = Font.system(size: 13, weight: .semibold)

        // 完成率
        static let finishTitle = Font.system(size: 44, weight: .medium)
        static let finishSub = Font.system(size: 15, weight: .regular)
        static let finishFigure = Font.system(size: 84, weight: .black).width(.expanded).monospacedDigit()
        static let finishPercent = Font.system(size: 34, weight: .black).width(.expanded)
        static let finishLine = Font.system(size: 17, weight: .semibold)
        static let finishRow = Font.system(size: 15, weight: .semibold).monospacedDigit()

        // 04 年轮
        static let ringStack = Font.system(size: 42, weight: .heavy).monospacedDigit()
        static let ringChevron = Font.system(size: 16, weight: .bold)
        static let ringMonth = Font.system(size: 10, weight: .medium, design: .monospaced)
        static let ringLedger = Font.system(size: 13, weight: .medium, design: .monospaced)
        static let ringLedgerPill = Font.system(size: 13, weight: .semibold, design: .monospaced)

        // 05 几点看
        static let hoursBig = Font.system(size: 120, weight: .black).width(.compressed).monospacedDigit()
        static let hoursPercent = Font.system(size: 56, weight: .black).width(.compressed)
        static let hoursBody = Font.system(size: 26, weight: .heavy).width(.condensed)
        static let hoursChip = Font.system(size: 14, weight: .heavy)
        static let hoursAxis = Font.system(size: 11, weight: .semibold, design: .monospaced)
        static let hoursWeekday = Font.system(size: 12, weight: .bold)

        // 06 追得多紧
        static let chaseTitle = Font.system(size: 36, weight: .bold).monospacedDigit()
        static let chaseSegPercent = Font.system(size: 20, weight: .bold).monospacedDigit()
        static let chaseSegLabel = Font.system(size: 12, weight: .semibold)
        static let chaseSlabKicker = Font.system(size: 14, weight: .semibold)
        static let chaseSlabFigure = Font.system(size: 72, weight: .ultraLight).monospacedDigit()
        static let chaseSlabUnit = Font.system(size: 20, weight: .semibold)
        static let chaseSlabDesc = Font.system(size: 15, weight: .regular)

        // 07 打分性格
        static let ratingSlant = Font.system(size: 132, weight: .black).width(.compressed)
        static let ratingSlantFallback = Font.system(size: 96, weight: .black).width(.compressed)
        static let ratingPosterSub = Font.system(size: 17, weight: .regular)
        static let ratingMyAvg = Font.system(size: 72, weight: .black).width(.compressed).monospacedDigit()
        static let ratingPubAvg = Font.system(size: 44, weight: .black).width(.compressed).monospacedDigit()
        static let ratingLabel = Font.system(size: 13, weight: .regular)
        static let ratingGap = Font.system(size: 26, weight: .heavy).monospacedDigit()
        static let ratingAxis = Font.system(size: 12, weight: .semibold).monospacedDigit()
        static let ratingPubTag = Font.system(size: 11, weight: .bold)

        // 08 满分之作
        static let topPlaqueTag = Font.system(size: 10, weight: .semibold)
        static let topPlaqueTitle = Font.system(size: 15, weight: .medium, design: .serif)
        static let topTitle = Font.system(size: 32, weight: .regular, design: .serif)
        static let topTitleItalic = Font.system(size: 32, weight: .regular, design: .serif).italic()
        static let topSub = Font.system(size: 15, weight: .regular)
        static let topMiniScore = Font.system(size: 15, weight: .regular, design: .serif).italic()

        // 09 题材版图
        static func genreDiscLabel(diameter: CGFloat) -> Font {
            Font.system(size: max(14, diameter / 9.0), weight: .medium, design: .serif).italic()
        }
        static let genreHeadline = Font.system(size: 58, weight: .regular, design: .serif).italic()
        static let genreSub = Font.system(size: 17, weight: .regular)
        static let genreLegendName = Font.system(size: 14, weight: .medium)
        static let genreLegendMeta = Font.system(size: 13, weight: .regular, design: .monospaced)

        // 09.5 形式（按负责人拍板独立登记 .rounded 例外，100% 贴合原型）
        static let formTitle = Font.system(size: 39, weight: .black, design: .rounded)
        static let formStampDomain = Font.system(size: 9, weight: .heavy, design: .monospaced)
        static let formStampName = Font.system(size: 16, weight: .heavy, design: .rounded)
        static let formStampCountMain = Font.system(size: 34, weight: .black, design: .rounded).monospacedDigit()
        static let formStampCountSub = Font.system(size: 22, weight: .black, design: .rounded).monospacedDigit()
        static let formPostmarkRing = Font.system(size: 8, weight: .heavy, design: .monospaced)
        static let formPostmarkCenter = Font.system(size: 15, weight: .black, design: .rounded)
        static let formCardKicker = Font.system(size: 9, weight: .heavy, design: .monospaced)
        static let formCardValue = Font.system(size: 17, weight: .black, design: .rounded).monospacedDigit()
        static let formCardLabel = Font.system(size: 12, weight: .bold, design: .rounded)

        // 10 冷门度
        static let nicheKicker = Font.system(size: 22, weight: .heavy).width(.condensed)
        static let nicheBig = Font.system(size: 104, weight: .black).width(.compressed).monospacedDigit()
        static let nicheSub = Font.system(size: 16, weight: .regular)
        static let nichePickCount = Font.system(size: 22, weight: .heavy).width(.condensed).monospacedDigit()
        static let nichePickTitle = Font.system(size: 12, weight: .regular)
        static let nicheTierCap = Font.system(size: 13, weight: .bold)
        static let nicheTierCount = Font.system(size: 15, weight: .bold).monospacedDigit()
        static let nicheTierLabel = Font.system(size: 11, weight: .semibold)

        // 11 时光机
        static let timeMachineSpine = Font.system(size: 13, weight: .bold).width(.condensed)
        static let timeMachineTag = Font.system(size: 11, weight: .bold, design: .monospaced)
        static let timeMachineTitle = Font.custom("AvenirNextCondensed-Bold", fixedSize: 48)
        static let timeMachineLead = Font.system(size: 15, weight: .regular)
        static let timeMachineLeadBold = Font.system(size: 15, weight: .bold)
        static let timeMachineRow = Font.system(size: 12, weight: .semibold, design: .monospaced)
        static let timeMachineRowTop = Font.system(size: 12, weight: .heavy, design: .monospaced)

        // 12 阵容
        static let lineupPennant = Font.system(size: 16, weight: .heavy)
        static let lineupHeadliner = Font.system(size: 54, weight: .black).width(.compressed)
        static let lineupHeadlinerSmall = Font.system(size: 28, weight: .black).width(.compressed)
        static let lineupSectionTag = Font.system(size: 11, weight: .bold)
        static let lineupBillingLarge = Font.system(size: 32, weight: .heavy).width(.condensed)
        static let lineupBillingRegular = Font.system(size: 23, weight: .heavy).width(.condensed)
        static let lineupBillingCount = Font.system(size: 14, weight: .heavy).width(.condensed).monospacedDigit()
        static let lineupStudioName = Font.system(size: 18, weight: .heavy).width(.condensed)
        static let lineupStudioCount = Font.system(size: 15, weight: .bold).monospacedDigit()

        // 13 生涯画像
        static let personaSealRing = Font.system(size: 10.5, weight: .bold)
        static func personaSealCore(isCompact: Bool) -> Font {
            Font.system(size: isCompact ? 20 : 25, weight: .bold, design: .serif)
        }
        static let personaWho = Font.system(size: 13, weight: .semibold)
        static let personaHeadline = Font.system(size: 34, weight: .bold, design: .serif)
        static let personaLikes = Font.system(size: 16, weight: .regular)
        static let personaLikesBold = Font.system(size: 16, weight: .semibold)
        static let personaTriValue = Font.system(size: 28, weight: .semibold).monospacedDigit()
        static let personaTriLabel = Font.system(size: 12, weight: .medium)
        static let personaFavCap = Font.system(size: 12, weight: .semibold)
        static let personaShareButton = Font.system(size: 17, weight: .bold)
        static let personaActionIcon = Font.system(size: 17, weight: .semibold)
    }

    // MARK: - 颜色工厂

    static func hex(_ rgb: UInt32, opacity: Double = 1.0) -> Color {
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b, opacity: opacity)
    }
}

/// 402 × 874 参考画布比例映射器（规格 §0.3：装饰图形按屏宽/屏高缩放，锚定文字按原 pt 值）。
struct CareerStoryScale: Sendable, Equatable {
    let size: CGSize

    var sx: CGFloat { size.width / CareerStoryTheme.referenceWidth }
    var sy: CGFloat { size.height / CareerStoryTheme.referenceHeight }
    var uniform: CGFloat { min(sx, sy) }

    func x(_ ref: CGFloat) -> CGFloat { ref * sx }
    func y(_ ref: CGFloat) -> CGFloat { ref * sy }
    func w(_ ref: CGFloat) -> CGFloat { ref * sx }
    func h(_ ref: CGFloat) -> CGFloat { ref * sy }
}
