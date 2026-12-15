# What the Skydive video taught us

Source: Max Blade, "OpenAI just dropped Skydive (I pushed it to the limits)"
(https://www.youtube.com/watch?v=xPQhHj4Gprw, 28 min, recorded live on launch day). We watched it frame by frame (a
frame every 2 s, plus 1 fps close-ups of the overlay) and transcribed it locally with Whisper. Exact UI notes are in
docs/research.md ("From a long hands-on stream"). The timestamped transcript stays local because it is third-party
content.

## What we learned

- **The overlay is almost nothing.** It is an orb with a one-line pill under it and a stop button, and nothing else.
  There is no panel, history or settings on screen. The pill doesn't stream step-by-step statuses: it shows a 2–4 word
  title of the task ("Mow the lawn", "Beat the computer at chess") and keeps it until the task ends.
- **Replies live on the screen, not in a window.** It shows a dark capsule of white text under the overlay, with a
  small dot while more is coming. You can restyle it by voice ("write that in red", "make it way bigger").
- **Speed matters more than polish.** The impressive moments are fast, ordinary actions: opening an app, changing a
  YouTube title, steering a game by voice. The failures are timing-bound ("my view/action cycle is too slow to time
  obstacles"), not understanding-bound.
- **People steer constantly.** "Left a little more", "even closer", "stop" arrive mid-task, and it has to take them
  without restarting.
- **Real use is window juggling.** Half the stream is "put this on the left, that 25% bottom right": layout requests,
  not clicks.
- **Skydive can't talk.** The streamer had a coding agent build a Kokoro voice helper just so it could answer aloud.
  Altitude already bundled Kokoro, so we made spoken replies a first-class setting.
- **Games need held keys and drawing needs real strokes.** Tapping keys and straight drags aren't enough for "keep the
  gas down" or "draw Iron Man".

## Price and plan (what the video says)

- The video gives **no list price for Skydive**. It is part of ChatGPT on the Mac, not sold separately.
- The streamer uses it on his **"$200 sub"** (10:40, "how much do I have available at this for my $200 sub?"). That is
  the $200-a-month ChatGPT plan.
- Asked how usage works, Skydive drew the answer itself (11:00–11:30, frames read off screen):
  - Skydive, Codex, ChatGPT reasoning / advanced models, and voice and image generation all count toward **one shared
    allowance**.
  - Instant text chats use no allowance. If Instant switches to reasoning, that part counts.
  - Advanced models and complex tasks use more tokens. You check what's left and when it resets in Settings → Usage.
- Altitude, by comparison, is free and open source. Its cost is whatever model you point it at: your existing Claude
  Code or Codex subscription, a local model (free), or an API key.

## Skydive features

Status in Altitude: **Had** (already in Altitude before this round), **Added** (built this round and verified on this
Mac), or **Not yet**.

| Skydive feature (as seen in the video or its docs) | Altitude |
|---|---|
| Open with a global shortcut, from the app, or from the Dock | Had (shortcut is now ⌥Space) |
| Overlay at top center under the menu bar; drag to a top corner | Had |
| Orb over a one-line status pill with a round stop button | Had, restyled to match the layout (orb overlaps the pill, filled stop circle, follows light/dark mode) |
| Orb dims while idle, brightens when you speak or it works | Added |
| Pill shows a short task title for the whole task, "Listening" and "Working" in between | Added (S1) |
| Type into the pill itself ("What should the task do?") | Had |
| Voice input, acting before you finish talking | Had (local Whisper) |
| Steer mid-task ("left a little more", "stop") | Had |
| Stop button, Esc Esc | Had |
| See the screen; click, double-click, right-click, drag, type, keys, scroll | Had |
| Its own visible cursor (black arrow, white outline) | Had, restyled to match (no glow, larger) |
| Open apps (Skydive uses Spotlight) | Had (opens apps and URLs directly) |
| Replies as dark on-screen capsules with a "more coming" dot | Added (S2) |
| Restyle replies on request: color, background, size | Added size; color and background were there (S3) |
| Freehand drawing in a paint app (Iron Man, diagrams) | Added: `path` strokes through many points (S4) |
| Hold keys in games ("keep the gas down") | Added: `hold` (S5) |
| Arrange windows into halves, quarters, exact splits | Added: `window` placement via Accessibility (S6) |
| Talk back aloud (only via a home-made helper in the video) | Added: replies are spoken with Kokoro, with an in-app voice download (S7) |
| Several tasks in one session, switching between them | Had in part: one session keeps context and takes new instructions while working; not tested with parallel games (S8) |
| Work on a second monitor | Not yet: Altitude sees and controls the main display only (S9) |
| Point, circle, label and checklists without clicking (guide mode) | Had |
| Ask before sensitive actions | Had |
| Memory of preferences | Had (now the only thing that persists) |
| Mouse speed and model speed settings | Had |

## What Altitude added

These were built in this round, verified for real on this Mac, and are new compared with Altitude 1.0.2. Times are
from the end-to-end runs in docs/REPORT.md.

| Addition | How it works | Verified with |
|---|---|---|
| Task title in the pill | The model writes a 2–4 word title once per task; it is read from the stream before the reply finishes | Every run below |
| On-screen reply capsules | The last 3 replies stack under the pill; the newest has a dot while Altitude is still working; they fade a few seconds after it stops. A reply now shows as soon as its text is complete, before the actions finish | Screenshots of `--demo` and a real run |
| Reply size | `style` takes `size` as well as color and background | "Write it in red and way bigger": red, 28 pt, 3.6 s |
| Freehand strokes | `path`: one mouse-down drag through every point, about 8 pt per event | A smiley on a canvas: 4 strokes, 102 points, 13 s |
| Held keys | `hold`: key down, repeats while held, key up (5 s max) | Test page measured W held 2.0 s |
| Window layout | `window`: moves and resizes an app's front window via Accessibility, in screenshot pixels | TextEdit and Font Book at exact halves, 12 s |
| Spoken replies | Replies (not statuses) are spoken by local Kokoro; **Download voice** in Settings fetches it (150 MB) | "Tokyo." spoken 1.13 s after the answer |
| Quieter, closer overlay | Orb dims when idle and breathes while working (Core Animation, no per-frame work); no spinner or glow | Screenshots |
| A one-page main window | Logo, an instruction field, Open Altitude, and Access rows only while something is missing. Everything else is in Settings | Screenshot: 520 × 286 pt with permissions granted |
| No conversations | Context lasts one session and is cleared when the overlay closes; only remembered preferences persist. Old conversation files are deleted | Files gone after launch |
| Reopens itself after System Settings quits it | Detected from the quit Apple event's sender | Installed app quit from outside came back as a new process |
| Same signature for releases and local builds | The installed copy is signed with "Altitude Release", so permissions survive rebuilds | Permissions stayed granted across four rebuilds |
| ⌥Space by default | Old default ⌃Space moves over automatically | This Mac's main window shows ⌥Space |
