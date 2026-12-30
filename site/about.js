// What the About, Tools, Security and FAQ pages say. `bun pages.js` turns them into pages. Every claim must match the app's README.
const repo = 'https://github.com/JosTheDude/navring'

export const moves = [
  ['Pick it up.', 'A photo, a clip, a PDF, an app, or ten at once. Start dragging it the way you always do.'],
  ['Press <kbd>⌥</kbd>', 'The ring opens around your pointer. It already knows what you\'re holding, so it only shows what works on it.'],
  ['Let go.', 'Drop it on a slice. Quick jobs run right there. Ones with a choice, like where to trim, open one small window.'],
]

export const controls = [
  ['Open the ring for a file', 'Drag one or more files, then press <kbd>⌥</kbd>'],
  ['Open the Quick ring', 'Hold <kbd>⌥</kbd> <kbd>⌘</kbd> with nothing in your hand'],
  ['Choose', 'Drop on a slice. In the Quick ring, let go of the keys over it, click it, or pull outward'],
  ['Go one ring deeper', 'Rest on the slice, or pull outward'],
  ['Go back', 'Point at the middle, or press <kbd>↑</kbd> or <kbd>⌫</kbd>'],
  ['Change your mind', 'Press <kbd>esc</kbd>, or let go in the middle or outside the ring'],
]

// Slice in the ring, name, what it does, guide. A slice of '' means it is under More or Utilities.
export const tools = [
  ['image', 'Images', [
    ['Convert', 'Convert', 'To JPG, PNG, HEIC, TIFF or PDF, one file or many.', 'heic-to-jpg'],
    ['Compress', 'Compress', 'With a live preview, or down to a size you set.', 'compress-a-photo'],
    ['Background', 'Background', 'Cut out the subject, or put a colour or gradient behind it.', 'remove-a-background'],
    ['Crop', 'Crop', 'Crop, rotate and flip, freely or to a set ratio.'],
    ['Annotate', 'Annotate', 'Arrows, shapes, freehand, text, highlights and numbered steps.'],
    ['Share Safely', 'Share Safely', 'Looks for faces, names and numbers, and covers them in a copy. Give it a last look, since it can miss things.', 'redact-a-screenshot'],
    ['', 'Resize', 'By half, to a common size, or to exact pixels.', 'resize-photos'],
    ['', 'Collage, QR and text', 'Combine pictures, read a QR code, or copy the words out of one.'],
  ]],
  ['video', 'Video', [
    ['Convert', 'Convert', 'To MP4, MOV or GIF, or keep only the sound.', 'mov-to-mp4'],
    ['Compress', 'Compress', 'By quality, or to fit under a size you set.', 'compress-a-video'],
    ['Trim', 'Trim', 'Pull the handles to the part you want.'],
    ['Speed', 'Speed', 'Faster or slower, with the same pitch.'],
    ['Crop', 'Crop', 'Keep only the part of the frame that matters.'],
    ['Split', 'Split and join', 'Cut one into pieces, or join clips of different sizes.'],
    ['', 'Frames and mute', 'Save frames as pictures, or take the sound away.'],
  ]],
  ['audio', 'Audio', [
    ['Convert', 'Convert', 'To M4A, WAV, AIFF or FLAC.', 'extract-audio-from-a-video'],
    ['Compress', 'Compress', 'Smaller files, by quality.'],
    ['Trim', 'Trim', 'Cut the start and end.'],
    ['Speed', 'Speed', 'Faster or slower, without the chipmunk voice.'],
    ['Split', 'Split', 'Cut one recording into several.'],
    ['Join', 'Join', 'Put several together, in order.'],
  ]],
  ['pdf', 'PDF', [
    ['Convert', 'Convert', 'To images, Word, Excel, PowerPoint or text. Scans are read too.', 'pdf-to-word'],
    ['Merge', 'Merge', 'Several PDFs in, one out.', 'merge-pdfs'],
    ['Split', 'Split', 'Pull pages out into their own files.', 'split-a-pdf'],
    ['Organize', 'Organize', 'Reorder, rotate, delete or extract pages.'],
    ['Sign', 'Sign', 'Draw your signature once and use it everywhere. Fill in forms too.', 'sign-a-pdf'],
    ['Compress', 'Compress', 'Small enough to email.', 'compress-a-pdf'],
    ['', 'Password', 'Add one, or take it off.', 'password-protect-a-pdf'],
    ['', 'Searchable', 'Turn a scan into text you can select and search.', 'make-a-pdf-searchable'],
  ]],
  ['file', 'Files and apps', [
    ['Convert', 'Convert', 'Between Word, RTF, HTML and text, or to PDF.'],
    ['Uninstall', 'Uninstall', 'An app with its settings, caches and data. You see the list first.', 'uninstall-an-app'],
    ['Float', 'Float', 'Keep files above every window, then drag them out where you need them.'],
    ['AirDrop', 'AirDrop', 'Send it without opening Finder.'],
    ['Move to', 'Move and copy', 'To recent and favourite folders.'],
    ['Terminal', 'Terminal and path', 'Open a folder in Terminal, or copy the path or name.'],
    ['', 'Zip, rename and duplicate', 'Zip and unzip, or rename a whole batch.'],
    ['', 'Info', 'Dimensions, size and SHA-256.'],
  ]],
  ['quick', 'The Mac itself', [
    ['Clipboard', 'Clipboard', 'Text, links, colours, images and files, with search, stars and a queue.'],
    ['Screenshot', 'Screenshot', 'An area, window or screen, then mark it up or make it safe to share.'],
    ['Focus', 'Focus', 'Blurs every window except the one you\'re using.'],
    ['Keep Awake', 'Keep Awake', 'For a few hours or until you turn it off, even with the lid shut if you allow it.'],
    ['Mission Control', 'Mission Control', 'Every window at a glance.'],
    ['Dark Mode', 'Dark Mode', 'On or off in one flick.'],
    ['Music', 'Music', 'Apple Music and Spotify at the edge of the screen, with synced lyrics.'],
    ['', 'Organize folder', 'Sorts loose files by kind, with a preview first.', 'organize-downloads'],
    ['', 'Clean keyboard', 'Locks the keys while you wipe them.'],
    ['', 'The rest', 'App leftovers, a colour picker, Lock, Mute and Emoji.'],
  ]],
]

