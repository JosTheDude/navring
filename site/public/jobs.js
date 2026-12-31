// The rings inside the slices, and what each tool does to the pretend files on the site.
import { rings } from './ring.js'
import { icons } from './icons.js'

const more = ['More', 'circle-ellipsis']
Object.assign(rings, {
  'image/Convert': ['Convert', [['JPG', 'image'], ['PNG', 'image'], ['HEIC', 'image'], ['TIFF', 'image'], ['PDF', 'file-text']]],
  'image/Background': ['Background', [['Remove', 'user-square'], ['Add', 'palette']]],
  'image/More': ['More', [['Resize', 'minimize-2'], ['Redact', 'eye-off'], ['Collage', 'layout-grid'], ['Read QR', 'scan'], ['Copy Text', 'file-text']]],
  'image/More/Resize': ['Resize', [['50%', 'minimize-2'], ['1080 px', 'minimize-2'], ['1920 px', 'minimize-2'], ['4K', 'minimize-2'], ['Exact size', 'crop']]],
  'video/Convert': ['Convert', [['MP4', 'play'], ['MOV', 'play'], ['GIF', 'image'], ['M4A sound', 'music'], ['WAV sound', 'music']]],
  'video/More': ['More', [['Join', 'link'], ['Save frames', 'image'], ['Mute', 'volume-x']]],
  'audio/Convert': ['Convert', [['M4A', 'music'], ['WAV', 'music'], ['AIFF', 'music'], ['FLAC', 'music']]],
  'pdf/Convert': ['Convert', [['JPG', 'image'], ['PNG', 'image'], ['Word', 'file-text'], ['Excel', 'file-text'], ['PowerPoint', 'file-text'], ['Text', 'file-text']]],
  'pdf/More': ['More', [['Password', 'lock'], ['Searchable', 'search'], ['Page numbers', 'layers'], ['Copy text', 'file-text']]],
  'quick/Screenshot': ['Screenshot', [['Area', 'scan'], ['Window', 'app-window'], ['Screen', 'laptop']]],
  'quick/Keep Awake': ['Keep Awake', [['1 hour', 'coffee'], ['3 hours', 'coffee'], ['8 hours', 'coffee'], ['Until off', 'coffee']]],
  'quick/Music': ['Music', [['Play', 'play'], ['Next song', 'skip-forward'], ['Last song', 'skip-back']]],
  'quick/Utilities': ['Utilities', [['App leftovers', 'trash-2'], ['Organize folder', 'folder'], ['Open shelf', 'layers'], ['Lock', 'lock'], ['Mute', 'volume-x'], ['Colour', 'palette']]],
})
const files = ['Files', [['Float', 'layers'], ['AirDrop', 'wifi'], ['Move to', 'folder'], ['Copy to', 'copy'], ['Terminal', 'terminal'], ['Copy path', 'link'], ['Copy name', 'file-text'], more]]
const rest = ['More', [['Rename', 'pen-tool'], ['Duplicate', 'copy'], ['Zip', 'folder'], ['Add to shelf', 'layers'], ['Info', 'search'], ['Move to Trash', 'trash-2']]]
for (const kind of ['image', 'video', 'audio', 'pdf']) { rings[`${kind}/File tools`] = files; rings[`${kind}/File tools/More`] = rest }
rings['audio/More'] = rest // A sound has no other tools of its own

