# Notes for AI agents working in this repo

- Owner: Brelsford Software LLC. Apple team **LMW3S3LWP4** (org team, never a personal team).
- `MeditationPractice.xcodeproj` uses folder-synced groups: Swift files under `App/Shared` (iPhone and Watch), `App/iOS`, `App/Watch` or `Tests` join their targets automatically. Keep shared schemes in `xcshareddata`. `Config/` holds the Watch Info.plist and entitlements and is not a synced folder.
- **Builds that need a Mac use Xcode Cloud only.** Never add GitHub Actions macOS runners.
- Don't create App Store Connect records or change Xcode Cloud workflows; Jason does those.
- **No recorded audio you don't have clear rights to.** Never commit teachers' recordings. Audio files are git-ignored. The only audio that may be committed is the guide's own voice clips in `App/iOS/Voice/` (`<voice>_<clip>.m4a`), and only ones made under a licence that allows use in a sold app (see `tools/voice/README.md`). The bell is synthesized.
- The guide's voice is recorded clips, one per script line. `tools/voice/lines.json` holds every line; `App/Shared/VoiceLines.swift` is generated from it by `tools/voice/gen_swift.py`. Every `Step` lists its `clips`. Voices are listed in `tools/voice/voices.json` and recorded by the `orbit-voices` Worker in `tools/voice/worker/`; the user picks one in session setup. A clip that isn't in the app is spoken by the best installed iOS voice, so sessions work before recordings exist. If you change a line, record that clip again.
- The body figure lives in `tools/figure/geom.py` (outline, arm, point positions, label sides). Run `tools/figure/gen_swift.py` to write `App/Shared/BodyFigure.swift`. Labels are placed by `DiagramLayout` (shared with `Tests/DiagramLayoutTests.swift`), which shrinks the font until nothing overlaps. `tools/figure/render.py --check` runs the same check in Python, and `render.py OUT_DIR` draws preview pictures (a mirror of the layout, not a real screenshot).
- Script text in `PracticeLibrary.swift` must stay original. Don't paste text from books, courses or other apps.
- Keep personal details about any real practitioner out of the repo, issues and PRs.
- Health claims: the app is a wellness tool. Don't write that it treats, diagnoses or measures "energy", "qi" or meditation quality. Sensors describe the body only.
- Small, clear jobs can be filed as GitHub issues labeled `antigravity`. Keep PRs small.
- Commit author: Jason Brelsford. No Co-Authored-By trailers.
