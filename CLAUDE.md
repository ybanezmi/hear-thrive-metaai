# HearThrive — project brief

An AI speech and communication companion for stroke survivors with aphasia.
Hackathon prototype. Not a medical device and not a clinical product.

## Glossary

- **STT (speech-to-text):** Turns spoken audio into a text transcript.
- **TTS (text-to-speech):** Reads text aloud with a synthetic voice.
- **DAT:** Meta Wearables Device Access Toolkit, the SDK for Meta AI glasses.

## MVP scope

**Core demo flow: Listen.** The partner speaks → live transcript → simplified paraphrase → replay aloud.
- Uses STT on the partner's normal speech, which is reliable. Aphasic speech is not.
- Shows meaning preservation and validation in code.

**Stretch: Communicate.** Reuses the same pipeline. Keywords from the partner's question become large reply chips, spoken with TTS.

**Stretch: personal profile.** A short on-device list of the user's important terms and their preferred help level, stored with SwiftData.
- **Terms:** names, places and phrases, each confirmed by the user or a carer.
- **Prompt:** The profile goes into the Muse Spark prompt, so simplification keeps "Dr. Santos" or "Tuesday physio".
- **Checks and replies:** It also feeds the preserved-terms check and personalises the Communicate reply chips.
- **Adaptation:** Deterministic and user-confirmed only, for example "You've picked 'simplified' 5 times. Make it the default?"
- **Not an agent:** It doesn't learn autonomously, track therapy progress, or adjust therapy.

**Out of scope for the hackathon: Practise.** It needs STT on aphasic speech and a scoring design.

## Devices

- **iPhone only for the hackathon.** It's for daily use, and the whole demo runs on it.
- **iPad later.** Add it back with adaptive layouts for therapy-session and Practise use after the hackathon.
- **Glasses:** DAT pairs through the Meta AI app. Treat glasses as iPhone-only until iPad support is verified.

## Meta models

| Model | Use | Status |
|---|---|---|
| **Muse Spark** (`muse-spark-1.x`, OpenAI-compatible, `https://api.meta.ai/v1`) | Simplify, extract key points and preserved terms, and suggest replies. Structured JSON output (`response_format` json_schema). | Core |
| **Muse Voice Transcribe** (`wss://api.meta.ai/v1/asr/realtime`) | Realtime streaming STT of the partner's speech. 16/24 kHz PCM. Includes speaker attribution. | Core. Fall back to Apple `SpeechAnalyzer` if the proxy or latency fails |
| **Muse Code** | Coding agent during development | Not used. Don't credit it in the README or demo |
| Muse Spark (image input) | Glasses camera frame → context for replies ("what's on the menu?") | Stretch, glasses only |
| Muse Image | Pre-generate picture cards for reply chips at build time | Nice-to-have |
| Muse Wonder | — | Skip. Built for long-running tasks; too slow for live chat |
| SAM 3.1 | — | Skip. No real need |
| Muse Glimmer | Open-weight 30B local multimodal LLM, distilled from Muse Spark. Not TTS. | Skip. Too large for iPhone; not needed |

- **TTS:** No Meta TTS model. Use Kokoro-82M on the device, falling back to `AVSpeechSynthesizer`.
- **Reasoning tokens:** Muse Spark always reasons, and those tokens bill as output. Set `reasoning_effort` low and leave a generous `max_tokens`.
- **Before coding:** Confirm model IDs, pricing and rate limits at dev.meta.ai/docs/models. The pages disagree on versions 1.1, 1.2 and 1.3.

## Architecture

```
┌──────────── iOS app (SwiftUI) ────────────┐   ┌──── Cloudflare Worker (TS) ────┐   ┌──── Meta Model API ────┐
│                                           │   │  holds API key (secret)        │   │                        │
│ 1. Mic audio (phone mic or glasses HFP) ──┼──▶│  /stt  WebSocket proxy        ─┼──▶│ Muse Voice Transcribe  │
│ 2. Live transcript (verbatim)          ◀──┼───│        (adds key in handshake)◀┼───│  (STT)                 │
│                                           │   │                                │   │                        │
│ 3. Transcript + personal profile terms ───┼──▶│  /simplify  HTTPS             ─┼──▶│ Muse Spark             │
│                                           │   │   (json_schema request)        │   │  (simplify, key points,│
│ 5. Codable decode + 2nd validation     ◀──┼───│ 4. validate schema + meaning  ◀┼───│   replies → JSON)      │
│ 6. UI: verbatim | paraphrase (distinct)   │   │    checks, else "unsafe" flag  │   │                        │
│ 7. AVSpeechSynthesizer reads aloud (TTS)  │   └────────────────────────────────┘   └────────────────────────┘
└───────────────────────────────────────────┘
```

