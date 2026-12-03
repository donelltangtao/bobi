# Bobi — guide for AI coding agents

Bobi (啵比) is a native macOS app (`Bobi/`): a bubble character living in the MacBook notch
that shows AI coding agent sessions (Claude Code, Codex, Gemini CLI, Antigravity and more),
today's weather, meetings and to-dos, a calendar, unread chats, and lets the user approve,
answer, chat, dictate and drop files from the notch. It is a fork of Coucou (MIT) —
see NOTICE.md before touching anything about names, artwork or licences.

## Where things are
- `Bobi/Sources/App/` — the Mac app. `Bobi/Sources/BobiKit/` — the character (BotEngine,
  outfits, BobiAppearance), pills, diff, models.
- `Bobi/Sources/BobiKit/PillCatalog.swift` — every declared pill (id, colour, category).
- Today, Calendar and reminders: `CalendarEngine.swift` (pure, tested), `CalendarController.swift`
  (EventKit), `CalendarViews.swift`, `WeatherScene.swift`. Unread chats: `MessageBadgeEngine.swift`
  (pure, tested), `MessageBadges.swift` (Dock badges through Accessibility).
- `Bobi/project.yml` — XcodeGen project (never edit the `.xcodeproj` by hand).
- `brain/` — `bobi-brain`, the Node memory engine and local agents (`brain` CLI).
- `scripts/make-sounds.py`, `scripts/make-icons.swift`, `scripts/make-room.swift` — make every
  sound, icon and the room. Change the artwork there, never by dropping files in.

## Build
```
./scripts/build.sh            # Debug, signed with your "Apple Development" certificate
./scripts/dev-install.sh      # the same, installed in /Applications (permissions kept)
```

## Rules
- Swift 6, SwiftUI + AppKit. No third-party dependencies unless truly unavoidable. The
  character is drawn in code (`Canvas` + `TimelineView`), no Rive/Lottie/images.
- Never add Coucou's or anyone else's name, character, icons, sounds or images. Bobi's own
  assets are © Donell (LICENSE-ASSETS.md). Keep LICENSE's two copyright lines as they are.
- Secrets live in the Keychain, never on disk or in git.
- No telemetry. Network calls only to services the user configured (Open-Meteo only once a
  weather city is set).
- Never block Claude Code: if the app doesn't answer, the hook exits immediately.
- Never overwrite `~/.claude/settings.json`: dated backup, merge, show the diff, write only after
  the user confirms.
- Never send an email or approve a Claude Code or Codex permission without an explicit click.
- Performance: 0 % CPU when the island is hidden; animations only while their view is shown.
- Keep the bundle identifier `app.bobi.mac` (Keychain items, preferences and permissions
  depend on it). Pill IDs are stable contract values: never rename one.
- New user-facing text: `String(localized:defaultValue:)` with en, zh-Hans and zh-Hant in
  `Bobi/Resources/Localizable.xcstrings`; `python3 scripts/test-localization.py` checks it.
- Every release adds its CHANGELOG.md section and its What's new entry in
  `Bobi/Resources/whats-new.json` (16 languages); `python3 scripts/test-whats-new.py` checks it.
