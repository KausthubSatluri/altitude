# Altitude

Altitude is an open-source, local-first computer-use assistant for macOS. Press **⌃Space**, say or type what you
want ("make the title bold", "where do I turn on dark mode?"), and Altitude sees your screen, moves its own cursor,
clicks, types, and draws arrows and checklists over your apps. It is a native, double-clickable Mac app with its own
window, icon and menus.

<p align="center">
  <img src="docs/media/altitude-calculator.gif" width="49%" alt="Altitude opens Calculator, clicks 1 2 × 3 4 =, checks the display shows 408 and reports it">
  <img src="docs/media/altitude-guide.gif" width="49%" alt="Asked which buttons clear and answer, Altitude circles and labels AC and = in Calculator without clicking">
</p>
<p align="center"><sub>Left: "Open Calculator and click its buttons to work out 12 times 34". Right: "Show me which button clears
everything and which one gives the answer. Point at them, don't click." Real, unedited runs with the Claude Code CLI
(haiku), trimmed and cropped.</sub></p>

It works with any model:
- **Your coding-agent subscription:** the Claude Code CLI (the default) or the Codex CLI. No API key needed.
- **Local:** Ollama, LM Studio, llama.cpp or MLX.
- **Hosted:** any OpenAI-compatible API, Anthropic, Google Gemini, OpenRouter or Groq.

Speech recognition (Whisper) and the optional spoken status (Kokoro, off by default) run on your Mac.

Licensed under Apache-2.0. This is an independent project and is not affiliated with OpenAI.

## Requirements

