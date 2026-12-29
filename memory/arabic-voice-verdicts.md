---
name: arabic-voice-verdicts
description: "Faris's own verdicts on Arabic narration voices (2026-11-25): Abdullah = the Saudi Najdi voice to use; Ali, Raed, Jeddawi, Fahad not wanted; Khaled = formal fusha; Khalit Jeddah = commercials"
metadata:
  type: feedback
---

On 2026-11-25 Faris listened to 15 ElevenLabs samples (`eleven_v3`, same two Najdi sentences) after rejecting a
Sahalat how-to video twice for "not Saudi" narration, and said: "save my feedback on the voices for the future!!!
you keep fucking forgetting!!!". His verdicts, his words:

| Voice | ElevenLabs id | His verdict | Use |
|---|---|---|---|
| **Abdullah - Saudi Arabic Narrator** | `usjDi9nBY6UHvtKrL4ba` | "realistic saudi najdi"; "go with this" | THE default Saudi male voice |
| lib-Ali - calm & Deep Arabic Saudi Narrator | `MI88rOZjXbH22N8KHXUo` | "I'm not a fan" | do not use (it was my earlier default; with tashkeel + tempo 1.15 he called it "not saudi") |
| Khaled Alnajjar | `drMurExmkWVIH5nW8snR` | "fusha fancy deep voice, white plain formal arabic, originally palestinian but the palestinian kind of is not showing" | formal standard-Arabic narration only, not for a Saudi sound |
| Khalit - Saudi Jeddah | (shared library, search by name) | "pretty good for a commercial but energy is low" | commercials, if energy can be raised |
| Raed Alotaibi - Saudi Arabic Najdi | (shared library) | "realistic, a bit more like he's preaching, kind of annoying" | avoid |
| Jeddawi - Calm, Confident | (shared library) | "makes a few mistakes in speech, don't use it" | never |
| Fahad - Saudi, Warm & Confident | (shared library) | "labenese, not great" (sounds Lebanese to him) | never |

Not judged in that round: Laloosh (female, his earlier "amazing" pick, `albaa6OioIhKtKdCEkQw`), Hana, Khalid
Alghamdi, Khaled Calm, Ali Ahmed, and the no-tag variants.

**Why:** a voice's library label ("Saudi") does not mean it sounds Saudi to a Saudi; only his ear decides, and he had
to repeat himself.

**How to apply:** for any Saudi / Najdi narration (Sahalat, business-nofomo, DoomScroll, anything of his) use
**Abdullah** with the agreed recipe: `eleven_v3`, RAW text with NO tashkeel, `[Najdi accent]` prefixed on every
beat, natural speed, one TTS call per sentence, Najdi wording (not formal Arabic). Never add diacritics to the
spoken text to "fix" pronunciation: rephrase the word. Before using any voice not in this table, send him a
sample first. The sample set and the two test sentences are in the Sahalat repo at
`marketing/howto-videos/out/voice-samples/` (README lists every recipe); this table is also kept at
`marketing/howto-videos/VOICE-VERDICTS.md` there and `saudi-tts/VOICE-VERDICTS.md` in business-nofomo.
