# Altitude: status report

Date: 2026-12-15, round 3 on 2026-12-16. Test machine: an Apple silicon Mac running macOS 27.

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
| GitHub release v1.1.0 "Altitude 1.1" (universal dmg and zip), Homebrew cask `carbongotfound/tap/altitude` bumped to 1.1.0 | Verified: GitHub's SHA-256 digests match the local files, the cask's sha256 matches the downloaded dmg, the app reports version 1.1 |
| GitHub release v1.1.1 "Altitude 1.1.1" (universal dmg and zip), cask bumped to 1.1.1 | Verified: GitHub's SHA-256 digests match the local files, the downloaded dmg matches the cask, `brew fetch` passes with no warnings (the cask's `depends_on macos:` was updated to the form Homebrew asks for), the app reports version 1.1.1 |
| Homebrew cask in `carbongotfound/homebrew-tap` | Verified: tapped and trusted, then installed into a scratch folder. Homebrew checked the release dmg's SHA-256, and the installed app is 1.0 with a valid signature. The test install was then removed |
| The separate `altitude` command-line tool | Removed on request. The CLIs Altitude supports are the Claude Code and Codex CLIs, as model providers |
| Apache-2.0 license, no OpenAI names or assets in the app | Done |
| Original logo, also used as the app icon (comparison in docs/research.md) | Done |

## Round 3: Altitude 1.1 (2026-12-16)

Every row was run in the installed app on this Mac (Apple M4, 24 GB, one 1920×1080 display, no microphone) with the
Claude Code CLI (haiku), real clicks and keystrokes, and checked in the event log and screenshots. With no microphone,
spoken requests were tested by feeding a Kokoro recording through the same listener the mic uses (`--hear <file>`).