Flow for one turn:
1. **STT:** Mic audio streams to Muse Voice Transcribe through the Worker.
2. **Transcript:** The verbatim transcript comes back and is shown on screen.
3. **Request:** When the user taps "Simplify", the app sends the transcript and any personal-profile terms to `/simplify`.
4. **Muse Spark:** The Worker calls Muse Spark with a JSON schema, validates the response, and runs the meaning checks.
5. **App check:** The app decodes the response and validates it again.
6. **Display:** The paraphrase appears beside the transcript, styled differently. If the checks fail, the app shows the verbatim transcript only.
7. **TTS:** Text-to-speech on the device reads the paraphrase or reply aloud.

Stretch: a glasses camera frame goes to `/simplify` as image input to Muse Spark, to give context for reply suggestions.

- **Backend: a Cloudflare Worker in TypeScript, in `backend/`.** It exists to keep the Meta API key off the device. Keep the key in Worker secrets and never commit it. Add basic rate limiting. No database.
- **STT proxy:** The realtime STT authenticates in the first WebSocket JSON frame (handshake), not in an HTTP header. The Worker opens the upstream socket, sends the handshake with the key, waits for the `{"sessionId"}` acknowledgement, then pipes audio and transcript frames both ways. Checked against Meta's docs on 2026-10-27. Leave `languageBias` unset: an English+Tagalog hint made Cebuano-English code-switching worse.
- **iOS app:** `ios/`, SwiftUI.
- **Persistence:** None in the first slice.
  - Never store audio.
  - Transcripts stay in memory for the session.
  - The personal profile (stretch), and any later saved phrases or history, use **SwiftData** on the device.
  - Store only what has a clear reason, and let the user view and delete it.

## Development and coding standards

Each part has its own CLAUDE.md with setup commands and coding standards:
- **iOS app:** `ios/CLAUDE.md`
- **Backend:** `backend/CLAUDE.md`

Shared rules:
- **Validation parity:** `backend/src/simplify/validate.ts` and the iOS `SimplificationValidator` implement the same rules. Change both together, with matching test cases.
- **Privacy in logs:** Never log transcripts, audio, model prompts or outputs, API keys or tokens.
- **Unverified claims:** Mark unverified external API details with `TODO(verify)` until they're confirmed against official docs.
- **Commits:** Small, imperative subject lines, and tests green before committing. Never commit secrets or real user data.

## Output schema (v0, Listen)

```json
{
  "simplified": "string, short sentences",
  "keyPoints": ["string"],
  "preservedTerms": ["names, numbers, times, places, negations from source"],
  "suggestedReplies": ["string"]   // Communicate stretch only
}
```

Deterministic checks in code:
- Each `preservedTerms` item must appear in the source transcript and in `simplified`.
- Negations must be kept.
- Length caps apply.

If any check fails, show the verbatim transcript with a "couldn't simplify safely" note.

## Smart glasses

- **SDK:** DAT (SPM `meta-wearables-dat-ios`).
  - v1.0 stable, rolling out from Sept 30, 2026. Requires iOS 17.2+ and Xcode 26.4+.
  - Requires Developer Mode in the Meta AI app.
  - Mock Device Kit is available for simulator work.
- **Camera:** Accessed through the DAT API.
- **Mic and speaker:** Use standard iOS Bluetooth, not DAT.
  - HFP is 8 kHz mono, which is low quality for STT.
  - Configure HFP before starting the camera stream.
- **Mic placement:** The glasses mic favours the wearer's voice. For Listen, the phone mic may capture the partner better. Test both.
- **Distribution:** The DAT SDK can't ship to the App Store yet.
- **In-lens display (stretch):** Put display output behind a protocol (for example `GlassesDisplay`). The only implementation is an on-phone "glasses view" mock, clearly labelled as a simulated concept. A real DAT display implementation can replace it later.
- **Visual prompts:** Must be possible to switch off.
- **VR/immersive:** Nice-to-have only. Not in the hackathon build.

## Principles

- **Accessibility first:** Large controls, readable text, simple navigation, Dynamic Type.
- **Preserve meaning:** The paraphrase is always visually distinct from the verbatim transcript.
- **Support therapy, don't replace it.** Make no efficacy claims.
- **User controls how much help they get** (off, keywords, simplified).
- **Minimize sensitive data:** No stored audio. Use synthetic or test data only.
- **The model never makes clinical decisions.** Output is structured JSON, validated in code before display.

## Working style

- Be concise and practical. Ship the Listen vertical slice first.
- Challenge scope creep.
- Verify current Meta docs before making technical claims.
- Separate confirmed facts from ideas.
- Never commit API keys.
