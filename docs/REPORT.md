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
| `dist/Altitude.dmg` (36 MB), `dist/Altitude.zip` (31 MB) | Verified |
| Installed to `~/Applications/Altitude.app` | Verified |
| The separate `altitude` command-line tool | Removed on request. The CLIs Altitude supports are the Claude Code and Codex CLIs, as model providers |
| Apache-2.0 license, no OpenAI names or assets in the app | Done |
| Original logo, also used as the app icon (comparison in docs/research.md) | Done |

## Feature checklist (IDs from docs/research.md)

| ID | Feature | Status | Notes |
|---|---|---|---|
| F1 | Open from the main window button, Dock icon, global shortcut ⌃Space | Verified | Carbon `RegisterEventHotKey`, which needs no Accessibility. Dock click opens a session |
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
| F15 | On-screen text and color/background changes | Built | `style` action, names or hex values |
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
| F30 | Activity log | Verified | Each task with its steps on a timeline, outcome, duration and tokens, inside its conversation |
| F32 | Conversations: list, new (⌘N), open, rename, delete, follow-ups after a relaunch | Verified | "What is 12 times 12?", quit, reopen, "what number did you just give me?" → "144". The old single history was imported as "Earlier tasks". One text file per conversation; screenshots never saved |
| F33 | Remembered preferences listed and editable | Built | The model's `remember` now reaches the app's settings (before, a later settings save could drop it) |
| F35 | Listens as soon as the overlay opens; clicking it switches to typing | Built | Mic access was verified (log: "permission true", model loaded); this Mac mini has no microphone, so speech itself wasn't spoken in. With no mic it says "no microphone found" instead of hanging |
| F36 | Speech model bundled in the app | Verified | With no downloaded models, the app loaded `Altitude.app/Contents/Resources/ggml-base.en-q5_1.bin`. Before, a new Mac got "Voice unavailable" |
| F34 | Main window opens at launch, from the Dock and with ⌘0 | Verified (launch) / Built (Dock, ⌘0) | Before, once closed, the window stayed closed, even across relaunches |
| F31 | Permission helper | Verified | Opens the System Settings pane with a draggable Altitude tile beside it and offers a relaunch for Screen Recording |
| F28 | Live status text in the pill | Verified | Status is extracted from the stream before the reply finishes. Spoken status is opt-in (off by default) |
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

`swift run altitude-tests`: **43 passed, 0 failed**. They cover the streaming action parser, context compaction,
key combos, frame-to-screen mapping, SSE delta parsing for all three wire formats, request bodies (OpenAI image
detail, Anthropic `cache_control`, Gemini inline data), lenient settings decode, the word-accuracy metric, the
Whisper hallucination filter, the Claude Code and Codex CLI event parsing, saving and restoring the conversation, the conversation store (order, crash recovery, delete, import), and the pixel-exact "screen unchanged" check. UI flows were checked by launching the app with `--demo`, which plays a scripted
session through the real event path, and taking screenshots.

## Optimizations made

- Whisper runs on CPU by default: 47 ms load versus about 4.9 s for a cold Metal load, with the same accuracy on short
  phrases. `ALTITUDE_STT_GPU=1` turns Metal back on.
- onnxruntime for Kokoro is Microsoft's arm64 build (macOS 14.0 minimum, the same 1.28.1 ABI) in place of sherpa's
  (minimum macOS 15.5). It also made `say` faster: 2.9 s → 2.0 s cold.
- The speech runtime is weak-linked. If it can't load (older macOS on Intel), the app still launches without spoken
  status. This was verified by deleting the dylibs from a copy of the bundle.
- The overlay is still when idle (0.0% CPU while open). The progress arc while a task runs is a Core Animation layer,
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
- The bundle is ad-hoc signed, not notarized, so Gatekeeper asks on first open (right-click › Open).
- The x86_64 slice is built and linked but was not run (Rosetta is off on this Mac). On Intel Macs running macOS 14,
  spoken status may be unavailable: sherpa's x86_64 onnxruntime targets 15.5, and the app falls back to text.
- Not tested on a real 8 GB machine or a notched display. The memory figures above and the safe-area code are the
  basis for those claims.
