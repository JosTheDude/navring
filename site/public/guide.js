// The guides: a ring to practise on, steps you can tick off, and the search on the list of guides.
import { $, icon, finished, delivered, holding, aim, squeeze, touchable, relax, holds, rest } from './common.js'
import { Fruit, blend } from './fruit.js'
import { rings, still } from './ring.js'
import { Desk } from './desk.js'

addEventListener('scroll', rest, { passive: true })

const more = ['More', 'circle-ellipsis']
Object.assign(rings, {
  app: ['App', [['Uninstall', 'trash-2'], ['Float', 'layers'], ['AirDrop', 'wifi'], ['Move to', 'folder'], ['Copy to', 'copy'], ['Terminal', 'terminal'], ['Copy path', 'link'], more]],
  'image/Convert': ['Convert', [['JPG', 'image'], ['PNG', 'image'], ['HEIC', 'image'], ['TIFF', 'image'], ['PDF', 'file-text']]],
  'image/Background': ['Background', [['Remove', 'user-square'], ['Add', 'palette']]],
  'image/More': ['More', [['Resize', 'minimize-2'], ['Redact', 'eye-off'], ['Collage', 'layout-grid'], ['Read QR', 'scan'], ['Copy Text', 'file-text']]],
  'image/More/Resize': ['Resize', [['50%', 'minimize-2'], ['1080 px', 'minimize-2'], ['1920 px', 'minimize-2'], ['4K', 'minimize-2'], ['Exact size', 'crop']]],
  'video/Convert': ['Convert', [['MP4', 'play'], ['MOV', 'play'], ['GIF', 'image'], ['M4A sound', 'music'], ['WAV sound', 'music']]],
  'pdf/Convert': ['Convert', [['JPG', 'image'], ['PNG', 'image'], ['Word', 'file-text'], ['Excel', 'file-text'], ['PowerPoint', 'file-text'], ['Text', 'file-text']]],
  'pdf/More': ['More', [['Password', 'lock'], ['Searchable', 'search'], ['Page numbers', 'layers'], ['Copy text', 'file-text']]],
  'quick/Utilities': ['Utilities', [['App leftovers', 'trash-2'], ['Organize folder', 'folder'], ['Open shelf', 'layers'], ['Lock', 'lock'], ['Mute', 'volume-x'], ['Colour', 'palette']]],
})

