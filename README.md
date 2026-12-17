# GLIDE

**GLIDE** is an open-source, MIT-licensed macOS desktop AI co-pilot inspired by OpenAI's Skydive.  
Bring your own AI API key (starting with **Google Gemini** on the free tier, plus support for **OpenAI**, **Anthropic Claude**, or any **OpenAI-compatible endpoint** like Ollama / LM Studio / OpenRouter) to see your screen, draw live on-screen visual guides, and operate macOS apps via voice or text.

> **Status:** Version 1.1 for macOS 14+ (Apple Silicon & Intel).

---

## What's New in v1.1

- **First-run onboarding** — Welcome screen walks new users through provider selection, voice dictation type, permissions, and API key setup.
- **Whisper local dictation** — Choose Whisper for voice input that runs entirely on your Mac. No API tokens consumed, no audio leaves your machine.
- **Voice mode no longer ends after a task** — GLIDE keeps listening continuously until you explicitly stop it (press `Esc` ×2, click Stop, or press `Control + Space` again).
- **Logo moved to the top** — The GLIDE island pill now appears below the macOS notch area, larger and more prominent when live mode is active.
- **Updated default models** — Gemini 2.5 is no longer used; defaults now point to current, available Gemini models.
- **Hands-free mode** — Skip all confirmation dialogs for shell, AppleScript, and email for fully autonomous operation.
- **Terminal / Bash command execution** — Available via Settings → Capabilities & Safety. GLIDE can run shell commands, scripts, git, python, and more.
- **Better app & website shortcuts** — Improved understanding of shortcuts for apps like Mail, Calendar, Safari, Chrome, Finder, Terminal, and websites.

---

## Developer Note

Hi everyone,

I am just a class 10th student who built this show sm love :)

I will soon be building a website to download this and a Windows version will be coming soon. This app will get regular updates, and I will also create a Discord channel where you can tell me about errors and the things you want me to add.

SHOW SOME LOVE TO THIS PROJECT AND SHARE IT WITH OTHER PEOPLE ;)

---

## Features

- **Global Summon & Safety Controls:**
  - Press `Control + Space` anywhere to toggle the floating GLIDE HUD.
  - Press `Escape` twice (or move your physical mouse during automation) to immediately pause/yield control back to you.
- **Two Modes (Guide & Pilot):**
  - **Guide Mode (Safe & Read-Only):** Answers questions, inspects files/calendar/mail (read-only), and draws transparent, click-through highlights, circles, arrows, and text callouts over any app.
  - **Pilot Mode (Full Mac Agent):** Creates & edits files, writes & executes code/shell commands, checks & creates Apple Calendar events, reads & drafts/sends Apple Mail, opens apps/URLs, and clicks/types across macOS via `CGEvent` + `AXUIElement`.
- **Safety Guardrails:**
  - Optional inline **Allow / Deny** confirmation before running shell commands, AppleScript, or sending emails.
  - Moving your physical mouse or pressing `Esc` ×2 stops automation immediately.
- **Voice + Text Control:**
  - **Gemini Live (Voice + Screen):** Real-time WebSocket streaming of 16 kHz microphone audio and live `ScreenCaptureKit` screen frames with barge-in interruption and native tool calling.
  - **Whisper Local Dictation:** On-device voice transcription that runs entirely on your Mac — no API tokens, no audio leaves your machine.
  - **Personal Dictation:** Apple's on-device speech recognition for voice commands.
  - **Text / Step-by-Step Mode:** Works with Google Gemini (`generateContent`), OpenAI-compatible vision/tool APIs (OpenAI, OpenRouter, Ollama, LM Studio), and Anthropic Claude.
- **Bring Your Own Key (BYOK):**
  - API keys are stored locally in your macOS Keychain — no GLIDE servers, no accounts, no subscriptions.

---

## Requirements

### To run GLIDE (End Users)
1. **macOS 14.0 (Sonoma) or newer**
2. **An AI API Key** — e.g. a free **Google Gemini API key** from [Google AI Studio](https://aistudio.google.com/)
3. **macOS Permissions** (prompted in Settings / Onboarding):
   - **Screen Recording** (to let the AI see your screen)
   - **Accessibility** (to inspect UI elements, intercept `Esc`×2 / mouse override, and send clicks/keystrokes)
   - **Microphone** (optional, for Live Voice mode)

> **Unsigned App Note:** Because GitHub builds are not Apple-notarized yet, on first launch right-click `GLIDE.app` → **Open** (or run `xattr -cr /Applications/GLIDE.app`).

### To build from source (Developers)
- Xcode Command Line Tools (`xcode-select --install`) or Xcode (Swift 6 / macOS 14+ SDK)

---

## Build & Run Locally

```bash
git clone <your-repo-url> GLIDE
cd GLIDE
chmod +x scripts/package_app.sh
./scripts/package_app.sh
open dist/GLIDE.app
```

To run unit tests:
```bash
swift test
```
*(If building with standalone Xcode Command Line Tools without full Xcode, pass `-Xswiftc -load-plugin-library -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/Frameworks -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/usr/lib`.)*

---

## Architecture

- `Sources/GLIDE/Core/` — Settings, macOS Keychain storage, normalized coordinate math, shared models & action schemas.
- `Sources/GLIDE/System/` — `ScreenCaptureKit` frame capture, `AXUIElement` accessibility tree inspector, `CGEvent` input executor + safety monitor, `AVAudioEngine` 16 kHz / 24 kHz audio pipeline, global hotkey (`Control + Space`).
- `Sources/GLIDE/AI/` — Provider-agnostic `AIProvider` / `LiveSessionProtocol`, Gemini Live WebSocket client (`BidiGenerateContent`), Gemini REST Vision/Tool client, OpenAI-compatible & Claude REST adapters.
- `Sources/GLIDE/UI/` — Menu bar controller, floating Glass HUD, transparent click-through `OverlayWindow` canvas, and Settings / Onboarding window.

---

A quick note from the developer :- Hi everyone I will soon be building a website to download this and windows version will be coming soon, this app will get regular updates, I will also be create a discord channel where yall can tell me the errors and the things u guys want me to add. SHOW SOME LOVE TO THIS PROJECT AND SHARE IT WITH OTHER PEOPLE ;)

## License

MIT License — see [LICENSE](LICENSE).
