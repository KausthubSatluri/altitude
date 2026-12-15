# Research: ChatGPT "Skydive"

Researched 2026-12-15, the day after launch (2026-12-14).

## Sources

- OpenAI announcement, "Meet Skydive": https://openai.com/index/meet-skydive/
- OpenAI Help Center, "Using Skydive on your Mac": https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac
- ChatGPT Learn docs, "Skydive": https://learn.chatgpt.com/docs/features/skydive
- Launch livestream "Introducing Skydive in ChatGPT" (transcript read in full): https://www.youtube.com/watch?v=suIHOhNhgao
- CNBC, MacRumors, The Verge, The Decoder and SiliconANGLE launch coverage
- VoiceOS frame-by-frame breakdown of the demo with screenshots: https://www.voiceos.com/blog/chatgpt-skydive-voice-commands
- Official imagery: hero thumbnail, Open Graph card, sidebar entry point, Dock icon, the "previous models vs Skydive" filmstrip diagram, The Verge product image

## What it is

Skydive is a real-time computer-use mode in the ChatGPT macOS desktop app. You type or speak an instruction and it
sees your screen (as a live video feed, not turn-by-turn screenshots), moves its own cursor, clicks, types,
scrolls, and draws annotations over your screen while you watch and steer. OpenAI calls it "a new interface for
your computer that turns words into actions" and says it is "17x faster" (Default) / "26x faster" (Fastest) than
ChatGPT's old computer use. It's built on GPT-6.1 Terra. It came out of OpenAI's acquisition of the "Sky" Mac app,
made by the Workflow/Shortcuts founders.

The key architectural difference: older computer use ran a loop of "request screenshot, send screenshot, act, new
screenshot". Skydive streams live video and live audio continuously while the model acts, so the model can act
mid-sentence, sees the passage of time, and can be interrupted at any moment.

## Visual design (from official images and demo frames)

- **Logo / Dock icon:** a soft, glowing, flower- or cloud-shaped blob in cyan and sky blue, with a white rim and an
  inner glow. Inside is a dark navy rounded "cursor arrow" triangle. It sits on a white macOS squircle tile. The
  launch background is a soft sky-blue gradient. (Our app uses its own mark: see "Our design" below.)
- **Session overlay (top-center of the screen, just below the menu bar):**
  - A small animated orb (about 40 pt), the logo blob, which pulses and breathes while listening or working.
  - Directly beneath the orb is a **status pill**: a frosted, translucent light capsule with dark medium-weight text
    such as "Listening", "Editing video", "Move seconds hand" or "Collaborative Excalidraw sketch". On its right is a
    round black **Stop** button with a white rounded square.
  - Hovering over it reveals an **X** to minimize. It can be dragged to either top corner.
  - The text field expands for typing. The microphone icon mutes or unmutes, and a waveform icon stops listening.
- **Agent cursor:** Skydive drives its own visible pointer, a black arrow with a white outline. User input
  always takes priority: moving the mouse takes over.
- **Screen annotations (drawn on a transparent overlay above all apps):**
  - Large white or light text labels with a soft shadow (for example "Swiss railway direction").
  - Hand-drawn-looking curved **cyan arrows** pointing at targets.
  - **Checklists** with green check marks that get ticked off as each item is done.
  - Circles and highlights around controls ("circle where you should click"), and freehand drawings.
  - Each drawing shows a small round **X** in its upper-left corner on hover, to remove it.
  - The colors of on-screen text and backgrounds can be changed by asking.
- **Entry point in the ChatGPT app:** a Skydive icon to the right of the profile at the bottom of the sidebar, with a
  dark rounded tooltip that says "Open Skydive".

## Feature checklist

The ID is used in docs/REPORT.md.

