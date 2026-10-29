import Testing
@testable import HearThrive

struct GlassesViewFeedTests {
    @Test func saysWhichCameraItShows() {
        #expect(GlassesViewFeed.glasses.caption == "Seen through your glasses camera.")
        #expect(GlassesViewFeed.phone(reason: nil).caption == "Seen through this iPhone's camera.")
    }

    @Test func saysWhyTheGlassesCameraIsNotUsed() {
        let caption = GlassesViewFeed.phone(reason: .noGlasses).caption
        #expect(caption == "Seen through this iPhone's camera. Couldn't reach your glasses. Open them and put them on.")
    }

    @Test func offersRetryOnlyWhenTheGlassesAreConnected() {
        #expect(GlassesViewFeed.phone(reason: .noGlasses).offersRetry)
        #expect(GlassesViewFeed.plain(reason: .captureFailed).offersRetry)
        #expect(!GlassesViewFeed.phone(reason: .notConnected).offersRetry)
        #expect(!GlassesViewFeed.phone(reason: nil).offersRetry)
        #expect(!GlassesViewFeed.glasses.offersRetry)
    }
}
