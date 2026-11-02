# Demo script

A plan for the 2–3 minute demo video. Every conversation below is made up: no real patient, doctor or family data.

## Before recording

- **Build:** install the latest TestFlight build and check Kokoro speaks.
- **Settings:**
  - How much help: **Simpler sentences**
  - Reading speed: **Slow**
  - Voice: whichever sounds clearer
  - Offline mode: **off**
- **Phone:** Do Not Disturb on, volume up, recording with the iPhone's screen recording and the microphone on.
- **Person:** have a second person read the "speaker" lines, so the app hears a different voice than yours.
- **Retakes:** clear the words between takes with **Clear**.

## Shot list

| Time | On screen | Say (voice-over) |
|---|---|---|
| 0:00–0:20 | Title card, then the Listen screen | "After a stroke, my brother has aphasia. He hears people fine, but fast speech is hard to follow, and finding words to answer is harder. HearThrive helps in that moment." |
| 0:20–0:55 | **Scenario 1.** Tap **Listen**. The speaker reads the doctor lines. The exact words appear live. Tap **Stop listening**. | "Muse Voice Transcribe turns their speech into text as they talk, including our mix of Cebuano and English at home." |
| 0:55–1:20 | The simpler words appear beside the exact words. Point at the times and the "don't". Tap **Read aloud**. | "Muse Spark rewrites it in short sentences. Names, numbers, times and 'not' are checked in code, in the Worker and again on the phone. If a check fails, he sees the exact words instead of a guess. Kokoro reads it slowly, on the phone." |
| 1:20–1:45 | Tap **Respond**. Show **Quick responses**, then **Suggested responses**. Tap one, and it's spoken out loud. Briefly show **Type your own response**. | "To answer, he taps a response. Yes and No are always in the same place. Muse Spark suggests replies that fit what was said, and they can't add times or facts that weren't said." |
| 1:45–2:10 | **Scenario 3.** **More → Read text aloud** on a printed sign or letter. | "The same help works for things he reads: a sign, a menu or a letter, using the iPhone camera or Meta glasses." |
| 2:10–2:30 | **More → Glasses view**. Show the flip and the simulated panel. | "This is a concept of what a glasses display could show. It's simulated on the phone; we don't have display glasses." |
| 2:30–2:50 | Settings: How much help, Voice, Offline mode. End on the Listen screen. | "He decides how much help he gets. Offline mode runs entirely on the iPhone. It's a prototype, not a medical device, and it only restates what was said. Built for my brother, and for anyone who needs a little more time to understand." |

Cut scenario 3 or the glasses view if the video runs long. Keep scenarios 1 and the responses: they're the core.

## Synthetic scenarios

### 1. Doctor's appointment (main demo)

> Hi, it's the clinic calling. Your appointment with Dr. Santos is moved to Tuesday at 3:30. Please don't eat anything after midnight the night before, because we're doing a blood test. If you can't come, call us back before Monday.

What the simpler words must keep: **Dr. Santos**, **Tuesday**, **3:30**, **midnight**, **Monday**, and **don't eat**.

### 2. Family plans, Cebuano and English mixed

> Kumusta ka? Dili ko makaadto ugma kay naa koy trabaho. But I can come on Saturday morning, around 10. Bring the photos, okay?

Shows code-switching. The simpler words come back in English, and must keep that they **can't come tomorrow** and **Saturday, around 10**.

### 3. Something to read

A printed note, for Read text aloud:

> PHARMACY CLOSED SUNDAY. Open Monday to Saturday, 9 AM to 6 PM. Prescriptions ready after 2 PM.

## Backup plans

- **Network down or slow:** turn on **Offline mode**. Speech to text and simpler words then run on the iPhone (simpler words need Apple Intelligence). Say so in the voice-over.
- **A "couldn't simplify safely" note appears:** keep it in the video. It shows the safety check working.
- **Glasses don't connect:** use the iPhone camera for Read text aloud. Don't claim it worked with glasses unless it did.

## Don't claim

- That it improves recovery or replaces therapy.
- That the glasses view runs on real display glasses.
- VoiceOver support (not tested yet).
