# AMS Form Check

Film a swim stroke, a golf swing or a run. See it slowly, beside last time, with lines drawn on.

One app for iPhone, iPad and Mac (SwiftUI, iOS 26 / macOS 26).

- The videos stay in Photos. Form Check keeps only a small list in iCloud Drive (`formcheck.json`): which video, which movement, the cut, the lines, the notes.
- `Core/` holds the rules (tested with `swift test --package-path Core`), `App/` the screens.
- `xcodegen generate` makes the Xcode project (it is not in git).
- `-demo` starts the app on invented sample clips, never on real data.
- Details: `Docs/SPEC.md`.

Nothing real ever goes into this repository: every example, test and picture uses invented clips.
