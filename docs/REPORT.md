# Altitude: status report

Date: 2026-12-15. Test machine: an Apple silicon Mac running macOS 27.

Legend:
- **Verified**: exercised on this machine (app, CLI or automated test).
- **Built**: implemented and compiling. It was not exercised live here, and the reason is given.

Screen Recording, Accessibility and Microphone were granted to the installed app, so the end-to-end runs below are real
clicks and keystrokes on this Mac, driven by the Claude Code CLI as the model.

## Deliverables

| Item | Status |
|---|---|
| Native double-clickable `Altitude.app` (own window, icon, app menu, Dock menu) | Verified: launched from `~/Applications`, window and overlay captured |
| Universal binary (arm64 + x86_64), minimum macOS 14.0 | Verified with `lipo` and `vtool` (minos 14.0 on both slices). The x86_64 slice was not run because Rosetta is off here |
| `dist/Altitude.dmg` (about 87 MB), `dist/Altitude.zip` (about 81 MB), mostly the bundled speech model and ONNX runtime | Verified |
| Installed to `~/Applications/Altitude.app` | Verified |
| GitHub release v1.0.0 "Altitude 1.0" with the dmg and zip (older releases and tags removed) | Verified: GitHub's SHA-256 digests match the local files. The app reports version 1.0 |
| Homebrew cask in `carbongotfound/homebrew-tap` | Verified: tapped and trusted, then installed into a scratch folder. Homebrew checked the release dmg's SHA-256, and the installed app is 1.0 with a valid signature. The test install was then removed |
| The separate `altitude` command-line tool | Removed on request. The CLIs Altitude supports are the Claude Code and Codex CLIs, as model providers |
| Apache-2.0 license, no OpenAI names or assets in the app | Done |
| Original logo, also used as the app icon (comparison in docs/research.md) | Done |

## Feature checklist (IDs from docs/research.md)

