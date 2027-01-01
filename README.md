# meditation-practice

Working name **Orbit**: an iPhone app (with an Apple Watch companion) that guides qigong meditation and gently notices what the body is doing.

**First practice:** the small circulation (microcosmic orbit). A voice calls each point while a ball of light slides around a diagram, then every session gathers at the lower belly and sinks attention to the soles of the feet.

## What's in this first pass

- **Small Circulation:** settle, breathe into the belly, then 1 to 20 rounds of the nine points at a slow, steady or brisk pace. Points can be called by their Chinese names, plain names or both.
- **Standing Root:** a zhan zhuang ("embrace the tree") stance practice that pours the weight into the soles and lengthens the out-breath.
- **Follow your own recording:** import a guided track you own, tap as each point is called once, and from then on the ball follows the recording by itself. The audio stays on the phone.
- **Noticing:** iPhone motion for stillness, breath counting with the phone on the belly, AirPods for head drift, and Apple Watch heart rate. Gentle coaching lines, at most one every 90 seconds, only about the body.
- **During a session:** a settings button shows every setting of the practice, and the Apple Watch shows time left, pause, length, sound level and End, which ends the session on both. Optional stay-awake taps (off by default, never in Sleep) tap the wrist when the head drops suddenly with AirPods in, or the wrist slumps after a long still spell.
- **Help improve Orbit (switched off):** an opt-in switch to share short, anonymous session summaries. Nothing is shown, kept or sent until `OrbitSharing.isOpen` is turned on, which waits for Jason to approve the wording and the new privacy policy.
- **History:** sessions saved on the device, with streak, minutes, stillness, breathing and heart rate.

The bell is synthesized. The guide's voice plays recorded clips from `App/iOS/Voice/`; until those are added, the phone's best installed voice reads the same lines. See `tools/voice/README.md`.

## Building

- Open `MeditationPractice.xcodeproj`. Folders under `App/Shared`, `App/iOS`, `App/Watch` and `Tests` are synced, so new Swift files join their targets on their own.
- Team: Brelsford Software LLC (`LMW3S3LWP4`). Bundle ID `com.brelsfordsoftware.meditationpractice`, Watch app `.watchkitapp`.
- Builds run on **Xcode Cloud only**. No GitHub Actions macOS runners.
- The Watch app is embedded in the iPhone app (Embed Watch Content), so every TestFlight build carries both. Xcode Cloud sets one build number for both; the version comes from the project, so they match.

## Orbit Plus

Free for everyone: Small Circulation, Standing Root, Open Sit, all of Sleep, Pandora and the phone voice, the default sound, Watch heart rate and the breathing test. Orbit Plus adds the Deepening path, the four other voices, the extra sounds, Your patterns and voice commands. Nothing in the price depends on sharing data (App Review Guideline 5.1.1).

The products live in App Store Connect, which sets the prices. `App/iOS/OrbitPlus.swift` lists their ids:

| Product id | Type | Price |
|---|---|---|
| `com.brelsfordsoftware.meditationpractice.plus.monthly` | Auto-renewable, group "Orbit Plus" | $3.99 a month |
| `com.brelsfordsoftware.meditationpractice.plus.yearly` | Auto-renewable, same group | $29.99 a year |
| `com.brelsfordsoftware.meditationpractice.plus.lifetime` | Non-consumable | $69.99 once |

Privacy policy: `docs/PRIVACY.md`.

## Docs

- `docs/VOICE-RULE.md`: when the guide's voice may speak (only when needed, never on a timer).

- `docs/RESEARCH.md`: rivals, pricing, and what Apple's sensors can and can't tell.
- `docs/QIGONG-SESSION.md`: the points, their order, and how the guided session is built.
- `docs/PLAN.md`: what comes next.
