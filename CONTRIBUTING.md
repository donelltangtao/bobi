# Contributing to Bobi

Thanks for helping! Bobi is a native macOS app (Swift 6, SwiftUI + AppKit).

1. `brew install xcodegen`, then `./scripts/build.sh` (Debug, signed with your Apple Development
   certificate) or `./scripts/dev-install.sh` (installs it in /Applications).
2. Run the tests that cover what you changed: `scripts/test-*.sh`, `scripts/test-*.py`, and the
   standalone ones in `Bobi/Tests/` (see the command at the top of each file).
3. New user-facing text goes through `String(localized:)` with English, Simplified and
   Traditional Chinese in `Bobi/Resources/Localizable.xcstrings`.
4. Open a pull request on https://github.com/donelltangtao/bobi.

Please don't add Coucou's or anyone else's artwork: see [LICENSE-ASSETS.md](LICENSE-ASSETS.md)
and [NOTICE.md](NOTICE.md).
