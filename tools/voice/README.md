# The guide's voice

The app plays one short recording per script line. `lines.json` is the script:
clip id to the exact words. Chinese point names are spelled the way they
should sound (Shyah Dahn-tyen, Hway-yin, Ming-mun), which also helps the
phone's own voice.

## Files

- `lines.json`: every line the app can say.
- `gen_swift.py`: writes `App/Shared/VoiceLines.swift` from `lines.json`. Run it after any change.
- `batches.json`: which clips are recorded together in one take.
- `make_batches.py`: prints each batch's text with 2.5 second breaks, ready to paste.
- `split_batch.py N take.mp3`: cuts take N on its pauses into `App/iOS/Voice/<clip>.m4a`.
  It stops if the pause count is wrong, so clips are never mislabeled.

## Recording

Voice used for the trial takes: ElevenLabs "Tyler - Calm Guided Meditation &
Sleep" with the Multilingual v2 model, one take per batch.

## Licence

Only commit clips made under a plan whose terms allow use in an app that is
sold. ElevenLabs' free plan does not. Clips made on a free plan can't be
reused later; record them again after upgrading. To commit clips, add
`!App/iOS/Voice/*.m4a` to `.gitignore`, and credit the voice in `AboutView`.

Until clips are in the app, `VoicePlayer` reads each line with the best
installed iOS voice (Premium, then Enhanced, then default).
