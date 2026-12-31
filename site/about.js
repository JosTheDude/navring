// What the About, Tools, Security and FAQ pages say. `bun pages.js` turns them into pages. Every claim must match the app's README.
const repo = 'https://github.com/JosTheDude/navring'

export const moves = [
  ['pickup', 'Pick it up', 'A photo, a clip, a PDF, an app, or ten at once. Just drag it like you always do.'],
  ['summon', 'Press <kbd>⌥</kbd>', 'The ring opens right around your pointer. We already know what you\'re holding, so you only see what works on it.'],
  ['letgo', 'Let go', 'Drop it on a slice and you\'re done! If there\'s a choice to make, like where to trim, we\'ll open one small window.'],
]

// Icon, what you want, how
export const controls = [
  ['hand', 'Open the ring for a file', 'Drag one file (or a whole bunch), then press <kbd>⌥</kbd>'],
  ['keyboard', 'Open the Quick ring', 'Hold <kbd>⌥</kbd> <kbd>⌘</kbd> with nothing in your hand'],
  ['mouse-pointer-2', 'Choose', 'Drop it on a slice. In the Quick ring, let go of the keys over it, click it, or pull outward'],
  ['layers', 'Go one ring deeper', 'Rest on the slice, or pull outward'],
  ['corner-up-left', 'Go back', 'Point at the middle, or press <kbd>↑</kbd> or <kbd>⌫</kbd>'],
  ['x', 'Change your mind', 'No worries! Press <kbd>esc</kbd>, or let go in the middle or outside the ring'],
]