const COPY = 'Saved as a new file', until = hours => ['Staying awake', `Until ${new Date(Date.now() + hours * 36e5).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })}`]
const to = ext => f => ['Converted', `${f.stem}.${ext} is ready`, `${f.stem}.${ext}`]
/** What the middle and the island say: a title, a detail, and the file's new name if it gets one. */
const says = {
  Convert: f => ['Converted', `${f.to} is ready`, f.to], Compress: f => ['Compressed', `${f.small}, was ${f.size}`],
  JPG: to('jpg'), PNG: to('png'), HEIC: to('heic'), TIFF: to('tiff'), PDF: to('pdf'), MP4: to('mp4'), MOV: to('mov'), GIF: to('gif'), 'M4A sound': to('m4a'), 'WAV sound': to('wav'),
  M4A: to('m4a'), WAV: to('wav'), AIFF: to('aiff'), FLAC: to('flac'), Word: to('docx'), Excel: to('xlsx'), PowerPoint: to('pptx'), Text: to('txt'),
  Background: ['Background removed', COPY], Remove: ['Background removed', COPY], Add: ['Background added', COPY], Crop: ['Cropped', COPY], Annotate: ['Marked up', COPY],
  'Share Safely': ['Safe to share', '2 faces and 1 email hidden'], Redact: ['Redacted', COPY], Collage: ['Collage made', COPY], 'Read QR': ['QR code read', 'ring.barnav.pizza'], 'Copy Text': ['Text copied', 'Paste it anywhere'],
  '50%': ['Resized', 'Half the width and height'], '1080 px': ['Resized', '1080 px on the long side'], '1920 px': ['Resized', '1920 px on the long side'], '4K': ['Resized', '3840 px on the long side'], 'Exact size': ['Resized', '1200 by 900 px'],
  Trim: ['Trimmed', 'The quiet ends are gone'], Speed: ['Sped up', '1.5 times as fast, same pitch'], Split: ['Split in two', '2 new files'], Join: ['Joined', COPY], 'Save frames': ['Frames saved', '24 pictures in a folder'],
  Merge: ['Merged', COPY], Organize: ['Pages reordered', COPY], Sign: ['Signed', COPY], Password: ['Locked', 'It opens with your password'], Searchable: ['Searchable', 'Press ⌘F and look'], 'Page numbers': ['Pages numbered', COPY], 'Copy text': ['Text copied', 'Paste it anywhere'],
  Float: ['Floating', 'It stays on top of every window'], AirDrop: ['Sent', 'With AirDrop'], 'Move to': ['Moved', 'Now in Documents'], 'Copy to': ['Copied', 'Also in Documents'], Terminal: ['Opened in Terminal', 'In this file\'s folder'], 'Copy path': ['Path copied', 'Paste it anywhere'], 'Copy name': ['Name copied', 'Paste it anywhere'],
  Rename: f => ['Renamed', `Now it's Final${f.ext}`, `Final${f.ext}`], Duplicate: f => ['Duplicated', `${f.stem} copy${f.ext}`, `${f.stem} copy${f.ext}`], Zip: f => ['Zipped', `${f.stem}.zip`, `${f.stem}.zip`], 'Add to shelf': ['On the shelf', 'Pick it up again later'], Info: f => [f.size, f.name], 'Move to Trash': ['Moved to Trash', 'You can undo it'],
  Clipboard: ['Pasted', 'Two lemons, flour, butter'], Area: ['Screenshot taken', 'Just the part you drew'], Window: ['Screenshot taken', 'Just the window'], Screen: ['Screenshot taken', 'The whole screen'],
  Focus: ['Focus', 'Everything else steps back'], 'Mission Control': ['Mission Control', 'All your windows at once'], 'Dark Mode': ['Lights switched', 'Press it again to switch back'],
  '1 hour': () => until(1), '3 hours': () => until(3), '8 hours': () => until(8), 'Until off': ['Staying awake', 'Until you turn it off'],
  Play: ['Playing', 'Slow Orange, The Pith'], 'Next song': ['Next song', 'Late Tram, Juno Vale'], 'Last song': ['Last song', 'Paper Boats, Sunday Crew'],
  'App leftovers': ['Leftovers found', '126 MB from old apps'], 'Organize folder': ['Folder sorted', '38 files, 5 folders'], 'Open shelf': ['Shelf open', '3 files waiting'], Lock: ['Locked', 'See you in a bit'], Colour: ['Colour copied', '#f2600c'],
  More: ['More tools', 'Resize, Redact, Collage and others'], 'File tools': ['File tools', 'Move, rename, zip, AirDrop and others'],
}
says.Mute = f => f.stem ? ['Muted', COPY] : ['Muted', 'Press it again for sound']

// Tools that change the picture draw over it. The others leave their mark in the corner
const over = shapes => art => art.replace('</svg>', `${shapes}</svg>`), box = b => art => art.replace(/viewBox="[^"]+"/, `viewBox="${b}"`), sky = fill => art => art.replace(/<rect[^>]*fill="#8fb7e8"\/>/, fill)
const clear = `<rect width="96" height="72" fill="#fff"/><path d="${Array.from({ length: 48 }, (_, i) => `M${i % 8 * 12 + (i >> 3) % 2 * 6} ${(i >> 3) * 12}h6v6h-6zm${(i >> 3) % 2 ? -6 : 6} 6h6v6h-6z`).join('')}" fill="#d9d3dd"/>`
const gone = art => sky(clear)(art).replace(/<circle.*?\/>/, ''), cover = over('<path d="M55 6h30v28H55z" fill="#161616"/>')
const drawn = {
  image: { Crop: box('38 4 54 44'), Remove: gone, Background: gone, Add: sky('<rect width="96" height="72" fill="#ffb42e"/>'), 'Share Safely': cover, Redact: cover,
    Annotate: over('<g fill="none" stroke="#f2600c" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"><ellipse cx="70" cy="20" rx="17" ry="14"/><path d="M12 14h30m-9-8 9 8-9 8"/></g>') },
  video: { Crop: box('24 12 48 48'), Split: over('<path d="M45 0h6v72h-6z" fill="#fff"/>') },
  audio: { Split: over('<path d="M33 0h6v72h-6z" fill="#fff"/>') },
  pdf: { Split: over('<path d="M0 35h60v6H0z" fill="#b9b0bd"/>') },
}
const stamp = (art, mark) => art.replace(/viewBox="0 0 (\d+) (\d+)"([^]*)<\/svg>$/, (_, w, h, inside) => `viewBox="0 0 ${w} ${h}"${inside}<circle cx="${w - 16}" cy="${h - 16}" r="13" fill="#161616"/><svg x="${w - 24}" y="${h - 24}" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round">${icons[mark]}</svg></svg>`)

/** What pressing a slice does. `file` is the pretend file's name and sizes, `art` its picture. The Quick ring has neither. */
export function job([name, mark], file, art) {
  const dot = file?.name.lastIndexOf('.'), f = file ? { ...file, stem: file.name.slice(0, dot), ext: file.name.slice(dot) } : {}
  const [title, detail, called] = typeof says[name] === 'function' ? says[name](f) : says[name]
  return { title, detail, called, art: art && (drawn[file.kind][name] ?? (a => stamp(a, mark)))(art) }
}