| ID | Feature | Status | Notes |
|---|---|---|---|
| F1 | Open from the main window button, Dock icon, global shortcut ⌥Space | Verified | Carbon `RegisterEventHotKey`, which needs no Accessibility. Dock click opens a session |
| F2 | Overlay at top center; drag to the top corners | Verified (position) / Built (drag) | Snaps to left, center or right and is remembered. Stays below the menu bar and the notch via `safeAreaInsets` |
| F3 | Shortcut again or hover X minimizes | Built | X appears on hover over the orb |
| F4 | Dock menu: Send Feedback, Quit | Built | Plus "Open Altitude" |
| F5 | First-run setup: Screen Recording, Accessibility, Microphone, shortcut | Verified | Setup sheet with live permission state |
| F6 | Type requests | Verified | Click the pill or ⌘L. Expands into a text field |
| F7 | Speak requests; acts before you finish | Verified (STT path) / Built (live mic in app) | Energy VAD sends each phrase on a pause. Whisper round trip measured below |
| F8 | ⌘D toggles Voice and Typing | Built | |
| F9 | Mute or unmute; click the waveform to stop listening | Built | |
| F10 | Steer while working; type while other apps have focus | Built | A new message cancels the in-flight step. The overlay is a non-activating panel |
| F11 | See, click, double/right-click, drag, type, keys, scroll, open apps | Verified (dry-run) | Accessibility is needed for real events |
| F12 | Own visible, animated cursor | Verified | Eased glide plus a click ripple, drawn in the annotation layer |
| F13 | Guide mode: point, circle, explain without clicking | Built | `label`, `arrow`, `circle`, `point` actions |
| F14 | Text, arrows, circles, checklists that tick off; clear; hover X | Verified (`--demo`) | Click-through layer that takes the mouse only over a drawing |
| F15 | On-screen text and color/background changes | Verified | `style` action (color, background, size). See S3 |
| F16 | Pause for review before sensitive actions | Built | `confirm` action. Continue (⏎) or Cancel. Also spoken |
| F17 | User input wins; resumes after you stop | Built | Mouse-takeover detection waits for 1 s of stillness |
| F18 | Stop button | Verified (`--demo` UI) | Cancels the step and speech |
| F19 | Esc twice within 1 s stops | Built | Works across apps only with Accessibility (global monitor) |
| F20 | Shortcut closes the session | Built | Closing also turns the mic off |
| F21 | Custom instructions | Built | |
| F22 | Mouse speed: Deliberate, Balanced, Fast | Built | Changes glide time and typing delay |
| F23 | Model speed: Default or Fastest | Built | Fastest uses the optional fast provider |
| F24 | Keep focus in Altitude | Built | |
| F25 | Memory plus reset | Built | `remember` action, stored in config |
| F26 | Change the shortcut | Verified (UI) | Recorder rejects combinations another app owns |
| F27 | Usage notice and pause prompt (Continue / Return) | Built | Every `maxSteps` (40) steps, with the token count. Each task's tokens and time are shown in Activity |
| F30 | Activity log | Removed in 1.0 | Went with conversations (step 4 of the redo). Replies show on screen instead |
| F32 | Conversations | Removed in 1.0 | No sidebar, ⌘N, list or files. Context lasts one session (overlay open to close) in memory. Files left by older builds are deleted at launch (verified: `conversations/`, `runs.json`, `conversation.json` gone) |
| F33 | Remembered preferences listed and editable | Built | The model's `remember` now reaches the app's settings (before, a later settings save could drop it) |
| F35 | Listens as soon as the overlay opens; clicking it switches to typing | Built | Mic access was verified (log: "permission true", model loaded); this Mac mini has no microphone, so speech itself wasn't spoken in. With no mic it says "no microphone found" instead of hanging |
| F36 | Speech model bundled in the app | Verified | With no downloaded models, the app loaded `Altitude.app/Contents/Resources/ggml-base.en-q5_1.bin`. Before, a new Mac got "Voice unavailable" |
| F34 | Main window opens at launch, from the Dock and with ⌘0 | Verified (launch) / Built (Dock, ⌘0) | Before, once closed, the window stayed closed, even across relaunches |
| F31 | Permission helper | Verified | Opens the System Settings pane with a draggable Altitude tile beside it and offers a relaunch for Screen Recording |
| F28 | Live status text in the pill | Verified | Now a 2–4 word task title (S1), read from the stream before the reply finishes. Statuses aren't spoken; replies are (S7) |
| F37 | Reopens itself when System Settings quits it (Screen Recording change) | Verified | Installed app quit by another process via the quit Apple event came back as a new process; a plain quit (menu, Dock) stays closed. Matched on the sender's bundle id (`com.apple.systempreferences`) |
| F38 | Default shortcut ⌥Space | Verified | This Mac's config still had ⌃Space; the main window now shows ⌥Space |
| F29 | No screen images or audio stored; listens only while active | Done | Frames and audio stay in memory. The mic stops when the overlay closes |

### Models (BRIEF item 3)

| Provider | Status |
|---|---|
| Claude Code CLI (default, `haiku`) | Verified end-to-end (below). Tools, MCP and settings are off (`--tools "" --strict-mcp-config --setting-sources ""`); the screenshot goes in as a stream-json image block |
| Codex CLI | Built. Event parsing is unit-tested; the CLI is not installed here, so it was not run |
| Ollama (OpenAI-compatible) | Verified: `qwen2.5:0.5b` first-token benchmark |
| LM Studio, llama.cpp `llama-server`, `mlx_lm.server`, vLLM, any OpenAI-compatible server, OpenAI, OpenRouter, Groq | Built (same client as Ollama). Request bodies covered by unit tests |
| Anthropic (with prompt caching), Google Gemini | Built. Request bodies and stream parsing covered by unit tests (no API keys here) |

## Benchmarks

Release build. Numbers are from `altitude bench` (written to `~/Library/Application Support/Altitude/bench.json`)
plus app launch timing.

| Metric | Result |
|---|---|
| App launch to ready UI (from `open`) | **274–597 ms** warm, 1.2–1.5 s first launch after install |
| App idle, overlay hidden | **0.0% CPU, 104 MB RSS** |
| App idle, overlay open | **0.0% CPU, 116 MB**. The orb is still when idle; it was 0.5% with the breathing halo, 7% with SwiftUI repeat animations |
| Screen capture (1024 px) | 17–18 ms median, 64 KB JPEG |
| STT load (Whisper base.en q5_1, CPU) | **47 ms** (3.8 s once, on a cold Metal shader cache) |
| STT latency, 2.7 s utterance | **195 ms**, word accuracy 1.00 |
| TTS load (Kokoro int8) | 399–432 ms |
| TTS first audio, 4-word status | **763–906 ms**; 10 words 1.3–1.75 s; real-time factor 0.49–0.64 |
| First token, local Ollama `qwen2.5:0.5b` | **21 ms** warm; 5.3 s cold (includes the model load) |
| First token, Claude Code CLI `haiku` with a screenshot | **0.8–2.3 s** with the warm spare process; 3.2 s for the first step |
| RSS after TTS / after TTS + STT (measured in the core before the CLI was removed) | 493 MB / 647 MB |
| Swap during all tests | 0 MB |