// Slice in the ring, name, what it does, guide, which job it plays (its own name if left out), and what to say if the site has no job for it.
// A slice of '' means it is under More or Utilities.
export const tools = [
  ['image', 'Images', [
    ['Convert', 'Convert', 'To JPG, PNG, HEIC, TIFF or PDF. One file or a hundred, we don\'t mind.', 'heic-to-jpg'],
    ['Compress', 'Compress', 'Watch it shrink with a live preview, or just tell us the size you need.', 'compress-a-photo'],
    ['Background', 'Background', 'Cut out the subject, or put a colour or gradient behind it.', 'remove-a-background'],
    ['Crop', 'Crop', 'Crop, rotate and flip, freely or to a set ratio.'],
    ['Annotate', 'Annotate', 'Arrows, shapes, freehand, text, highlights and numbered steps.'],
    ['Share Safely', 'Share Safely', 'We look for faces, names and numbers, and cover them in a copy. Give it a last look though, since we can miss things.', 'redact-a-screenshot'],
    ['', 'Resize', 'By half, to a common size, or to exact pixels.', 'resize-photos', '50%'],
    ['', 'Collage, QR and text', 'Combine pictures, read a QR code, or copy the words right out of one.', '', 'Collage'],
  ]],
  ['video', 'Video', [
    ['Convert', 'Convert', 'To MP4, MOV or GIF, or keep only the sound.', 'mov-to-mp4'],
    ['Compress', 'Compress', 'Pick a quality, or give us a size and we\'ll fit it under.', 'compress-a-video'],
    ['Trim', 'Trim', 'Pull the handles to the part you want. That\'s it!'],
    ['Speed', 'Speed', 'Faster or slower, and everyone still sounds like themselves.'],
    ['Crop', 'Crop', 'Keep only the part of the frame that matters.'],
    ['Split', 'Split and join', 'Cut one into pieces, or join clips of different sizes.'],
    ['', 'Frames and mute', 'Save frames as pictures, or take the sound away.', '', 'Save frames'],
  ]],
  ['audio', 'Audio', [
    ['Convert', 'Convert', 'To M4A, WAV, AIFF or FLAC.', 'extract-audio-from-a-video'],
    ['Compress', 'Compress', 'Smaller files, at the quality you pick.'],
    ['Trim', 'Trim', 'Cut the awkward silence off the start and end.'],
    ['Speed', 'Speed', 'Faster or slower, without the chipmunk voice.'],
    ['Split', 'Split', 'Cut one long recording into several.'],
    ['Join', 'Join', 'Put several together, in the order you like.'],
  ]],
  ['pdf', 'PDF', [
    ['Convert', 'Convert', 'To images, Word, Excel, PowerPoint or text. Yup, scans too.', 'pdf-to-word'],
    ['Merge', 'Merge', 'Several PDFs in, one out.', 'merge-pdfs'],
    ['Split', 'Split', 'Pull pages out into their own files.', 'split-a-pdf'],
    ['Organize', 'Organize', 'Reorder, rotate, delete or extract pages.'],
    ['Sign', 'Sign', 'Draw your signature once and use it everywhere. It fills in forms too!', 'sign-a-pdf'],
    ['Compress', 'Compress', 'Small enough to email.', 'compress-a-pdf'],
    ['', 'Password', 'Add one, or take it off.', 'password-protect-a-pdf'],
    ['', 'Searchable', 'Turn a scan into text you can actually select and search.', 'make-a-pdf-searchable'],
  ]],
  ['file', 'Files and apps', [
    ['Convert', 'Convert', 'Between Word, RTF, HTML and text, or to PDF.'],
    ['Uninstall', 'Uninstall', 'The app, plus the settings, caches and data it leaves behind. You see the list first.', 'uninstall-an-app', '', 'Uninstalled|Its leftovers went to the Trash too'],
    ['Float', 'Float', 'Keep files above every window, then drag them out where you need them.'],
    ['AirDrop', 'AirDrop', 'Send it without opening Finder.'],
    ['', 'Upload', 'Get a link to share, copied for you. Hack Club CDN, temporary links or your own host. It\'s off until you set it up.', '', 'Copy path'],
    ['Move to', 'Move and copy', 'To your recent and favourite folders.'],
    ['Terminal', 'Terminal and path', 'Open a folder in Terminal, or copy the path or name.'],
    ['', 'Zip, rename and duplicate', 'Zip and unzip, or rename a whole batch at once.', '', 'Zip'],
    ['', 'Info', 'Dimensions, size and SHA-256, if you\'re curious.'],
  ]],
  ['quick', 'The Mac itself', [
    ['Clipboard', 'Clipboard', 'That thing you copied an hour ago? Still here. Search it, star it, or queue up a few.'],
    ['Screenshot', 'Screenshot', 'An area, window or screen, then mark it up or make it safe to share.', '', 'Area'],
    ['Focus', 'Focus', 'Blurs every window except the one you\'re using.'],
    ['Keep Awake', 'Keep Awake', 'For a few hours or until you turn it off. Even with the lid shut, if you allow it.', '', '3 hours'],
    ['Mission Control', 'Mission Control', 'Every window at a glance.'],
    ['Dark Mode', 'Dark Mode', 'On or off in one flick. Feel free to try it, it works here too!'],
    ['Music', 'Music', 'Apple Music and Spotify at the edge of your screen, with lyrics that keep up.', '', 'Play'],
    ['', 'Organize folder', 'Sorts loose files by kind. You see every move first.', 'organize-downloads'],
    ['', 'Clean keyboard', 'Locks the keys while you wipe off the crumbs.', '', '', 'Keys locked|Wipe away!'],
    ['', 'The rest', 'App leftovers, a colour picker, Lock, Mute and Emoji.', '', 'Colour'],
  ]],
]

// Name, words, where it goes, what is sent, what comes back, and the icon that comes back
export const online = [
  ['Song lyrics', 'Only if you say yes! We send the song\'s title, artist, album and length to <a href="https://lrclib.net">LRCLIB</a> to find the words.', 'music', 'Slow Orange, The Pith, Peel, 2:48', '“Kitchen light at half past ten…”', 'captions'],
  ['A website slice\'s icon', 'Just once, when you add the slice. We ask that website for its icon.', 'globe', 'Hey barnav.pizza, what\'s your icon?', 'One small picture', 'image'],
  ['Upload', 'Only if you set it up! The files you drop on Upload go to the host you chose, and we ask first.', 'cloud-upload', 'Lemons.jpg', 'A link, copied for you', 'link'],
  ['Version checking', 'We check for new versions once a day and it\'s fully configurable. Updates still run by you though!', 'package', 'What\'s the newest Navring?', 'A version number', 'gift'],
]
// Name, words, what it says once you allow it, and once you take it back
export const permissions = [
  ['Accessibility', 'To paste from clipboard history, and to hold the keyboard or the screen temporarily for tools like "Keyboard Cleaning".', 'Thanks! Pasting and Keyboard Cleaning work now.', 'No worries! Your rings still open without it.'],
  ['Screen Recording', 'So you can take screenshots.', 'Say cheese! Screenshots work now.', 'All good. Only screenshots need this one.'],
  ['Automation', 'To control Music and Spotify, flip Dark Mode, lock the screen, and see what you have open or selected in Finder.', 'Nice! Music, Dark Mode and Finder can listen now.', 'Fair enough! Everything else keeps working.'],
]
// From Sources/Navring/Ring/RingGeometry.swift
export const loot = `static func position(
    index: Int, count: Int, centre: CGPoint, radius: CGFloat
) -> CGPoint {
    guard count > 0 else { return centre }
    let angle = CGFloat(index) / CGFloat(count) * 2 * .pi
    return CGPoint(x: centre.x + sin(angle) * radius,
                   y: centre.y - cos(angle) * radius)
}`

