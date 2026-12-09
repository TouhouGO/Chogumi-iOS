import ChogumiModel
import SwiftUI

/// 故事章节分发视图：唯一路由 16 个完全独立的艺术章节文件。
struct CareerStoryChapter: View {
    let chapter: CareerStoryChapterID
    let context: CareerStoryChapterContext

    var body: some View {
        switch chapter {
        case .opening:
            OpeningChapter(context: context)
        case .doneCount:
            DoneCountChapter(context: context)
        case .watchTime:
            WatchTimeChapter(context: context)
        case .bookshelf:
            BookshelfChapter(context: context)
        case .finishRate:
            FinishRateChapter(context: context)
        case .yearRing:
            YearRingChapter(context: context)
        case .watchHours:
            WatchHoursChapter(context: context)
        case .chaseLag:
            ChaseLagChapter(context: context)
        case .ratingTaste:
            RatingTasteChapter(context: context)
        case .topRated:
            TopRatedChapter(context: context)
        case .genreMap:
            GenreMapChapter(context: context)
        case .formStamps:
            FormStampsChapter(context: context)
        case .niche:
            NicheChapter(context: context)
        case .timeMachine:
            TimeMachineChapter(context: context)
        case .lineup:
            LineupChapter(context: context)
        case .persona:
            PersonaChapter(context: context)
        }
    }
}
