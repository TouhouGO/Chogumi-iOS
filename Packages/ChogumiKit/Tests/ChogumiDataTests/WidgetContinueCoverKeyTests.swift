import ChogumiData
import Testing

struct WidgetContinueCoverKeyTests {
    @Test
    func posterFileNameIsDeterministicDistinctFromThumbAndInvalidatesOnURLChange() {
        let urlA = "https://lain.bgm.tv/r/800/pic/cover/l/aa/bb/400602_old.jpg"
        let urlAPadded = "  https://lain.bgm.tv/r/800/pic/cover/l/aa/bb/400602_old.jpg \n"
        let urlB = "https://lain.bgm.tv/r/800/pic/cover/l/aa/bb/400602_new.jpg"

        let posterA1 = WidgetCoverThumbnailKey.posterFileName(subjectId: 400602, sourceURL: urlA)
        let posterA2 = WidgetCoverThumbnailKey.posterFileName(subjectId: 400602, sourceURL: urlAPadded)
        let posterB = WidgetCoverThumbnailKey.posterFileName(subjectId: 400602, sourceURL: urlB)
        let thumbA = WidgetCoverThumbnailKey.fileName(subjectId: 400602, sourceURL: urlA)

        #expect(posterA1 == posterA2)
        #expect(posterA1 != posterB)
        #expect(posterA1 != thumbA)
        #expect(posterA1.hasPrefix("400602-"))
        #expect(posterA1.hasSuffix("-poster.jpg"))
        #expect(thumbA.hasSuffix("-thumb.jpg"))
    }
}