export const questions = [
  ['Getting it', [
    ['gift', 'Is it really free?', 'Yup! It\'s fully open source under the MIT license, and there\'s no paid version.'],
    ['laptop', 'Which Macs does it run on?', 'Any Mac on macOS 14 or later. Apple silicon and Intel both work!'],
    ['shield-check', 'Why does macOS block it the first time?', 'We haven\'t had Navring notarized by Apple, so macOS double checks with you. Homebrew takes care of that for you. If you download it here, choose Open Anyway under System Settings, Privacy &amp; Security.'],
    ['refresh-cw', 'How do updates work?', 'We check for new versions once a day and let you know. Hit Update now under Settings, General, and Navring installs it and reopens. Nothing installs without you!'],
    ['trash-2', 'How do I remove it?', 'Sad to see you go! <code>brew uninstall --cask navring</code> keeps your settings. Add <code>--zap</code> to remove those and your clipboard history too. If you turned on Keep Awake with the lid closed, remove that first under Settings, Awake.'],
  ]],
  ['Using the ring', [
    ['hand', 'How do I open it?', 'Drag a file and press <kbd>⌥</kbd>. Nothing in your hand? Hold <kbd>⌥</kbd> <kbd>⌘</kbd> and you\'ll get the Quick ring.'],
    ['keyboard', 'Can I change the keys?', 'Yup, for both rings! You can also change how long you hold them, and how far you pull to choose.'],
    ['plus', 'Can I add my own things?', 'Of course! Add your own apps, websites, folders and Shortcuts as slices, then reorder or remove whatever you like. Anything you leave out is still there, under More or Utilities.'],
    ['x', 'How do I close it without choosing?', 'Easy! Press <kbd>esc</kbd>, or let go in the middle or outside the ring.'],
    ['layers', 'Does it work on several files?', 'Yup! Drag them together to convert, merge, move or rename them in one go.'],
  ]],
  ['Your files', [
    ['copy', 'Will it change my originals?', 'Nope! We save edits as new files right next to them. And if you delete something, it only goes to the Trash.'],
    ['lock', 'Do my files get uploaded?', 'Not unless you ask! Navring runs its tools entirely on your Mac. Only Upload sends files, to a host you choose, and it\'s off until you set it up. If you\'re curious, <a href="/security/">here\'s every time it touches the internet</a>.'],
    ['key-round', 'What does it ask permission for?', 'Accessibility, Screen Recording and Automation, each for certain tools. They\'re all fully optional and can be taken back.'],
    ['eye-off', 'Can I trust Share Safely to catch everything?', 'Not blindly! It looks for faces, names, emails, phone numbers, addresses, card numbers and codes, but it can miss some. Always check the picture before you share it.'],
  ]],
  ['Something else', [
    ['bug', 'Something is broken. What now?', `<a href="${repo}/issues">Open an issue on GitHub</a> with your macOS version, what you did and what happened, and we\'ll take a look. Issues are public, so take private details out first.`],
    ['flask-conical', 'Can I try new features early?', 'Yup, we have a beta! <code>brew install --cask JosTheDude/tap/navring@beta</code>. Uninstall the normal one first. Don\'t worry, your settings stay.'],
    ['heart', 'Who makes it?', '<a href="https://x.com/barnav">@barnav</a>. Feel free to say hi, or send a pull request!'],
  ]],
]