const el = $('.try')
if (el) {
  const { kind } = el.dataset, path = el.dataset.path.split('|'), done = el.dataset.done.split('|')
  const desk = $('.desk', el), fruit = new Fruit($('canvas', el), { colors: blend(el.dataset.fruit, el.dataset.fruit, 0) })
  let level = 0, timer, middle
  const want = () => d.ring.slices.findIndex(([name]) => name === path[level])
  const mark = () => d.ring.groups.forEach((g, i) => g.classList.toggle('want', i === want()))
  const lean = i => aim(fruit, d.ring.el, i, d.ring.slices.length)
  const turnTo = to => { clearTimeout(timer); if (to !== level) { level = to; d.ring.show([kind, ...path.slice(0, level)].join('/')); d.ring.fade() } mark(); lean(null) }
  // The ring goes back to the start once the message has been read
  const again = () => { timer = setTimeout(() => { if (!d.held && !d.keyFile) turnTo(0) }, 1500) }

  const d = new Desk(desk, (what, ...a) => {
    if (what === 'pick') lean(a[0])
    if (d.intro) return
    if (what === 'lift') { clearTimeout(timer); level = 0; holding(what, d, a) }
    else if (what === 'open') mark()
    else if (what === 'pick') {
      clearTimeout(timer)
      if (d.held || d.keyFile) holding(what, d, a)
      // Resting on a slice opens the ring inside it, as in the app
      if (d.held && a[0] !== null && a[0] === want() && level < path.length - 1) timer = setTimeout(() => turnTo(level + 1), 420)
    } else if (what === 'done') told(a[0], a[1])
    else if (what === 'rest') { turnTo(0); relax(0) }
  }, kind)
  d.stay = true; touchable(fruit, desk)
  d.meet = () => { const r = desk.getBoundingClientRect(); return { x: r.left + middle.x, y: r.top + middle.y } }

  function told(file, i) {
    const [name, mark] = d.ring.slices[i], right = i === want()
    squeeze(desk, d.at, i, d.ring.slices.length); fruit.push(i, d.ring.slices.length)
    delivered(d.ring, right && file ? $('.thumb', file).innerHTML : icon(mark), right ? done[0] : `That's ${name}`, right ? done[1] : `Look for ${path[level]}`, right, 'not this one')
    if (right) again()
  }
  const drop = d.drop.bind(d)
  d.drop = file => {
    const i = d.ring.current
    if (i !== want() || level === path.length - 1) { if (file) return drop(file); d.ring.choose(i); return told(null, i) }
    turnTo(level + 1)
    if (d.keyFile) d.choose(0)
    else if (d.held) { d.home(d.held); relax(0) }
  }

  // You can also point at the ring and press
  const ring = d.ring.el, slice = e => d.ring.groups.indexOf(e.target.closest('.slice')), yours = () => d.held || d.keyFile
  ring.addEventListener('pointermove', e => { if (e.pointerType !== 'mouse' || yours()) return; d.intro = 0; const i = slice(e); if (i >= 0 && i !== d.ring.current) d.choose(i) })
  ring.addEventListener('pointerleave', () => { if (yours() || d.intro) return; d.ring.highlight(null); lean(null); if (!holds()) relax(0) })
  ring.addEventListener('click', e => {
    if (yours()) return
    d.intro = 0
    if (e.target.closest('.hub, .title')) return turnTo(Math.max(0, level - 1))
    const i = slice(e); if (i < 0) return
    d.ring.highlight(i); d.drop(d.files[0])
  })

  const place = () => {
    const w = el.clientWidth, h = el.clientHeight, small = w < 480, size = Math.min(small ? 312 : 400, w - 28)
    desk.style.setProperty('--ring', `${size}px`); desk.classList.toggle('tight', size < 300)
    middle = { x: w / 2, y: small || !d.files.length ? size / 2 + (h - size - (d.files.length ? 100 : 0)) / 2 : h / 2 - 20 }
    Object.assign(fruit.look, { x: middle.x, y: middle.y + size * 0.05, radius: size * 0.62, shade: size / 2, cell: small ? 1.5 : 2 })
    d.reset(true); level = 0; fruit.draw()
    d.play({ kind, ...middle, pick: rings[kind][1].findIndex(([name]) => name === path[0]) })
    mark()
  }
  place(); let was = el.clientWidth
  addEventListener('resize', () => { if (el.clientWidth !== was) { was = el.clientWidth; place() } })
}

for (const list of document.querySelectorAll('.steps')) list.addEventListener('change', () => {
  if (!$('input:not(:checked)', list)) finished(icon('check'), 'All done', list.dataset.name)
})

const find = $('.index input')
if (find) {
  const items = [...document.querySelectorAll('.links li')], groups = [...document.querySelectorAll('.group')]
  const look = () => {
    const words = find.value.toLowerCase().split(/\s+/).filter(Boolean)
    for (const i of items) i.hidden = !words.every(w => i.dataset.find.includes(w))
    for (const g of groups) g.hidden = !$('li:not([hidden])', g)
    $('.none').hidden = groups.some(g => !g.hidden)
  }
  find.addEventListener('input', look); look()
  find.addEventListener('keydown', e => { if (e.key === 'Enter') $('.links li:not([hidden]) a')?.click(); if (e.key === 'Escape') { find.value = ''; look() } })
  addEventListener('keydown', e => { if (e.key === '/' && !e.metaKey && !e.ctrlKey && document.activeElement !== find) { e.preventDefault(); find.focus() } })
}
