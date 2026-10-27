import Testing
@testable import HearThrive

struct TranscriptBufferTests {
    @Test func appendsFinalizedAndShowsVolatileTail() {
        var buffer = TranscriptBuffer(base: "")
        buffer.update(text: "Your appointment", isFinal: false)
        #expect(buffer.text == "Your appointment")
        buffer.update(text: "Your appointment is on Tuesday.", isFinal: true)
        buffer.update(text: "Don't eat", isFinal: false)
        #expect(buffer.text == "Your appointment is on Tuesday. Don't eat")
    }

    @Test func keepsTypedTextBeforeListening() {
        var buffer = TranscriptBuffer(base: "Hello.")
        buffer.update(text: "See you soon.", isFinal: true)
        #expect(buffer.text == "Hello. See you soon.")
    }

    @Test func finishDropsUnconfirmedVolatileText() {
        var buffer = TranscriptBuffer(base: "")
        buffer.update(text: "Tuesday.", isFinal: true)
        buffer.update(text: "uh", isFinal: false)
        buffer.finish()
        #expect(buffer.text == "Tuesday.")
    }

    @Test func finishCanKeepTheLastPartial() {
        var buffer = TranscriptBuffer(base: "")
        buffer.update(text: "Tuesday.", isFinal: true)
        buffer.update(text: "Dili ka mokaon", isFinal: false)
        buffer.finish(keepingPartial: true)
        #expect(buffer.text == "Tuesday. Dili ka mokaon")
    }
}

struct AudioLevelTests {
    @Test func mapsSilenceToZeroAndLoudToOne() {
        #expect(AudioLevel.normalized(rms: 0) == 0)
        #expect(AudioLevel.normalized(rms: 1) == 1)
    }

    @Test func midRangeIsBetween() {
        let level = AudioLevel.normalized(rms: 0.05)
        #expect(level > 0 && level < 1)
    }
}