### Skydive features found in the stream video (IDs S1–S9 in docs/research.md)

All runs: installed app, `--run`, Claude Code CLI (haiku), real input events, results checked in screenshots or
window bounds. Details per feature in docs/VIDEO-LEARNINGS.md.

| ID | Feature | Status | Evidence |
|---|---|---|---|
| S1 | Pill shows a short task title for the whole task | Verified | "Split screen layout", "Draw a smiley face", "Hold W on gas pedal", "Reply in red" |
| S2 | Replies as dark on-screen capsules, last 3 stacked, dot while working | Verified | Screenshot: capsule under the pill with the trailing dot; `--demo` shows two stacked |
| S3 | Restyle replies: color, background, size | Verified | "Reply on screen with: Yes, I can hear you. Write it in red and way bigger." → `style(#FF0000, size 28)`, red capsule on screen, 3.6 s |
| S4 | Freehand drawing (`path`: one drag through many points) | Verified | "Draw a smiley face on the sketch pad in Safari" → 4 strokes, 102 points, a recognisable smiley, 13 s |
| S5 | Hold keys for games (`hold`) | Verified | "hold down the W key for 2 seconds" → the test page measured 2.0 s. The first try landed in the address bar; it noticed and fixed it itself |
| S6 | Arrange windows (`window`: app, x, y, w, h via Accessibility) | Verified | "Put TextEdit on the left half of the screen and Font Book on the right half" → bounds 0/960 × 960 wide each, 12 s |
| S7 | Speak replies aloud (Kokoro) | Verified | "What is the capital of Japan?" → "Tokyo." shown and spoken 1.13 s later (cold voice load). In-app **Download voice**: the archive's layout was verified to unpack to `model.int8.onnx` + `voices.bin` + `tokens.txt` |
| S8 | Several standing tasks in one session | Built | Steering (F10) feeds new instructions into the running loop; one session keeps its context. Not stress-tested with parallel games |
| S9 | Act on a second display | Not built | Capture is main-display only; this Mac has one display, so it couldn't be verified either |

### Demo video (docs/media/altitude-demo.mp4)

Seven real tasks were recorded on this Mac in the installed app, and each clip is one real run in real time. The raw
clips, with their voice tracks and caption text, are in `launch/clips/`, and `INDEX.md` there describes each one.
Making them exposed five bugs, all fixed and re-verified in the clip that found them:

- **Typed text went to Altitude's own field.** The overlay stays the key window so you can type to it, so
  system-wide keystrokes landed there and not in the page. Keystrokes are now posted straight to the app in front,
  or, when Altitude itself is in front, to the app whose window is on top, which is activated first. Clips 01 and 02.
- **Letters became shortcuts.** A fresh key event inherited ⌘ from the previous combo (`cmd+end`), so typing a reply
  opened the Fonts panel. Typed text now always carries no modifiers. Clip 02.
- **Finder ignored drags.** Drags now report mouse movement, hold briefly before moving and hover before release.
  Moving files also got a keyboard hint (⌘C, then ⌥⌘V). The final clip used New Folder with Selection. Clip 04.
- **Web links opened in the default browser.** They now open in the browser you're using. One take had opened another
  browser whose bookmarks bar showed personal data; it was discarded. Clip 05.
- **A reply cut off at the length limit showed as raw JSON and ended the task.** It now counts as unfinished: the
  actions that already ran are checked in the next step.

Also new: after a task that changed something, the model says in one sentence what it did. There is also a
`handoff` action: when a step needs you (signing in, a code sent to your phone, a human-verification check, or
something it tried twice without success), the overlay shows "Need a hand here" with Continue and Cancel, and the task
goes on after you press Continue.

### End-to-end with the Claude Code CLI

