# Navring spec

Navring is a free, open source radial menu for the Mac. Drag a file and press Option, and a ring of tools for that kind of file opens under the pointer. Hold Option and Command with nothing dragged and the Quick ring opens. Everything runs on the Mac.

All code, art and copy here is our own. **Never** decompile another app, or copy its code, images, icons, wording or name.

## Ground rules

- Swift 5 mode, macOS 14+, SwiftUI with AppKit where needed. Apple frameworks only, no packages, no bundled binaries, no ffmpeg. Must build with Command Line Tools: `swift build`, `scripts/test.sh`. No Xcode project, no `#Preview`.
- APIs newer than macOS 14 go behind `if #available`.
- Originals are never overwritten or deleted. Output goes next to the source through `Output`. Deleting always means the Trash.
- Long work goes through `Jobs.run`, off the main thread, with progress and cancellation. Errors are shown in plain words. A tool window stays until its save has worked, so a failed or cancelled save never loses edits. No `try!`, no force unwrap of anything a file or the system can influence.
- Only four features may use the network: lyrics (LRCLIB), a custom website slice's icon, Upload (only to the host the person chose, only for files they picked it for, off until set up, https only, redirects refused, key in the Keychain), and the daily update check (GitHub's newest release, or newest beta for people who ask for betas; can be turned off), which downloads a release only when the person chooses to update. Never add another.
- Accessibility: every control has a label, every tool works from the keyboard, Escape closes, Reduce Motion is respected.
- Copy is short, plain and in sentence case. Buttons say what they do ("Save copy", not "OK").
- Keep code small and direct. No layers, protocols or options that nothing uses. Comment only the why.
- Engines (the functions that do the work) are separate from views, take URLs and plain values, and have tests using fixtures generated in code.
- Every window and every main UI state has a `Snapshot`.

## Folder ownership

`Core/` and `App/` are shared contracts. Each feature folder exposes one `Module`. Work only inside your own folder and your own test file. If a shared contract blocks you, keep a local workaround and say so in your report.

Item ids in `Registry.defaultLayout` are contracts. Items not in the layout appear under More.

## 1. Ring (`Sources/Navring/Ring`)

