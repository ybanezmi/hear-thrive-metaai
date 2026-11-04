# HearThrive

A communication aid for people with aphasia after a stroke. When someone talks to them, HearThrive shows the exact words live, then a shorter, simpler version with the same meaning, reads it aloud slowly, and helps them answer.

Built during the Meta Global AI Developer Hackathon (Oct 26 – Nov 4, 2026): Indie Developer track, **Build for Your World**. A solo entry. It's a prototype, not a medical device, and it gives no medical or health advice: it only restates what the other person said.

## What it does

1. **Listen.** The other person's speech appears as text while they talk. Muse Voice Transcribe handles code-switching, and we test with the everyday Cebuano–English mix we speak at home.
2. **Make it simpler.** Short sentences, or just the key words. Names, numbers, times, places and negations are checked in code. If a check fails, the app keeps the exact words instead.
3. **Read aloud, slowly.** Kokoro-82M, an open-source voice model, speaks on the iPhone in a female or male voice, one sentence at a time with a pause after each. If it sounds like static on an iPhone, turning off Natural voice in Settings switches to the iPhone's own voice.
4. **Respond.** Large buttons say a response out loud for the other person: quick responses that never move (Yes, No, I don't know, Please say it again), up to 3 responses Muse Spark suggests for what was said, or a typed response. Suggestions are checked in code too: they can't bring in a number or time that wasn't said.
5. **Read text aloud.** A photo of a sign, menu or letter, from the iPhone camera or Meta AI glasses, becomes exact words and simpler words, read aloud. Photos are never saved.

The user decides how much help they get: off, key words, or simplified. The simpler version is always styled differently from the exact words, and labelled with the model that wrote it.

## Meta models

| Model | Used for |
| --- | --- |
| **Muse Spark** (`muse-spark-1.3`) | Simplifying the transcript into structured JSON (`response_format` json_schema): simplified text, key points, the terms that must be kept, and suggested responses. With image input, reading the text in a photo |
| **Muse Voice Transcribe** (`muse-voice-transcribe-1.0`) | Live speech to text, streamed from the iPhone through our Worker |

Both run on Meta's servers through the Meta Model API, called from our Cloudflare Worker. We use no open-weights Meta models.

## Models and licenses

| Model or package | License | Where it runs |
| --- | --- | --- |
| Muse Spark, Muse Voice Transcribe | Meta Model API terms | Meta's servers, through our Worker |
| [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M) (not a Meta model), MLX copy [`mlx-community/Kokoro-82M-bf16`](https://huggingface.co/mlx-community/Kokoro-82M-bf16) and voices from [`mlalma/KokoroTestApp`](https://github.com/mlalma/KokoroTestApp) | Apache 2.0 | On the iPhone |
| [`kokoro-ios`](https://github.com/mlalma/kokoro-ios) | MIT | On the iPhone |
| [`MisakiSwift`](https://github.com/mlalma/MisakiSwift), [`MLXUtilsLibrary`](https://github.com/mlalma/MLXUtilsLibrary) | Apache 2.0 | On the iPhone |
| [MLX Swift](https://github.com/ml-explore/mlx-swift) | MIT | On the iPhone |
| [Meta Wearables Device Access Toolkit](https://github.com/facebook/meta-wearables-dat-ios) | Meta Wearables Developer Terms | On the iPhone, talking to the glasses |
| Apple SpeechAnalyzer, Foundation Models, Vision, AVSpeechSynthesizer | Part of iOS | On the iPhone, offline mode and backup voice |

## Built during the hackathon

Everything in this repository was written during the event; the commit history starts on Oct 26, 2026. Everything below was built by us, and the next section lists what wasn't.

- **iOS app** (SwiftUI): live listening, the simplified view, read-aloud, responses, Read text aloud with the iPhone camera or Meta AI glasses (DAT SDK), text size controls, and Settings for help level, reading speed, voice (female or male, Natural voice on or off), light or dark appearance, and Offline mode.
- **Glasses view**: a clearly labelled, simulated concept of what a glasses display could show, drawn on the phone over the live camera. We don't have display glasses, so it doesn't claim to run on them.
- **Cloudflare Worker** (TypeScript): keeps the Meta API key off the phone, calls Muse Spark, and relays live audio to Muse Voice Transcribe.
- **Meaning checks**, run twice (in the Worker and in the app): kept terms must appear in both the source and the simpler version, and numbers and negations (English, Cebuano and Tagalog) can't be dropped.
- **Spend controls**: a per-IP rate limit and a daily dollar budget charged from real token and audio usage.
- **Offline mode and fallback**: when the network or the budget runs out, the app uses on-device Apple models and says so on screen.

## Not built by us

- **Meta Muse models**, through the Meta Model API.
- **Kokoro-82M** text-to-speech (Apache 2.0), run on the iPhone with MLX through the `kokoro-ios` package.
- **Meta Wearables Device Access Toolkit** for the glasses camera.
- **Apple frameworks**: SpeechAnalyzer (offline speech to text), Foundation Models (offline simplification with Apple Intelligence), Vision (offline text reading) and AVSpeechSynthesizer (backup voice).
- **Cloudflare Workers** runtime.
- **Atkinson Hyperlegible Next** font, by The Atkinson Hyperlegible Next Project Authors, under the SIL Open Font License (`ios/HearThrive/Resources/Fonts/OFL.txt`).
- **AI coding assistance**: Claude Code. Commits it co-wrote say so in the history.

## Safety and privacy

- Audio and photos are never stored. Transcripts stay in memory for the session.
- The Meta API key lives only in the Worker's secrets.
- Model output is shape- and meaning-checked before it's shown. If anything fails, the user sees the exact words.
- All test data is synthetic.

## Known issues

- **Static instead of speech on some iPhones.** Kokoro sounded like static on two of our three test iPhones, all with Apple Intelligence. The cause isn't known yet. Workaround: turn off Settings → Voice → Natural voice to use the iPhone's own voice.
- **No simulator build.** MLX, which runs Kokoro, needs Metal features the iOS Simulator doesn't have, so the app and its tests build only for a real iPhone.
- **VoiceOver isn't tested yet.**

## Run it

- **Backend:** see [`backend/CLAUDE.md`](backend/CLAUDE.md) (`npm install`, `.dev.vars`, `npm run dev`).
- **iOS app:** see [`ios/CLAUDE.md`](ios/CLAUDE.md) (Xcode 27.2 or later, `Config/Secrets.xcconfig`, and the Kokoro model files, which aren't in git).
- **Builds:** [`bitrise.yml`](bitrise.yml) builds a TestFlight or Ad Hoc version on Bitrise.