Run in the installed app with `--run "<instruction>"`, with real input events, and checked with screenshots.

| Instruction | What happened | Steps | Time | Tokens |
|---|---|---|---|---|
| "Close Claude from the Dock" | Right-clicked Claude in the Dock, chose Quit; Claude was no longer running | 2 model calls | 8 s | 4,749 |
| "Use Still browser and search up pancake recipes" | Opened Still, ⌘L, typed the query, Return; Google results for pancake recipes on screen | 3 model calls | 12 s | 6,935 |

| "Open Calculator and click its buttons to work out 12 times 34" | Opened Calculator, clicked 1 2 × 3 4 =, looked, display 408, answered | 3 model calls | 11 s | 7,088 |
| "In Calculator, show me which button clears everything and which one gives the answer. Point at them, don't click." | Circled and labeled AC and =, pressed nothing | 2 model calls | 8 s | n/a |

Two bugs these runs exposed, both fixed:
- The "screen unchanged" check shrank screenshots to 8×8 pixels, so new calculator digits looked like no change and the
  model gave up ("Calculator isn't responding"). It now hashes every pixel (unit-tested with a 6×9 px change).
- A reply that clicked could also say "done", so one run reported "should be 408" while the display read 4,080. A reply
  with clicks, typing, keys, scrolling or opening apps now always gets one look at the result first.

Before the prompt was told to check its work at most once, the first task took 7 model calls and 11,931 tokens
because the model kept re-verifying that Claude had quit.

### Automated tests

`swift run altitude-tests`: **38 passed, 0 failed** (the conversation-store and saved-context tests went with
conversations; two tests for reading `say` early were added). They cover the streaming action parser, context compaction,
key combos, frame-to-screen mapping, SSE delta parsing for all three wire formats, request bodies (OpenAI image
detail, Anthropic `cache_control`, Gemini inline data), lenient settings decode, the word-accuracy metric, the
Whisper hallucination filter, the Claude Code and Codex CLI event parsing, and the pixel-exact "screen unchanged" check. UI flows were checked by launching the app with `--demo`, which plays a scripted
session through the real event path, and taking screenshots.

## Optimizations made

- Whisper runs on CPU by default: 47 ms load versus about 4.9 s for a cold Metal load, with the same accuracy on short
  phrases. `ALTITUDE_STT_GPU=1` turns Metal back on.
- onnxruntime for Kokoro is Microsoft's arm64 build (macOS 14.0 minimum, the same 1.28.1 ABI) in place of sherpa's
  (minimum macOS 15.5). It also made `say` faster: 2.9 s → 2.0 s cold.
- The speech runtime is weak-linked. If it can't load (older macOS on Intel), the app still launches without spoken
  status. This was verified by deleting the dylibs from a copy of the bundle.
- The overlay is still when idle (0.0% CPU while open). The orb's breathing while a task runs is a Core Animation layer,
  so it costs our process nothing per frame.
- Idle unload: Whisper after 2 minutes, Kokoro after 3 minutes, the warm `claude` process after 60 seconds. Nothing loads until
  first use. On Macs with 8 GB or less, the small Whisper model is replaced by base.
- Tokens: one screenshot per step (older ones replaced by a placeholder), hash dedupe of unchanged screens, "low"
  image detail, rolling summary under a 6k-token budget, Anthropic prompt caching, cached text answers, and compact
  JSON replies with streaming action execution.

## Known limits

- Real clicks and typing need the user to grant Accessibility to Altitude. Esc-Esc in other apps needs it as well.
- Each Claude Code CLI step pays about 1.3 s of process start-up. One spare process is kept warm to hide it, but two
  quick steps in a row can still wait for a fresh one.
- The bundle is signed with a self-signed "Altitude Release" certificate, not notarized, so Gatekeeper asks on first
  open (Open Anyway). Local builds use the same certificate, so permissions survive rebuilds and updates.
- Only the main display is seen and controlled (S9).
- The x86_64 slice is built and linked but was not run (Rosetta is off on this Mac). On Intel Macs running macOS 14,
  spoken status may be unavailable: sherpa's x86_64 onnxruntime targets 15.5, and the app falls back to text.
- Not tested on a real 8 GB machine or a notched display. The memory figures above and the safe-area code are the
  basis for those claims.
