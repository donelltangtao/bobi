# Bobi for Windows (and Linux)

Bobi doesn't get a notch on a PC, so it lives at the top of your screen instead: a small island
where a Mac has its notch. Watch your AI coding agents work, approve their requests, answer their
questions, chat, drop a file — without leaving what you're doing.

This is the Tauri app (Rust in `src-tauri/`, TypeScript in `src/`, the `bobi-hook` relay in
`hook/`). It comes from Coucou for Windows by Louis Raillé (MIT); the phone link
(`src-tauri/src/phone_link/`) is by Rhytam Biswas (MIT, `../LICENSES/phone-link-MIT-Rhytam-Biswas.txt`).
See `../NOTICE.md`.

## Build it yourself

Windows 10/11 with Node 22, Rust (MSVC) and the WebView2 runtime:

```
cd windows
npm ci
npm run pack        # → windows/release/Bobi-Windows-<version>-setup.exe and .msi
```

The installers are not code-signed yet: Windows SmartScreen shows "Windows protected your PC" the
first time. Click **More info**, then **Run anyway**.

`npm test` runs the frontend tests; `cargo test` in `src-tauri/` the Rust ones.
