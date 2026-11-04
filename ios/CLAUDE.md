# HearThrive iOS app

SwiftUI app. Project-wide brief and shared rules are in `../CLAUDE.md`.

## Development

- **Project file:** `HearThrive.xcodeproj/project.xcproj`, Xcode 27.2's JSON project format. Open it in Xcode 27.2 or later. Add or remove files in Xcode, or edit the JSON directly.
- **Local config:** Overrides go in `Config/Secrets.xcconfig` (gitignored). See `Config/Secrets.xcconfig.example`.
- **Signing:** Set `DEVELOPMENT_TEAM` to your own team in `Config/Secrets.xcconfig` (gitignored). Never use the company team.
- **Simulator:** Launch with `-uiSample` (DEBUG only) to see a synthetic simplified result without the backend.
- **Live listening:** Online, `RemoteTranscriber` streams to Muse Voice Transcribe through the Worker's `/stt`. If the Worker can't be reached within 5 s, or the session fails, `ListenModel` switches to on-device `LiveTranscriber`. On the simulator that falls back to `DictationTranscriber`. Verify real behaviour on a device.
- **Glasses:** Settings → Meta glasses (off by default) starts the DAT SDK (`DATGlassesCamera`), registers with Meta AI in Developer Mode (`MWDAT.MetaAppID` `0`) and asks for the camera. "Read text aloud" on Listen takes one photo with the glasses (stream `capturePhoto`, falling back to a video frame), or with the iPhone camera when glasses are off, and sends it to `/read` (Offline: Vision + `OnDeviceSimplifier`). The copied words become the exact words, so they can be edited and simplified again. Photos are never stored. The camera only works on a real iPhone with the glasses.
- **Listen flow:** `ListenStage` decides the one main next step (Listen, Stop listening, Make it simpler, then read or reply). Listen shrinks to "Listen more" once there are words. Responses wait behind a Respond button, in one column: Type your own response, Quick responses, then Suggested responses. Each plays and stops through the shared `Speaker`, so only one plays at a time. Offered responses are always in English; the Worker writes suggested ones in English when no `replyLanguage` is sent. "Read text aloud" and Glasses view sit under More, shown only when nothing else is going on. How much help, reading speed and appearance are in Settings. VoiceOver hears when listening stops and when simpler words are ready.
- **Glasses view (simulated concept):** Settings → Glasses view (off by default) adds a button under More on Listen. It flips the whole screen, like turning a card, to `GlassesModeView` (a fade with Reduce Motion), so it reads as a simulation and not part of the app: `LensContent` (up to 3 key words, one short sentence and 3 replies that the iPhone says out loud) in a small panel floating over a live view from the glasses camera (`DATGlassesCamera.startLiveView`, only while open), or else the iPhone camera (`PhoneCameraPreview`). The caption says which camera and why. The same next-step button carries the conversation on. While it streams, Read takes its photo from that stream. The SDK allows one session per pair of glasses, so users share it through `GlassesSessions`. `DATLensDisplay` (MWDATDisplay) is kept for real Display glasses but unused and unverified. MockDeviceKit isn't used: while it's on, the SDK can't see real glasses.
- **Speech:** `Speaker` speaks with Kokoro-82M on the device (`KokoroVoice`, MLX, voice `af_heart` or `am_michael` from Settings → Voice, `SpeechVoice`), and with `AVSpeechSynthesizer` if Kokoro can't or Settings → Voice → Natural voice is off (`AppSettings.naturalVoice`; Kokoro sounded like static on two other iPhones, cause unknown). The model files are gitignored, so fetch them into `HearThrive/Resources/Kokoro/` before building: `kokoro-v1_0.safetensors` from Hugging Face `mlx-community/Kokoro-82M-bf16`, and `voices.npz` from GitHub `mlalma/KokoroTestApp` (`Resources/`). Building needs the Metal Toolchain (`xcodebuild -downloadComponent MetalToolchain`). MLX doesn't link for the simulator, so the app and its tests currently build only for a device. Use a Release build: Kokoro is slow in Debug. The shared scheme turns off Metal API Validation for Run: MLX passes nil to `setBytes` for empty buffers (ml-explore/mlx#4061, closed without a fix), which the validation layer aborts on. Release builds don't validate.
- **Offline mode:** Settings → Offline mode uses only on-device Apple models: `LiveTranscriber` (SpeechAnalyzer) and `OnDeviceSimplifier` (FoundationModels, needs Apple Intelligence). Its output goes through the same `SimplificationValidator`. The UI always says which model did the work.

## Coding standards

- **Language:** Swift 6 with strict concurrency. SwiftUI only. Target iOS 26, iPhone only (iPad comes after the hackathon).
- **Models:** View models are `@MainActor @Observable`.
- **Concurrency:** Code that runs on audio or system threads (taps, callbacks) lives in `nonisolated` helpers or `@unchecked Sendable` types that hold no actor state.
- **Pure logic:** Keep validation and presentation logic in plain structs or enums, out of views, so it can be unit-tested (`SimplificationValidator`, `ParaphrasePresentation`, `TranscriptBuffer`).
- **Design system:**
  - Look native: system controls, a navigation bar, and `Form` for settings. Use the `HT` tokens, `Font.ht(_:_:relativeTo:)` (the system font) and `htCard()`. No raw colors or magic numbers in views.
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
- **Project file:** Keep `project.xcproj` in the JSON format; don't convert it back. Info.plist keys go in `HearThrive/Resources/Info.plist`.
- **Dependencies:** No third-party packages without a clear need. The DAT SDK is the expected exception.
- **Debug code:** Debug-only helpers stay behind `#if DEBUG`.
- **Logging:** Use `os.Logger`. Only event names and error types may be `privacy: .public`.
