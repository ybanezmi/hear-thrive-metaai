# HearThrive iOS app

SwiftUI app. Project-wide brief and shared rules are in `../CLAUDE.md`.

## Development

- **Project file:** The Xcode project is generated from `project.yml` by XcodeGen. asdf pins the version in `.tool-versions`. Run `xcodegen generate` after adding or removing files.
- **Local config:** Overrides go in `Config/Secrets.xcconfig` (gitignored). See `Config/Secrets.xcconfig.example`.
- **Signing:** Set `DEVELOPMENT_TEAM` to your own team in `Config/Secrets.xcconfig` (gitignored). Never use the company team.
- **Simulator:** Launch with `-uiSample` (DEBUG only) to see a synthetic simplified result without the backend.
- **Live listening:** Online, `RemoteTranscriber` streams to Muse Voice Transcribe through the Worker's `/stt`. If the Worker can't be reached within 5 s, or the session fails, `ListenModel` switches to on-device `LiveTranscriber`. On the simulator that falls back to `DictationTranscriber`. Verify real behaviour on a device.
- **Glasses:** Settings → Meta glasses (off by default) starts the DAT SDK (`DATGlassesCamera`), registers with Meta AI in Developer Mode (`MWDAT.MetaAppID` `0`) and asks for the camera. "Read this for me" on Listen takes one photo with the glasses (stream `capturePhoto`, falling back to a video frame), or with the iPhone camera when glasses are off, and sends it to `/read` (Offline: Vision + `OnDeviceSimplifier`). The copied words become the exact words, so they can be edited and simplified again. Photos are never stored. The camera only works on a real iPhone with the glasses.
- **In-lens display (simulated):** `GlassesDisplay` / `DATLensDisplay` (MWDATDisplay) shows `LensContent`: up to 3 key words, one short sentence and 3 replies picked on the glasses, which the iPhone says out loud. DEBUG only: Settings → Simulated display glasses pairs MockDeviceKit's Meta Ray-Ban Display and shows the SDK's preview on Listen, labelled as simulated. The SDK allows one session per pair of glasses, so the camera and the lens share it through `GlassesSessions`. The lens only picks glasses that support a display. While MockDeviceKit is on the SDK doesn't see real glasses, so Read uses the iPhone camera. The preview's reply buttons call the reply directly: in SDK 1.0.1 the mock's clicks never reach `onClick`. Real Display glasses are unverified.
- **Offline mode:** Settings → Offline mode uses only on-device Apple models: `LiveTranscriber` (SpeechAnalyzer) and `OnDeviceSimplifier` (FoundationModels, needs Apple Intelligence). Its output goes through the same `SimplificationValidator`. The UI always says which model did the work.

## Coding standards

- **Language:** Swift 6 with strict concurrency. SwiftUI only. Target iOS 26, iPhone only (iPad comes after the hackathon).
- **Models:** View models are `@MainActor @Observable`.
- **Concurrency:** Code that runs on audio or system threads (taps, callbacks) lives in `nonisolated` helpers or `@unchecked Sendable` types that hold no actor state.
- **Pure logic:** Keep validation and presentation logic in plain structs or enums, out of views, so it can be unit-tested (`SimplificationValidator`, `ParaphrasePresentation`, `TranscriptBuffer`).
- **Design system:**
  - Use the `HT` tokens and `Font.ht(_:_:relativeTo:)`. No raw colors, system fonts or magic numbers in views.
  - Every new color needs a light and a dark value.
- **Accessibility is required:**
  - Primary actions are at least `HT.minTouch` (56pt) tall.
  - Text supports Dynamic Type.
  - Icon-only controls get an `accessibilityLabel`.
  - Animations respect Reduce Motion.
  - Text meets 4.5:1 contrast.
- **Copy:** Short, plain, calm sentences. Say what to do next. No blame, no jargon, no warning icons for normal fallbacks.
- **Error handling:** No force unwraps or `try!` in app code. Failures degrade to showing the verbatim transcript.
- **Tests:** Swift Testing (`@Test`, `#expect`) in `HearThriveTests`. Add or adjust tests with every logic change.
- **Project file:** Edit `project.yml` (including Info.plist keys), never `project.pbxproj`.
- **Dependencies:** No third-party packages without a clear need. The DAT SDK is the expected exception.
- **Debug code:** Debug-only helpers stay behind `#if DEBUG`.
- **Logging:** Use `os.Logger`. Only event names and error types may be `privacy: .public`.
