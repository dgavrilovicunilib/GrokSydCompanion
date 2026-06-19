# GrokSyd — Desktop Dancing Companion for macOS Monterey

Ani-inspired desktop companion (gothic lolita style, Sydney Sweeney vibes).

## Features
- Transparent always-on-top character window.
- Walks and bobs along the bottom of your screen (dock / taskbar area).
- Dances energetically — especially when it detects the Grok Build CLI is running.
- Click the character to trigger a dance burst + funny speech bubble.
- Drag her around with the mouse.
- Menu bar icon 🩰 (top right) with controls:
  - 💃 Make her dance
  - 🚶 Roam freely
  - Hide / Show
  - Quit
- Random funny actions and Grok-style commentary bubbles.
- Auto excitement mode when Grok CLI / build session detected.

## How the "Grok CLI mode" works
The app periodically checks running processes for "grok", "Grok", "xai", etc.
When detected:
- She gets more energetic.
- She gravitates toward center of your dock/taskbar.
- Frequent dance bursts + special bubbles like "Grok Build mode detected! 🔥"

## Running

### Launch the app
```bash
open ~/Downloads/GrokSydCompanion/GrokSydCompanion.app
```
or use the launcher:
```bash
~/bin/groksyd
```

### Make it start with login (optional)
1. System Settings → General → Login Items
2. Add the app

### Control from CLI (example)
You can launch it right before or when using the Grok Build TUI:

```bash
open -g ~/Downloads/GrokSydCompanion/GrokSydCompanion.app
# ... start using grok build ...
```

## Customization with your own sprite sheet (8x8 grid)
Yes! Provide an 8x8 grid sprite sheet (64 tiny sprites, preferably PNG with transparent background).

1. Save your sheet as `sprite_sheet.png` (or .jpg) 
2. Copy it to: `~/Downloads/GrokSydCompanion/GrokSydCompanion.app/Contents/Resources/sprite_sheet.png`
   (overwrite the existing one)
3. Edit the animation sequences in the source if needed (see code comments for row mapping).
4. Rebuild & restart:
   ```bash
   cd ~/Downloads/GrokSydCompanion/GrokSydCompanion.app/Contents/MacOS
   swiftc -o GrokSyd -target x86_64-apple-macos12.0 -framework Cocoa -framework Foundation GrokSyd.swift   # or universal build
   open -g ..
   ```

The app will:
- Slice the 8x8 grid
- Key out near-white pixels for clean transparency (no background)
- Upscale tiny sprites nicely
- Use your frames for idle / walk / dance

Update the `idleFrames`, `walkFrames`, `danceFrames` arrays in `GrokSyd.swift` (around line 25) to match your sheet's layout.

Ideal: each cell ~16-64px, character centered, consistent pose progression per animation row.

## Notes for macOS Monterey (12.x)
- Built as universal binary (Intel + Apple Silicon).
- Uses floating window level + all-spaces.
- LSUIElement = true (no Dock icon, pure companion).

Enjoy the vibes while you code! 💃🖤

Made for you with Grok.