export const online = [
  ['Song lyrics', 'After you agree. The song\'s title, artist, album and length go to <a href="https://lrclib.net">LRCLIB</a>.'],
  ['A website slice\'s icon', 'Once, when you add the slice. Navring asks that website for it.'],
  ['New versions', 'It asks GitHub once a day, unless you turn that off. It only downloads one when you choose to update.'],
]
export const permissions = [
  ['Accessibility', 'To paste from clipboard history, and to lock the keyboard or the screen.'],
  ['Screen Recording', 'To take screenshots.'],
  ['Automation', 'To control Music and Spotify, switch Dark Mode, lock the screen, and see what is open or selected in Finder.'],
]
export const honest = [
  ['Clipboard history is not encrypted', 'It is on from the start and keeps items for 30 days, in a folder only your account can read. It skips what password managers mark as private. You can change that, leave out apps, or turn it off.'],
  ['Apple hasn\'t notarized it', 'macOS will say so the first time you open the zip version. The <a href="' + repo + '">code is public</a>, so you can read it or build it yourself.'],
  ['Lid-closed mode needs your password', 'Only if you turn it on. It adds a rule that allows two power commands and nothing else. Settings, Awake removes it again.'],
]

export const questions = [
  ['Getting it', [
    ['Is it really free?', 'Yes. It is open source under the MIT license, with no paid version.'],
    ['Which Macs does it run on?', 'Any Mac with macOS 14 or later, Apple silicon or Intel.'],
    ['Why does macOS block it the first time?', 'Navring is not notarized by Apple. Homebrew takes care of it. If you download the zip, choose Open Anyway under System Settings, Privacy &amp; Security.'],
    ['How do updates work?', 'Navring checks once a day and tells you. Choose Update now under Settings, General, and it installs the new version and reopens. It never installs one by itself.'],
    ['How do I remove it?', '<code>brew uninstall --cask navring</code> keeps your settings. Add <code>--zap</code> to remove those and your clipboard history too. If you turned on Keep Awake with the lid closed, remove that first under Settings, Awake.'],
  ]],
  ['Using the ring', [
    ['How do I open it?', 'Drag a file and press <kbd>⌥</kbd>. For the Quick ring, hold <kbd>⌥</kbd> <kbd>⌘</kbd> with nothing in your hand.'],
    ['Can I change the keys?', 'Yes, for both rings. You can also change how long you hold them, and how far you pull to choose.'],
    ['Can I add my own things?', 'Add apps, websites, folders and Shortcuts as slices. Reorder or remove any slice. What you leave out is still there, under More or Utilities.'],
    ['How do I close it without choosing?', 'Press <kbd>esc</kbd>, or let go in the middle or outside the ring.'],
    ['Does it work on several files?', 'Yes. Drag them together to convert, merge, move or rename them in one go.'],
  ]],
  ['Your files', [
    ['Will it change my originals?', 'No. Edits are saved as new files next to them. Deleting always means the Trash.'],
    ['Do my files get uploaded?', 'No. Every tool runs on your Mac, and it works with the Wi-Fi off. <a href="/security/">Here is when it does go online</a>.'],
    ['What does it ask permission for?', 'Accessibility, Screen Recording and Automation, each for certain tools. All of them are optional.'],
    ['Can I trust Share Safely to catch everything?', 'No. It looks for faces, names, emails, phone numbers, addresses, card numbers and codes, but it can miss some. Check the picture before you share it.'],
  ]],
  ['Something else', [
    ['Something is broken. What now?', `<a href="${repo}/issues">Open an issue on GitHub</a> with your macOS version, what you did and what happened. Issues are public, so take private details out first.`],
    ['Can I try new features early?', 'Yes. There is a beta: <code>brew install --cask JosTheDude/tap/navring@beta</code>. Uninstall the normal one first. Your settings stay.'],
    ['Who makes it?', '<a href="https://x.com/barnav">@barnav</a>. Say hi, or send a pull request.'],
  ]],
]
