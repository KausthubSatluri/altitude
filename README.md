# Altitude

```sh
brew tap carbongotfound/tap && brew trust --cask carbongotfound/tap/altitude && brew install --cask carbongotfound/tap/altitude
```

Altitude is an open-source, local-first computer-use assistant for macOS. Press **⌥Space**, say or type what you
want ("make the title bold", "where do I turn on dark mode?"), and Altitude sees your screen, moves its own cursor,
clicks, types, and draws arrows and checklists over your apps. It is a native, double-clickable Mac app with its own
window, icon and menus.

[![Altitude fills in an expense form from a receipt: merchant, date, amount, category, then submits it](docs/media/altitude-demo.gif)](docs/media/altitude-demo.mp4)

<sub>**[Watch the 3-minute demo](docs/media/altitude-demo.mp4)**: it fills a form from a receipt, replies to an email,
finds a setting, compares two product pages, tidies a folder, arranges windows and pulls facts from an article. These are
real, unedited runs with the Claude Code CLI (haiku) in real time. The spoken requests use a synthetic voice. The GIF
above is the first clip at 2× speed.</sub>

It works with any model:
- **Your coding-agent subscription:** the Claude Code CLI (the default) or the Codex CLI. No API key needed.
- **Local:** Ollama, LM Studio, llama.cpp or MLX.
- **Hosted:** any OpenAI-compatible API, Anthropic, Google Gemini, OpenRouter or Groq.

Speech recognition (Whisper) and the optional spoken replies (Kokoro) run on your Mac.

Licensed under Apache-2.0. This is an independent project and is not affiliated with OpenAI.

## Requirements

- macOS 14 Sonoma or later. Universal binary: Apple silicon and Intel.
- About 150 MB of RAM idle, about 650 MB with voice in and out loaded. It runs on an 8 GB MacBook Air.
- A model. The default is the [Claude Code CLI](https://docs.anthropic.com/en/docs/claude-code) (`claude`, signed in).

## Install

1. Download `Altitude.dmg` from [Releases](https://github.com/carbongotfound/altitude/releases/latest).
2. Open it and drag **Altitude** into **Applications**.
3. Open Altitude from Applications.

Or with [Homebrew](https://brew.sh), using the command at the top of this page. Homebrew 7 and later loads casks from
other taps only after `brew trust`; on older versions, leave that step out. Update with `brew upgrade --cask altitude`.
The first-launch step below still applies.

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
into the list, or switch Altitude on if it is already listed. macOS only applies Screen Recording after a relaunch:
when System Settings quits Altitude for that, Altitude reopens by itself.

**Switched on but Altitude still doesn't see it?** macOS remembers the switch for one exact signature, so a copy
signed differently (for example an old build) no longer matches. Click **On but not detected? Reset and reopen** in
that panel, or run this, quit and reopen Altitude, and allow it again:

```sh
tccutil reset All dev.altitude.Altitude
```

Releases and local builds share one signature, so updates keep your permissions.

### Voice

Voice input works out of the box: the English Whisper model (base.en, 57 MB) ships inside the app and runs offline.
When you open Altitude with the shortcut, it starts listening; **click the pill to type instead**. Turn that off in
Settings › General › "Listen when Altitude opens".

**Altitude can talk back.** In Settings › Voice, click **Download voice** (Kokoro, 150 MB, runs offline) and its
replies are spoken aloud as well as shown on screen. It's off until you download it.

For more accurate speech recognition (190 MB), download the small model and pick "small.en" in Settings › Voice:

```sh
M=~/Library/Application\ Support/Altitude/models; mkdir -p "$M"
curl -L -o "$M/ggml-small.en-q5_1.bin" https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.en-q5_1.bin
```

## Use

| Action | How |
|---|---|
| Open or close Altitude | **⌥Space** (change it in Settings), the Dock icon, or the button in the main window |
| Talk | just start speaking: Altitude listens as soon as it opens |
| Type a request | click the status pill (or the orb), or **⌘L** |
| Switch between voice and typing | **⌘D** |
| Steer | send a new instruction while it works |
| Stop the task | the **Stop** button, or **Esc Esc** |
| Take over | move your mouse; Altitude waits until you stop |
| Move the overlay | drag the orb to the left or right top corner |
| Remove a drawing | hover over it and click its **×** |

The pill shows a short title for the current task ("Mow the lawn"-style); replies appear under it as dark capsules
and stay a few seconds. Things to try beyond clicking and typing:

- **Arrange windows:** "Safari on the left half, Notes on the right", "put Music in the bottom right quarter".
- **Draw:** "draw a smiley face in this sketch app" (real mouse strokes, any shape).
- **Games:** "hold W for two seconds" (keys can be held, not just tapped).
- **Restyle its replies:** "write that in red", "make it way bigger".
- **Guide without clicking:** "where do I turn on dark mode?" draws an arrow and a circle instead.

### Memory, not history

There are no conversations or task history. A session lasts from opening Altitude to closing it: within it, follow-ups
work ("now open the second result"); when you close it, the session is forgotten. Nothing about your screen is ever
written to disk.

What does carry over is **remembered preferences** ("use Apple Mail for email"). Altitude keeps them when you mention
them, and Settings › General lists them, where you can forget one or all. Settings, shortcut and model are saved
automatically. The main window opens at launch, from the Dock icon, and with **⌘0**.

Settings (**⌘,**) cover custom instructions, mouse speed (Deliberate, Balanced, Fast), model speed (Default,
Fastest), keep focus, memory and reset, shortcut, providers and API keys (stored in the Keychain), voice, and token
budget.

### Choose a model

Settings › Models (**⌘,**, or the gear in the main window):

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
  CPU is 0%. The overlay is still when idle; its only animation, the orb breathing while a task runs, is drawn by Core
  Animation in the window server. Speech is spoken on a background queue, newest reply wins, and it never blocks the UI.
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
Sources/AltitudeApp    SwiftUI/AppKit app: home window, overlay, annotations, settings, permission helper, hotkey
Sources/altitude-tests assert-based tests (and `bench`)
docs/research.md       research and feature checklist      docs/REPORT.md  status and benchmarks
```