- macOS 14 Sonoma or later. Universal binary: Apple silicon and Intel.
- About 150 MB of RAM idle, about 650 MB with voice in and out loaded. It runs on an 8 GB MacBook Air.
- A model. The default is the [Claude Code CLI](https://docs.anthropic.com/en/docs/claude-code) (`claude`, signed in).

## Install

1. Download `Altitude.dmg` from [Releases](https://github.com/carbongotfound/altitude/releases/latest).
2. Open it and drag **Altitude** into **Applications**.
3. Open Altitude from Applications.

### "Apple could not verify Altitude" (first launch only)

Altitude is free and open source, and it isn't notarized by Apple (that needs a paid developer account), so macOS
blocks the first launch. Allow it once in System Settings:

1. Open Altitude. When macOS says it can't verify it, click **Done** (not Move to Trash).
2. Open **System Settings › Privacy & Security**.
3. Scroll down to **Security**. Next to "Altitude was blocked to protect your Mac", click **Open Anyway**.
4. Enter your password or use Touch ID, then click **Open Anyway** again.

macOS remembers this, so you only do it once. **Open Anyway** shows up for about an hour after the blocked launch.
If you don't see it, open Altitude again and go back to step 2.

On macOS 14 you can also right-click Altitude in Applications, choose **Open**, then **Open**. (macOS 15 and later
removed that shortcut.)

If you're comfortable with Terminal, this does the same thing:

```sh
xattr -dr com.apple.quarantine /Applications/Altitude.app
```

You can also [build it yourself](#build-from-source), and then macOS doesn't block it at all.

On first launch, a setup sheet asks for:

| Permission | Why | Required |
|---|---|---|
| Screen Recording | to see the screen | yes |
| Accessibility | to click and type | yes, for acting (without it Altitude shows where it would click) |
| Microphone | to talk to it | optional |

**Allow** opens the right System Settings pane, with a small panel beside it holding an Altitude tile. Drag the tile
into the list, or switch Altitude on if it is already listed. macOS only applies Screen Recording after a relaunch,
so the panel offers **Reopen Altitude**.

**Switched on but Altitude still doesn't see it?** That happens after updating from 1.0.0 or 1.0.1: macOS keeps the
switch for the old copy, and it no longer applies. Click **On but not detected? Reset and reopen** in that panel, or
run this, quit and reopen Altitude, and allow it again:

```sh
tccutil reset All dev.altitude.Altitude
```

From 1.0.2 on, releases share one signature, so updates keep your permissions.

### Voice

Voice input works out of the box: the English Whisper model (base.en, 57 MB) ships inside the app and runs offline.
When you open Altitude with the shortcut, it starts listening; **click the pill to type instead**. Turn that off in
Settings › General › "Listen when Altitude opens". Optional extras, downloaded once:

```sh
M=~/Library/Application\ Support/Altitude/models; mkdir -p "$M"
# More accurate speech recognition (190 MB): pick "small.en" in Settings › Voice afterwards.
curl -L -o "$M/ggml-small.en-q5_1.bin" https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.en-q5_1.bin
# Spoken status updates (Kokoro TTS, off by default; turn on in Settings › Voice)
curl -L https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-int8-multi-lang-v1_1.tar.bz2 | tar -xj -C "$M"
mv "$M/kokoro-int8-multi-lang-v1_1" "$M/kokoro"
```

## Use

| Action | How |
|---|---|
| Open or close Altitude | **⌃Space** (change it in Settings), the Dock icon, or the button in the main window |
| Talk | just start speaking: Altitude listens as soon as it opens |
| Type a request | click the status pill (or the orb), or **⌘L** |
| Switch between voice and typing | **⌘D** |
| Steer | send a new instruction while it works |
| Stop the task | the **Stop** button, or **Esc Esc** |
| Take over | move your mouse; Altitude waits until you stop |
| Move the overlay | drag the orb to the left or right top corner |
| Remove a drawing | hover over it and click its **×** |

### Conversations

Altitude works like a chat app. The sidebar lists your conversations; **⌘N** (or the pencil button) starts a new one,
and right-click (or **…**) renames or deletes one. Each conversation shows your messages and, under each, every step
Altitude took, its answer, how long it ran and the tokens it used. Type a follow-up at the bottom ("now open the second
result"); it keeps working after you quit and reopen Altitude. Starting a task from Home, or with ⌘N first, begins a
new conversation; the overlay continues the open one.

Conversations are saved as small text files in `~/Library/Application Support/Altitude/conversations/`. Screenshots
are never saved. The model gets the last few steps in full and older ones as a short summary.

**Remembered preferences** ("use Apple Mail for email") are listed in Settings › General, where you can forget one or
all. Settings, shortcut, model and window size are saved automatically. The main window opens at launch, from the
Dock icon, and with **⌘0**.

Settings (**⌘,**) cover custom instructions, mouse speed (Deliberate, Balanced, Fast), model speed (Default,
Fastest), keep focus, memory and reset, shortcut, providers and API keys (stored in the Keychain), voice, and token
budget.

### Choose a model

Settings › Models (also in the main window's sidebar):

| Provider | Setup |
|---|---|
| Claude Code CLI (default) | install and sign in: `npm i -g @anthropic-ai/claude-code`, then `claude`. Model: `haiku` (fastest), `sonnet` or `opus` |
| Codex CLI | `npm i -g @openai/codex`, then `codex login` |
| Ollama, LM Studio, llama.cpp, MLX | run the server; pick a vision model (e.g. `qwen2.5vl`) |
| OpenAI-compatible, Anthropic, Gemini, OpenRouter, Groq | paste an API key (stored in the Keychain) |

The CLI providers run with all of the CLI's own tools, MCP servers and settings turned off: Altitude only uses them
as a model, and the CLI never touches your files. Altitude keeps one `claude` process warm in the background (for
at most 60 idle seconds) to hide its start-up time.

## How it stays light

- **Tokens:** only the newest screenshot is sent (1024 px JPEG, about 60–110 KB, "low detail"), and an unchanged
  screen isn't re-sent. Older turns fold into a short running summary under a token budget. The reply is one compact
  JSON object whose actions run while it streams. Prompt caching is used on Anthropic and the Claude Code CLI. The model
  checks its work at most once before reporting done.
- **Memory and battery:** nothing heavy loads until used. Whisper unloads after 2 idle minutes and Kokoro after 3. Idle
  CPU is 0%. The overlay is still when idle; its only animation, the progress arc while a task runs, is drawn by Core
  Animation in the window server. Speech is spoken on a background queue, newest status wins, and it never blocks the UI.
- **Laptops:** the overlay stays below the menu bar and the notch (safe-area aware), and windows fit a 1280×800 display.
  On Macs with 8 GB or less, the small Whisper model is swapped for base.

## Build from source

```sh
scripts/bootstrap.sh     # whisper.cpp (universal static), sherpa-onnx + onnxruntime into ./vendor
scripts/build-app.sh     # dist/Altitude.app, .zip, .dmg; installs to ~/Applications
UNIVERSAL=0 scripts/build-app.sh   # faster, native arch only
swift run altitude-tests        # unit tests
swift run altitude-tests bench  # startup, capture, STT, TTS and first-token timings
```

This needs Xcode 16 or later (SwiftPM from Command Line Tools alone is not enough). The scripts set `DEVELOPER_DIR`.

## Layout

```
Sources/AltitudeCore   agent loop, providers (HTTP and Claude Code / Codex CLIs), screen capture, input, Whisper, Kokoro, logo, bench
Sources/AltitudeApp    SwiftUI/AppKit app: home window, activity log, overlay, annotations, settings, permission helper, hotkey
Sources/altitude-tests assert-based tests (and `bench`)
docs/research.md       research and feature checklist      docs/REPORT.md  status and benchmarks
```