### Launch and window
- F1. Open from the main app button, the Dock icon, or a global shortcut (default **Control+Space**, user configurable).
- F2. Overlay appears at the **top center** of the screen and can be dragged to either **top corner**.
- F3. Pressing the shortcut again, or hovering and clicking **X**, minimizes it.
- F4. Dock menu: **Send Feedback** and **Quit**.
- F5. First-run setup: Screen Recording, Accessibility ("click and type"), and Microphone (optional). Set the shortcut.

### Input
- F6. Type requests in the text field.
- F7. Speak requests (live microphone). It can start acting before you finish talking.
- F8. **Command+D** toggles Voice and Typing.
- F9. Mute or unmute the mic. Click the waveform to stop listening.
- F10. Give new instructions while it works (steer or interrupt). Typed follow-ups keep working while other apps have focus.

### Acting
- F11. See the screen (live), click, double-click, right-click, drag, type, press keys, scroll, open apps.
- F12. Its own visible cursor, animated as it moves.
- F13. Guide mode: point at, circle or explain a control without clicking ("Where do I turn on dark mode?").
- F14. Overlay graphics: text, arrows, circles, drawings, and checklists that tick off. Clear them on request or with the hover X.
- F15. Respond with on-screen text, and change its color or background when asked.
- F16. Pauses and asks for review before sensitive actions (sending a message, permanently deleting files).
- F17. User input wins: moving the mouse or typing pauses the agent, which resumes after you stop.

### Stopping
- F18. **Stop** button cancels the current task without closing.
- F19. **Esc twice within 1 second** stops the task.
- F20. The shortcut closes the session.

### Settings
- F21. Custom instructions (for example "Use Apple Mail for email").
- F22. **Action speed / mouse speed**: Deliberate, Balanced (default), Fast.
- F23. **Model speed**: Default or Fastest (applies next time Skydive stops).
- F24. **Keep focus in Skydive**: type to Skydive while it controls your apps (Automatic).
- F25. Memory, with "Reset Skydive's memory".
- F26. Change the keyboard shortcut.

### Usage and status
- F27. Usage notices and a pause prompt at thresholds (Continue / Return). Ours shows token usage instead of plan limits.
- F28. Status text in the pill describes what it is doing right now.

### Privacy
- F29. No screen images or audio are stored. It only listens while active.

## Our design (Altitude)

- Name **Altitude**, with its own logo, "high-altitude limb": a dark stratospheric sky, the glowing curve of the
  Earth's limb at the base, a contrail of fading dashes rising from it to a rounded up-chevron, and a faint altimeter
  tape on the left whose top tick marks the level the chevron has reached. It is drawn in code
  (`Sources/AltitudeCore/Logo.swift`) and used for the app icon, the sidebar, and (in a circle) the overlay orb.
  No OpenAI names, logos or assets are used.
- Logo originality check. An earlier "summit" (white peak) concept was dropped because peak marks are common among
  outdoor brands. The final mark was compared against: Skydive / ChatGPT (cloud blob with a pointer; OpenAI's knot):
  no shared shape or palette. Apple: no fruit or silhouette. Arc: no looping "A". Raycast: no diagonal red stripes.
  Perplexity: no geometric asterisk or book. Outdoor and mountain brands (The North Face, Patagonia, Columbia, Arc'teryx,
  Paramount and similar): no peak or ridgeline. SpaceX / Starlink (swoosh arcs over wordmarks): ours is an Earth limb
  under a chevron, with no swoosh and no wordmark. TestFlight, Chevron, Upwork, Robinhood: none use a chevron trail on a
  night sky. No close match was found.
- Native SwiftUI/AppKit `.app` with a home window that has a sidebar and an "Open Altitude" button, an overlay panel
  (orb, status pill, stop, text field) and a full-screen click-through annotation layer. Kokoro can speak status updates
  (opt-in).
- The model layer is provider-agnostic: the Claude Code and Codex CLIs (a signed-in subscription, no API key),
  OpenAI-compatible servers (OpenAI, OpenRouter, Groq, Ollama, LM Studio, llama.cpp, mlx_lm.server, vLLM), Anthropic,
  and Google Gemini.
