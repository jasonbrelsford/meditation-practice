# Research: meditation apps that notice the body (Dec 23, 2026)

## The question

Can an app help someone meditate better by noticing what they're doing, with Apple Watch, the iPhone's camera or LiDAR, and guide a qigong practice step by step?

**Short answer:** yes for the body, no for the mind. Sensors can tell how still someone is, how fast and how low they breathe, how their head sits, and whether their heart rate is settling. They can't tell where attention is, or whether "energy" is moving. The app should coach the body and say so plainly.

## What each sensor can really do

| Sensor | Reliable | Not reliable / not available |
|---|---|---|
| Apple Watch (HealthKit workout session, Mind and Body) | Live heart rate about every 5 s; wrist stillness from the accelerometer; session saved to Health | Live beat-to-beat (RR) intervals from the optical sensor aren't exposed to third-party apps; HRV (SDNN) only comes from Apple's own occasional measurements, not on demand |
| iPhone motion (CoreMotion) | Stillness when held or in the lap; breathing rate when the phone rests on the belly lying down; sway when standing with the phone in a pocket | Breathing when sitting with the phone in the lap is weak |
| AirPods (CMHeadphoneMotionManager) | Head pitch and roll: head dropping, chin jutting, tilting, nodding off | Nothing about the eyes |
| Camera (Vision body pose, 2D and 3D) | Posture from a propped-up phone: shoulders up, slumping, head forward; arm position in standing practice | Needs the phone set up facing you, light, and a visible upper body; feels intrusive to many meditators |
| LiDAR / TrueDepth depth | Chest and belly rise for breathing from a distance; research-grade breath tracking is possible | Front-facing only on Face ID phones; rear LiDAR needs the phone pointed at you from 1 to 3 m; battery and heat |
| Optional chest strap (BLE heart rate) | True beat-to-beat intervals for live HRV and coherence biofeedback | Extra hardware |

Sources: Apple developer forums on beat-to-beat data ([thread 746218](https://developer.apple.com/forums/thread/746218)) and heart rate during Mind and Body sessions ([thread 851205](https://developer.apple.com/forums/thread/851205)); Vision 3D body pose ([WWDC23 session 111241](https://developer.apple.com/videos/play/wwdc2023/111241/)).

## Rivals

| App | What it does | Price |
|---|---|---|
| Headspace (Watch app, May 2026) | Reads HRV from Health to prompt 60-second breathing sessions; streaks and Mindful Minutes | Subscription; some breathing free |
| Muse S Athena headband | EEG brain activity and fNIRS during meditation, sleep tracking | About $400 plus optional $12.99/mo or $49.99/yr |
| HRV biofeedback apps (Mirage, Plena, Coherence, BreathHRV and others) | Breathing pacers driven by heart rate or a chest strap | Mostly subscriptions |
| Qi: Qigong & Tai Chi | 200+ guided practices, 3D guide, streaks | Free 22 practices; $4.99/mo or $29.99/yr |
| Universal Healing Tao, Bodhi Medical Qigong, Taichi Temple | Course libraries and videos | Course or subscription |
| Insight Timer | Free library, including several microcosmic orbit audio meditations | Free, with a paid premium tier |

**Gap:** the biofeedback apps measure the body but teach generic breathing. The qigong apps teach forms but notice nothing. Nobody pairs internal qigong practice (small circulation, standing, rooting) with body sensing, and nobody lets people practice to a recording they already own.

## What makes these apps win

- One clear thing to do today, and a streak, rather than a library to browse.
- Short sessions that can stretch longer.
- Feedback that feels kind: "your breathing slowed from 11 to 6" beats a score out of 100.
- No hardware required to start; hardware makes it better.
- Honest wellness framing. Overclaiming ("measures your qi") invites App Store trouble and loses serious practitioners.

## Picked angle

**A qigong practice companion that notices the body.** Guided small circulation and standing practice, sensing for stillness, breath, posture and heart rate, and quiet coaching that only speaks up when the body drifts. Every session ends by grounding: gather at the lower belly, sink to the soles. Freemium later: free guided sessions, paid for more practices, longer programs and Watch insights.
