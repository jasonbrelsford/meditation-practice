# Plan

## Now (this PR)
- iPhone app: Small Circulation, Standing Root, Follow your own recording, history, safety page.
- Noticing: phone stillness and breath, AirPods head drift, Watch heart rate (Watch app on its own scheme).
- Unit tests for the session scripts, breath counting, stillness, coaching and recording maps.

## Next
1. First Xcode Cloud build to TestFlight (Jason sets up the app record and workflow once on his Mac).
2. Embed the Watch app in the iPhone app once the iPhone build is green, and let the iPhone start the Watch session (`HKHealthStore.startWatchApp`).
3. Save sessions as Mindful Minutes in Health.
4. A better voice: the app now plays recorded clips (one per line in `tools/voice/lines.json`). Record them with a voice licensed for a sold app and add them to `App/iOS/Voice/`.
5. Camera posture check: a 10-second "set up" step with Vision body pose before standing practice.
6. Programs: a 21-day rooting program (more standing, belly breathing, walking), not just single sessions.
7. Name, App Store listing and pricing (freemium: free guided sessions; paid programs and Watch insights).

## Later
- LiDAR breath tracking from a phone on a stand.
- Optional BLE chest strap for live HRV and resonance breathing.
- Android.
