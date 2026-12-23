# Notes for AI agents working in this repo

- Owner: Brelsford Software LLC. Apple team **LMW3S3LWP4** (org team, never a personal team).
- `MeditationPractice.xcodeproj` uses folder-synced groups: Swift files under `App/Shared` (iPhone and Watch), `App/iOS`, `App/Watch` or `Tests` join their targets automatically. Keep shared schemes in `xcshareddata`. `Config/` holds the Watch Info.plist and entitlements and is not a synced folder.
- **Builds that need a Mac use Xcode Cloud only.** Never add GitHub Actions macOS runners.
- Don't create App Store Connect records or change Xcode Cloud workflows; Jason does those.
- **No recorded audio in the repo.** Don't commit teachers' recordings or any audio you don't have clear rights to. Audio files are git-ignored. The app's own voice is AVSpeechSynthesizer and the bell is synthesized.
- Script text in `PracticeLibrary.swift` must stay original. Don't paste text from books, courses or other apps.
- Keep personal details about any real practitioner out of the repo, issues and PRs.
- Health claims: the app is a wellness tool. Don't write that it treats, diagnoses or measures "energy", "qi" or meditation quality. Sensors describe the body only.
- Small, clear jobs can be filed as GitHub issues labeled `antigravity`. Keep PRs small.
- Commit author: Jason Brelsford. No Co-Authored-By trailers.
