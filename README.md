<div align="center">

<img src="Bobi/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width="96" alt="Bobi icon">

# Bobi 啵比

**A little bubble that lives in your Mac's notch: your AI agents, today's meetings, your
to-dos, the weather and your unread chats, in one glance.**

[中文](#中文) · [English](#english)

![macOS 15+](https://img.shields.io/badge/macOS-15%2B-black?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![Code: MIT](https://img.shields.io/badge/code-MIT-green)

</div>

> Bobi is a fork of [Coucou](https://github.com/Louis-CFM/coucou) by Louis Raillé (MIT).
> It is an independent project, not made or endorsed by Coucou's author. See
> [NOTICE.md](NOTICE.md) for what comes from Coucou and what changed.

---

## 中文

啵比是住在 Mac 刘海里的一个小泡泡。

- **AI 代理一目了然**：Claude Code、Codex、Cursor、Gemini CLI 等正在做什么，在刘海里直接看、直接批准。
- **今天** ☀️：像素天气动画（下雨、刮风、打雷都会动）、今天的会议（一键「加入会议」，支持腾讯会议、飞书、钉钉、Zoom、Google Meet、Teams）、今天的待办（与 iPhone「提醒事项」同步，输入「下午3点 交报告」自动识别时间）。
- **日历** 📅：月历和选中那天的日程。
- **会前提醒**：会议前 10 分钟和 1 分钟自动展开刘海；收起时显示「12′」倒计时，平时显示天气。
- **聊天未读数**：微信、钉钉等的未读数（只读 Dock 角标上的数字，从不读消息内容）。
- **听写、通话笔记、记忆、小代理**：沿用 Coucou 的功能。
- 啵比的颜色可以在设置里选（默认薰衣草）。

所有数据留在你的 Mac 上；天气只会把你设置的城市名发给 Open-Meteo。

### 从源码运行

需要 macOS 15+、Xcode 16+、[XcodeGen](https://github.com/yonaskolb/XcodeGen)，以及钥匙串里的 Apple Development 证书。

```bash
brew install xcodegen
./scripts/dev-install.sh
```

---

## English

Bobi is a little bubble living in your Mac's notch.

- **Your AI agents at a glance**: what Claude Code, Codex, Cursor, Gemini CLI and others are
  doing, with approvals right in the notch.
- **Today** ☀️: a pixel weather scene, today's meetings with **Join** (Tencent Meeting, Feishu,
  DingTalk, Zoom, Google Meet, Teams), and today's to-dos from Reminders, typed with their time.
- **Calendar** 📅: the month and the chosen day.
- **Meeting reminders** open the notch 10 and 1 minutes before; the compact notch counts down
  the last hour and shows the weather the rest of the time.
- **Unread chats**: WeChat, DingTalk and others, from their Dock badges — never their messages.
- **Dictation, call notes, Memory and agents**, inherited from Coucou.
- Pick Bobi's colour in Settings (lavender by default).

Everything stays on your Mac; the weather sends only your city's name to Open-Meteo.

### Run from source

macOS 15+, Xcode 16+, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and an "Apple
Development" certificate in your keychain.

```bash
brew install xcodegen
./scripts/dev-install.sh
```

The memory engine (`brain/`) is a Node package: `npm install -g bobi-brain`, then `brain index`.

## Licence

- **Code:** [MIT](LICENSE) — © 2026 Louis Raillé (Coucou) and © 2026 Donell (Bobi).
- **Name, character, icons, sounds and room:** © Donell — see [LICENSE-ASSETS.md](LICENSE-ASSETS.md).
- **Where it comes from, and third-party material:** [NOTICE.md](NOTICE.md).
