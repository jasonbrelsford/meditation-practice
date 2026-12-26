# meditation-practice

Working name **Orbit**: an iPhone app (with an Apple Watch companion) that guides qigong meditation and gently notices what the body is doing.

**First practice:** the small circulation (microcosmic orbit). A voice calls each point while a ball of light slides around a diagram, then every session gathers at the lower belly and sinks attention to the soles of the feet.

## What's in this first pass

- **Small Circulation:** settle, breathe into the belly, then 1 to 20 rounds of the nine points at a slow, steady or brisk pace. Points can be called by their Chinese names, plain names or both.
- **Standing Root:** a zhan zhuang ("embrace the tree") stance practice that pours the weight into the soles and lengthens the out-breath.
- **Follow your own recording:** import a guided track you own, tap as each point is called once, and from then on the ball follows the recording by itself. The audio stays on the phone.
- **Noticing:** iPhone motion for stillness, breath counting with the phone on the belly, AirPods for head drift, and Apple Watch heart rate. Gentle coaching lines, at most one every 90 seconds, only about the body.
- **History:** sessions saved on the device, with streak, minutes, stillness, breathing and heart rate.

The bell is synthesized. The guide's voice plays recorded clips from `App/iOS/Voice/`; until those are added, the phone's best installed voice reads the same lines. See `tools/voice/README.md`.

## Building

- Open `MeditationPractice.xcodeproj`. Folders under `App/Shared`, `App/iOS`, `App/Watch` and `Tests` are synced, so new Swift files join their targets on their own.
- Team: Brelsford Software LLC (`LMW3S3LWP4`). Bundle ID `com.brelsfordsoftware.meditationpractice`, Watch app `.watchkitapp`.
- Builds run on **Xcode Cloud only**. No GitHub Actions macOS runners.
- The Watch app is embedded in the iPhone app (Embed Watch Content), so every TestFlight build carries both. Xcode Cloud sets one build number for both; the version comes from the project, so they match.

## Docs

- `docs/VOICE-RULE.md`: when the guide's voice may speak (only when needed, never on a timer).

- `docs/RESEARCH.md`: rivals, pricing, and what Apple's sensors can and can't tell.
- `docs/QIGONG-SESSION.md`: the points, their order, and how the guided session is built.
- `docs/PLAN.md`: what comes next.
