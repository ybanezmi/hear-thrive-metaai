import Testing
@testable import HearThrive

struct ReadingSpeedTests {
    @Test func speedsGetFasterInOrderAndNoneExceedsNormal() {
        let multipliers = ReadingSpeed.allCases.map(\.multiplier)
        #expect(multipliers == multipliers.sorted())
        #expect(multipliers.allSatisfy { $0 > 0 && $0 <= 1 })
    }

    @Test func storedValuesStayStable() {
        // Saved in AppStorage; renaming a case would reset the user's choice.
        #expect(ReadingSpeed.allCases.map(\.rawValue) == ["slower", "slow", "normal"])
    }
}
