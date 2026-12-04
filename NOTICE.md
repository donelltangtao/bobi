# NOTICE — where Bobi comes from

Bobi (啵比) is a fork of **Coucou** by **Louis Raillé**, a free and open-source Mac app for
the notch.

- Original project: https://github.com/Louis-CFM/coucou
- Forked from commit `2164348de3e8db2a2d5b5572073f53f8517d7761` (2026-12-03)
- Coucou's **source code** is licensed under the MIT License. Bobi keeps that license and
  Louis Raillé's copyright notice in [LICENSE](LICENSE), as the MIT License requires.

Bobi is an independent project. It is **not** made, endorsed or supported by Louis Raillé
or by the Coucou project. Please don't report Bobi's problems to Coucou.

## What Bobi does not use from Coucou

Coucou's name and artwork are not covered by its MIT License (they are © Louis Raillé, all
rights reserved — see Coucou's `LICENSE-ASSETS.md`). Bobi uses **none** of them:

| Coucou | In Bobi |
|---|---|
| The names "Coucou" and "Mochi" | Renamed to Bobi / 啵比 everywhere: interface, code, files, settings, bundle id `app.bobi.mac` |
| The Mochi character (a squircle drawn in code) | A new character: a round see-through bubble with a rainbow rim and rising bubbles, in a colour the user picks |
| App icon and menu bar icon | New icons, drawn by `scripts/make-icons.swift` |
| The 28 sounds | New sounds, synthesised by `scripts/make-sounds.py` (no samples) |
| The room illustration | A new room, drawn by `scripts/make-room.swift` |
| Images, GIFs, videos in `docs/media/` and `design/` | Removed |
| The website (`docs/*.html`) | Removed |

## What changed

Removed from Coucou:

- The Android and iPhone apps, and the iCloud/APNs relay they used.
- Coucou Cloud (the paid service) and everything that talked to it.
- Every link to the author's own services: his update feed, his relay, his website, his
  donation page, his GitHub app, the App Store review prompt, his personal project colours.
- The App Store build.

Added in Bobi:

- **Today** (☀️ in the notch): a pixel weather scene, today's meetings with Join, and today's
  to-dos from Reminders, typed with their time ("下午3点 交报告").
- **Calendar** (📅): the month and the chosen day's events.
- Meeting reminders that open the notch, and a countdown in the compact notch.
- Weather in the compact notch; unread counts of WeChat, DingTalk and other chat apps (from
  their Dock badges, never their messages).
- Chinese wake words ("OK 啵比"), Simplified and Traditional Chinese for every new string.

## Bobi for Windows

`windows/` is Coucou for Windows (Tauri, MIT) renamed and redrawn as Bobi: the bubble character
(`windows/src/bobi/appearance.ts`), the icons (`scripts/make-windows-icons.py`, from Bobi's Mac icon)
and the Mac's sounds. Its update check points at this repository's `windows-v*` releases. The
author's donation and Botan links are removed.

The phone link in `windows/src-tauri/src/phone_link/` is © 2026 Rhytam Biswas, MIT
([LICENSES/phone-link-MIT-Rhytam-Biswas.txt](LICENSES/phone-link-MIT-Rhytam-Biswas.txt)). There is no
Bobi Android app, so its settings page is hidden and it stays off.

## Third-party material

| What | Where | Licence |
|---|---|---|
| FluidAudio (speech-to-text on the Neural Engine) | Swift package | Apache-2.0 |
| Speech models: NVIDIA Parakeet, the speaker diarizer, Alibaba FunASR's Paraformer-large (zh) in FluidInference's CoreML conversion | not in the repo or the app: downloaded at run time, when the user clicks Download, from Hugging Face, the hf-mirror.com mirror or an address the user sets | their own licences, on each model's page: Parakeet CC BY 4.0; Paraformer from FunASR (github.com/modelscope/FunASR, upstream model `iic/speech_paraformer-large_asr_nat-zh-cn-16k-common-vocab8404-pytorch`), whose model licence asks that the source and authors be credited — this line does that |
| Crew: the ACP adapters `@agentclientprotocol/claude-agent-acp` and `@agentclientprotocol/codex-acp` (github.com/agentclientprotocol), and the MCP memory server `@modelcontextprotocol/server-memory` (github.com/modelcontextprotocol/servers) | not in the repo or the app: installed with npm at run time into ~/Library/Application Support/Bobi/Crew/adapters, when the user starts a Crew; they run the Claude Code and Codex the user already has | Apache-2.0 (the adapters, the memory server; parts of the memory server MIT). The Crew design (lead, teammates, shared board) follows AionUi's Team Mode (github.com/iOfficeAI/AionUi, Apache-2.0): ideas only, no code copied |
| Brand logos in the room (Stripe, GitHub, Vercel, n8n, Cal.com) | `Bobi/Assets.xcassets/Room/RoomLogo*` | Simple Icons, CC0 1.0 |
| Weather data | fetched at run time from api.open-meteo.com | Open-Meteo, data under CC BY 4.0 — "Weather data by Open-Meteo.com". The free API is for non-commercial use; a commercial Bobi needs an Open-Meteo subscription or another source |
| `bobi-brain` dependencies (better-sqlite3, commander, the MCP SDK…) | `brain/package.json` | Their own licences, see `brain/node_modules/*/LICENSE` after `npm install` |
| go-whatsapp-web-multidevice (optional WhatsApp gateway) | downloaded only when the user installs it | its own licence (MIT), from its GitHub releases |

Bobi's own name, character, icons, sounds and room are covered by
[LICENSE-ASSETS.md](LICENSE-ASSETS.md).
