# HearThrive

A communication aid for people with aphasia after a stroke. When someone talks to them, HearThrive shows the exact words live, then a shorter, simpler version with the same meaning, and can read it aloud slowly.

Built during the Meta Global AI Developer Hackathon (Oct 26 – Nov 4, 2026) for **Build for Your World**. It's a prototype, not a medical device, and it gives no medical or health advice: it only restates what the other person said.

## What it does

1. **Listen.** The other person's speech appears as text while they talk. Muse Voice Transcribe handles code-switching, and we test with the everyday Cebuano–English mix we speak at home.
2. **Make it simpler.** Short sentences, or just the key words. Names, numbers, times, places and negations are checked in code. If a check fails, the app keeps the exact words instead.
3. **Read aloud, slowly.**

The user decides how much help they get: off, key words, or simplified. The simpler version is always styled differently from the exact words, and labelled with the model that wrote it.

## Meta models

| Model | Used for |
| --- | --- |
| **Muse Spark** (`muse-spark-1.3`) | Simplifying the transcript into structured JSON (`response_format` json_schema): simplified text, key points and the terms that must be kept |
| **Muse Voice Transcribe** (`muse-voice-transcribe-1.0`) | Live speech to text, streamed from the iPhone through our Worker |

## Built during the hackathon

Everything in this repository was written during the event; the commit history starts on Oct 26, 2026.

- **iOS app** (SwiftUI): live listening, the simplified view, read-aloud, text size controls, Settings with Offline mode.
- **Cloudflare Worker** (TypeScript): keeps the Meta API key off the phone, calls Muse Spark, and relays live audio to Muse Voice Transcribe.
- **Meaning checks**, run twice (in the Worker and in the app): kept terms must appear in both the source and the simpler version, and numbers and negations (English, Cebuano and Tagalog) can't be dropped.
- **Spend controls**: a per-IP rate limit and a daily dollar budget charged from real token and audio usage.
- **Offline mode and fallback**: when the network or the budget runs out, the app uses on-device Apple models and says so on screen.

## Not built by us

- **Meta Muse models**, through the Meta Model API.
- **Apple frameworks**: SpeechAnalyzer (offline speech to text), Foundation Models (offline simplification with Apple Intelligence) and AVSpeechSynthesizer (read aloud).
- **Cloudflare Workers** runtime.
- **Atkinson Hyperlegible Next** font, by The Atkinson Hyperlegible Next Project Authors, under the SIL Open Font License (`ios/HearThrive/Resources/Fonts/OFL.txt`).
- **AI coding assistance**: Claude Code. Commits it co-wrote say so in the history.

## Safety and privacy

- Audio is never stored. Transcripts stay in memory for the session.
- The Meta API key lives only in the Worker's secrets.
- Model output is shape- and meaning-checked before it's shown. If anything fails, the user sees the exact words.
- All test data is synthetic.

## Run it

- **Backend:** see [`backend/CLAUDE.md`](backend/CLAUDE.md) (`npm install`, `.dev.vars`, `npm run dev`).
- **iOS app:** see [`ios/CLAUDE.md`](ios/CLAUDE.md) (Xcode 27.2 or later, `Config/Secrets.xcconfig`).