- **Drag ring.** Detect a file drag from any app with a global mouse monitor and the drag pasteboard's change count. Press Option during the drag: the ring for that selection opens centred on the pointer, clamped to the screen. Use `NSEvent.modifierFlags` / `CGEventSource.flagsState`, which need no permission. Also resolve file promises and dragged images/links with no file behind them, by writing them to a temporary folder.
- The overlay is a non-activating panel that is a real drop destination, so the source app sees a normal copy drop. Point at a slice to highlight it, pause or point at a parent to open its second level, drop on it to run it. Dropping in the middle or outside, or Escape, cancels. In a second level the middle reads Back: click it, or rest on it, to return. Up arrow and Delete also go back. Never move the user's file as a side effect of the drop.
- **Quick ring.** Hold Option+Command (both rings' keys can be changed) for a short, configurable moment with no other key or button. Releasing over a slice runs it; a click runs it too. Pressing any other key cancels, so ordinary shortcuts are never hijacked. With files selected in Finder, optionally offer their ring (setting, off by default). Prefer a global `flagsChanged` monitor when Accessibility is granted, otherwise a cheap low-rate poll.
- **Look.** Five styles: ring (classic wheel), solar (orbiting balls), glass (rounded tiles), liquid (a wheel whose rim swells toward the pointer), mono (bare icons). Three materials: clear, frosted, solid. Accent from four presets or any colour; the slice under the pointer lights up with it. Smooth open, close and highlight at display refresh rate. The centre names the highlighted item. Slices carry an icon and, in a setting, a label.
- **Choosing.** A chosen slice fills with the accent and springs outward while the others fade, then the ring closes and the action runs. Pulling the pointer outward from a slice stretches it like jelly; far enough, it is chosen (setting: off, short, long). A dragged file still has to be dropped. Pulling a slice with a second level opens that level (setting), also during a drag; it stays open until the pointer has come back and left again. A pull has to start inside the ring. Leaving the ring quickly chooses nothing. With Reduce Motion nothing stretches.
- **More.** Items not in the layout go in a More slice, called Utilities in the Quick ring. Parents may build their children when they open (`dynamicChildren`); toggles show when they are on (`isOn`). If a level has over 10 items, page it.
- **Menu bar item**, kept short: open the Quick ring, pause for an hour, Settings; the newer version when there is one; turn off whatever is running; recent results in a submenu when there are any; about, which opens the Credits pane of the settings, and quit; a small credit line.
- **Settings window.** General (launch at login through SMAppService, hold delay, status of each permission with a button to grant it, also a page of the welcome window), Look (live preview), Rings (reorder, add, remove slices per ring, reset), and each module's panes. Custom slices: an app, a website (its icon fetched once from that site, https only, size-limited), a folder, or a Shortcut from the Shortcuts app.
- **First run.** A window that floats in and shows one thing at a time: hello, each ring with a looping demo and something to try, permissions, and where to find Navring. Its parts float into place one after another.
- **Allowing Accessibility or Screen Recording** opens that list in System Settings, and a small card glides over to it with Navring's icon to drag in. The card follows that window, hides behind other apps, ticks when macOS allows it and brings the person back.

## 2. Images (`Sources/Navring/Images`)

`image.convert` (JPG, PNG, HEIC, TIFF, PDF, one or many; PDF offers page order), `image.compress` (quality and max pixel size, live preview with real new size, target size such as under 1 MB), `image.resize` (50%, 1080, 1920, 4K, exact), `image.background` with children remove (Vision foreground mask, copy cutout and save PNG) and add (colour, gradient, shadow, padding), `image.crop` (free, square, common ratios, rotate, flip), `image.annotate` (arrow, line, box, circle, freehand, text, highlight, numbered steps, redact; undo), `image.redact`, `image.shareSafely` (find faces, names, phones, emails, addresses, card numbers, codes with Vision and NLTagger/NSDataDetector; blur, pixelate or solid; toggle each; copy and save; metadata stripped), `image.collage` (several photos, layouts, spacing), `image.readQR`, `image.copyText` (OCR).

Orientation, colour profile, transparency and animated or huge images must be handled. Redaction is destructive in the output: covered pixels must not survive anywhere in the file. Solid is the default for text, because blurred text can be recovered.

## 3. PDF (`Sources/Navring/PDF`)

`pdf.convert` with children JPG and PNG (200 dpi, a folder when several pages), Word, Excel, PowerPoint, text. `pdf.merge` (order files), `pdf.split` (every page, every N, ranges, choose pages and extract), `pdf.organize` (reorder, rotate, delete by thumbnail), `pdf.sign` (draw a signature once and keep it, add text, date and ticks, place, resize; fill form fields), `pdf.compress` (high, balanced, smallest; recompress pictures and keep text selectable), `pdf.password` and `pdf.unlock`, `pdf.searchable` (Vision text under the scan, invisible, aligned), `pdf.pageNumbers`, `pdf.copyText`.

Office files are written as minimal valid OOXML zipped with our own small stored/deflate zip writer or `/usr/bin/ditto`. Word keeps fonts, sizes, colours, pictures and joins lines into paragraphs; scanned pages go through OCR. Locked PDFs ask for the password. Encryption is AES-128, the strongest macOS can write.

## 4. Media (`Sources/Navring/Media`)

Video: `video.convert` with children MP4, MOV, GIF (choose range, size, frame rate), M4A and WAV sound. `video.compress` (best, balanced, smallest, or fit under N MB; resolution; HEVC; estimate shown first), `video.trim` (filmstrip, handles, playback), `video.split`, `video.join` (mixed sizes and orientations), `video.speed` (0.5x to 2x, pitch kept), `video.crop`, `video.frames` (stills), `video.mute`.
Audio: `audio.convert` (M4A, WAV, AIFF, FLAC), `audio.compress`, `audio.trim` (waveform), `audio.split`, `audio.join`, `audio.speed`.
All of them AVFoundation, batch where it makes sense, rotation and frame rate kept, videos without sound and sound without video handled. "Fit under N MB" must really end up under N MB, or say that it can't.

## 5. Files (`Sources/Navring/Files`)

`file.menu` (rings image, video, audio, pdf; children are the file operations below) and the same operations at top level in the file ring: `file.convert` (Word, RTF, text, Markdown, HTML and web archives to PDF, and between Word, RTF, HTML and text), `file.float` (its X or a right-click closes it and leaves the files alone), `file.airdrop`, `file.upload` (copies the link; asks first by default), `file.moveTo`, `file.copyTo` (recent and favourite folders as children, or choose; both with Undo), `file.terminal`, `file.copyPath`, `file.copyName`, `file.rename` (one or batch pattern), `file.duplicate`, `file.zip`, `file.unzip`, `file.shelf`, `file.info` (size, kind, dates, dimensions, SHA-256), `file.trash` (with Undo).

- **Float.** Files float above every window on every Space as a stack; open it into thumbnails, Quick Look on click, drag out to any app, drop more in.
- **Shelf.** A parking place for files that keeps them across restarts using bookmarks.
- **Uninstall** (`file.uninstall`, only for `.app`). Finds the app's data, settings, caches, logs, containers and login items by bundle id and exact name, shows each with its size and a tick box, then moves the ticked ones to the Trash, with Undo. Must refuse system apps and never match by a loose substring. Anything matched only by name starts unticked. Refuse while the app is running, offering to quit it.
- **Leftovers** (`file.leftovers`, Quick ring). Support files whose app is gone. Everything starts unticked.
- **Organize** (`file.organize`, Quick ring). Sorts the front Finder folder's loose files into Images, Documents, PDFs, Videos, Audio, Archives, Apps, Screenshots, Other. Preview first, Undo after. Leaves folders and hidden files alone; refuses home, system and Library folders.

Undo must cope with files that have since moved or whose old place is taken: never overwrite, and say what could not be restored.

## 6. System, all in the Quick ring

Music lives in `Sources/Navring/Music`, Clean Keyboard in `Sources/Navring/Keyboard`, everything else in `Sources/Navring/System`.

- `system.clipboard`: history of text, links, colours, images and files, with search, kind filters, star, delete, clear, retention limit; Return pastes, plus a paste queue that pastes items in order. It opens where the ring was, or with Control-Command-V, as a floating panel that looks like the ring and never brings Navring forward. Everything works from the keyboard: typing searches, arrows move, Tab changes the filter, Command-1 to 9 paste directly, and the footer shows the other keys. It closes on Escape or when it loses the keyboard. Skips entries marked concealed or transient (password managers) and excluded apps. Stored on disk with owner-only permissions. One recording switch, in settings and in the footer.
- `system.screenshot` with children area, window, screen, using `/usr/sbin/screencapture`; the result card offers annotate and Share Safely.
- `system.focus`: blurs every window except the active one, follows app switches, works on several displays, clicks pass to what is behind. An Exit Focus pill sits at the bottom of the screen in use. Other ways out: the same slice, the menu, or quitting.
- `system.awake`: 1, 3, 8 hours or until turned off, with IOKit assertions; optional lid-closed mode. Lid-closed mode uses `pmset disablesleep`, asks for the password once and installs a sudoers rule for exactly the two commands `/usr/bin/pmset -a disablesleep 0` and `1`, checked with `visudo -c` before install and removable from Settings. It must always be reset: on stop, quit, launch after a crash, low battery (under 15% on battery) and serious thermal state.
- `system.darkMode`, `system.missionControl`, `system.lock`, `system.mute`, `system.emoji`, `system.color` (NSColorSampler, hex copied, recent colours).
- `system.music`: a player at the screen edge for Apple Music and Spotify through Apple events. It opens in full, folds into a tab when the pointer is away and unfolds when the tab is hovered; its X or a right-click closes it. It is one surface in the ring's material: art, title, scrubber, controls, slim pill on song change, pull it off as a ball and dock it on either side, synced lyrics from LRCLIB (setting; ask before first use).
- `system.cleanKeyboard`: locks every key, media keys included, with an event tap; optional trackpad lock for 30 s to 2 min. Hold both Command keys to unlock. Always ends by itself after 15 minutes and when the tap is disabled, and must never leave input locked if the app dies.

## Safety when developing

You share a real person's Mac and login session. Never launch the full app, post synthetic events, install event taps, touch the general pasteboard, change dark mode, sleep, volume or lock state, run sudo, use Apple events against real apps, or trash or move anything outside a temporary folder you made. Verify with unit tests on temporary fixtures and with `swift run Navring --snapshot <dir> <filter>`, and say clearly what could only be checked by hand.