| # | Brief item | Status | Evidence |
|---|---|---|---|
| 1 | Whisper model picker (Base, Small, Medium, Large v3 Turbo, Large v3), **Recommended** tag from chip and RAM, recommended model is the default, downloads on demand with progress | Verified | Settings › Voice shows the five models, "Recommended" on Turbo for M4/24 GB, a live progress bar (Large v3 at 7%). Medium downloaded in the app (514 MB in 56 s). Choosing an undownloaded model kept listening with Turbo and fetched the new one in the background. Recommendation rules unit-tested (8 GB Air → Small, plain M1 → Small, 8 GB Intel → Base) |
| 2 | Kokoro voice picker | Verified | Voice pack moved to Kokoro v1.0 (28 English voices; 1.0 had 3). Downloaded in the app (130 MB). Voices 3, 11, 21, 26 synthesized and read back word for word by Whisper |
| 3 | Spoken replies on by default, with a toggle | Verified | New `speakReplies` setting (default on; old configs migrate to on). Replies are now spoken sentence by sentence: first audio 1.9 s after the reply (was 4.2 s), including the cold voice load |
| 4 | Live transcript while talking | Verified | Drafts under the pill about every 0.7 s ("Hey Altitude, what is the capital of Japan and roughly how many…"), then the final text. Drafts use a trimmed audio window (≈3× faster); the final text uses the full window |
| 5 | Task title on every Mac | Verified | Cause: once you typed, the pill showed the empty text field instead of the title. Now the title replaces the placeholder while a task runs. Screenshots: "Working" → "Write beach packing list" → "Ready" |
| 6 | Selective text overlays plus a setting | Verified | "Work out 12 × 34 in Calculator": no drawings. "Where's the clear-everything button? Show me": a circle and label on AC. With Settings › General › Drawings on screen = Off: answered in words, nothing drawn |
| 7 | Retry once, then stop and say why | Verified | With a model name that doesn't exist: "Retrying", then "Stopped: the model failed twice in a row. Claude Code CLI: There's an issue with the selected model…" on screen, pill "Stopped". CLI calls also time out after 150 s. An empty reply counts as a failure |
| 8 | Long and looping tasks continue until done or stopped | Verified | "Play this tic-tac-toe game against the computer until it's over" (the computer answers after 2.5 s): 5 moves, waited each turn, one extra check, stopped at "Game over: draw". 12 steps, 50 s. General fixes, nothing game-specific: the task's own words go into every step (they used to fall out of the summary after 4 steps), the prompt treats ongoing goals as unfinished until the end state shows, a long task that says "done" gets one fresh look, and the usage check-in moved from 40 to 200 steps |
| 9 | More Skydive features | Verified / Built | **Typing pauses the agent** like moving the mouse (Skydive's help page). **Password fields:** it never types into one and hands that step to you (verified on a sign-in page: username typed, password left, "Need a hand here"). **Second display:** it works on the display under the pointer and draws there (built and unit-tested; this Mac has one display) |

Also fixed while testing:
- **Remembered preferences were never loaded back.** The line that read them sat inside a comment in `Config.swift`,
  so memory was lost on every relaunch. Verified: "Remember that I prefer the Still browser" → relaunch → "Search the
  web for banana bread recipes" opened Still.
- **First click into another app was lost** when Altitude itself was in front (after typing in its window or `--run`):
  the click only activated the app. Mouse actions now hand focus over first, as keystrokes already did. Verified on the
  sign-in page.
- **Quitting after voice use would crash** with Metal on: ggml aborts at exit if a Whisper context is still alive. The
  app now frees it when quitting.
- Whisper uses the GPU on Apple silicon: 3–4× faster than the CPU on every model with the same memory (M4: Turbo 0.97 s
  vs 3.5 s for a 2.7 s phrase; Small 0.23 s vs 0.81 s). Intel Macs stay on the CPU.

Regression checks in this round: window layout ("TextEdit left half, Calculator right half"), reply restyling (red,
bigger), confirmation/hand-off cards, guide-mode drawings, opening apps and links, typing, answering questions.
Unit tests: **46 passed, 0 failed**.

## Round 4: Altitude 1.1.1 (2026-12-16)

Carbon's feedback on 1.1 (BRIEF-R4.md). Tested on this Mac (Apple M4, 24 GB, no microphone) in the installed app with
the Claude Code CLI on **haiku**, real clicks, event logs and screenshots. Spoken requests are Kokoro recordings with real
pauses, fed through the same listener the mic uses (`--hear`), and replayed in real time by `altitude-tests hear`.

| # | Brief item | Cause found | Fix | Evidence |
|---|---|---|---|---|
| 1 | Acts before I finish talking | The listener ended an utterance after **0.55 s** of quiet and sent each piece to the agent as a new command (by design in 1.0: "start on the first clause"). Utterances were also cut at 15 s | Removed. One turn lasts until a clear pause (**1.6 s**, **2.6 s** when the words so far trail off with "and", "um", a comma or "…"), the **↑** button or **Return**. **Esc** while talking discards the turn. Drafts are display only. Cap raised to 90 s. Actions also run only after the model's whole reply is read and checked (1.1 ran them while the reply streamed in) | Replay "Open Calculator, [1.3 s] no wait, open TextEdit instead." → one turn; in the app TextEdit opened, Calculator never did. "Open Safari and [1.2 s] um [1.0 s] search for pancake recipes." → one turn, searched. Two requests 3 s apart → two turns. A 16 s request → one turn |
| 2 | Bad transcription | The final text was each 0.55 s piece transcribed alone, greedy decoding | The final text is one pass over the **whole recording** with beam search (5), the chosen/recommended model (Turbo here) and a punctuated style prompt; drafts are dropped. Looping drafts ("No weight. No weight.") are collapsed on screen | Final texts: "Open Calculator. No wait, open TextEdit instead." / "Open Safari and search for pancake recipes." (filler gone) / the 16 s request word for word with commas. Final pass 1.0–1.2 s (Turbo), 0.3–0.5 s (Small). Speech end → request: 2.7 s for the 16 s request |
| 3 | Tool calls fail sometimes | Invalid actions failed silently: `{"click":"abc"}`, coordinates as `{"x":..,"y":..}`, unknown key names (pressed nothing but reported success), unknown action names, `open` of a missing app, off-screen points (screen points instead of screenshot pixels). A cut-off reply had already run its first actions | Every action is checked before any runs (known action, argument shape, key name, point inside the screenshot). Common variants are accepted (`{"x","y"}`, numeric strings, `press`/`text`/`sleep` aliases, `{"type":..,"key":..}` in one object, `example.com` → https). A bad reply runs nothing; the error goes back to the model, **one retry**, then the task stops with the reason. Runtime failures (no such app, no window to move) are reported to the model next step | 12 new unit tests; scripted replays through the real loop: invalid → error fed back → retried → finished; invalid twice → "Stopped: the model kept sending actions I can't run (…)" |
| 4 | Haiku stops mid-task | A reply that wasn't parseable JSON and didn't start with `{` counted as **done**, so the task ended. Empty replies counted as model failures (two ended the task). No nudge when a step did nothing. A question with done=false re-asked every step | Not-JSON, cut-off and empty replies are sent back with what was wrong (up to 2 retries); plain text twice is taken as the answer. A step with no action gets a nudge; three in a row stop with a reason. A question waits for the user. Tighter prompt for small models: numbered rules, `seen` (check the last result first), `plan` (shown back every step), batch only predictable actions, no narration in `say` | Seen live: mid-game Haiku sent a malformed reply → "reply not used… cut off or not valid JSON" → retried → won the game. Before/after on "grocery list, make the first line bold": 1.1 said done with **all** lines bold; 1.1.1 saw the wrong selection and bolded only "Milk" (screenshots). "Play until you win, at most three games": 3 full games, 15 moves, 2 min, stopped at the limit with the right score |

Also verified with haiku: "numbers 1–12 then delete the even ones" (only odd left), "Riyadh's population, then
Saudi Arabia's area" on Wikipedia (two answers), voice → Safari search. Unit tests: **72 passed, 0 failed** (was 46),
including the scripted agent-loop replays (they take real screenshots; `--no-screen` skips them).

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
| S9 | Act on a second display | Built (1.1) | Works on the display under the pointer and draws there; coordinate mapping unit-tested. This Mac has one display, so it wasn't run live |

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

- Whisper runs on the GPU on Apple silicon since 1.1 (3–4× faster, same memory). Metal compiles its shaders once on
  a new Mac (about 5 s, then cached; later loads take 0.06–0.35 s). `ALTITUDE_STT_GPU=0` forces the CPU.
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
- A second display is built but not verified live: this Mac has one display (S9).
- The x86_64 slice is built and linked but was not run (Rosetta is off on this Mac). On Intel Macs running macOS 14,
  spoken status may be unavailable: sherpa's x86_64 onnxruntime targets 15.5, and the app falls back to text.
- Not tested on a real 8 GB machine or a notched display. The memory figures above and the safe-area code are the
  basis for those claims.
