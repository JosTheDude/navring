// The guides: a ring to practise on, steps you can tick off, and the search on the list of guides.
import { hand } from './hand.js'
import { $, icon, finished, delivered, holding, aim, squeeze, touchable, relax, holds, rest } from './common.js'
import { Fruit, blend } from './fruit.js'
import { rings, spring, still } from './ring.js'
import { Desk } from './desk.js'
import './jobs.js'

addEventListener('scroll', rest, { passive: true })

const more = ['More', 'circle-ellipsis']
rings.app = ['App', [['Uninstall', 'trash-2'], ['Float', 'layers'], ['AirDrop', 'wifi'], ['Move to', 'folder'], ['Copy to', 'copy'], ['Terminal', 'terminal'], ['Copy path', 'link'], more]]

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
  // The hand goes the whole way once
  hand(el, async h => {
    await h.wait(900)
    for (let n = 0; n < path.length; n++) {
      await h.tap(() => { const r = desk.getBoundingClientRect(), s = d.size * 0.33, a = -Math.PI / 2 + want() * 2 * Math.PI / d.ring.slices.length; return [r.left + middle.x + s * Math.cos(a), r.top + middle.y + s * Math.sin(a)] })
      await h.wait(420)
    }
  }, true)
  addEventListener('resize', () => { if (el.clientWidth !== was) { was = el.clientWidth; place() } })
}

for (const list of document.querySelectorAll('.steps')) list.addEventListener('change', () => {
  slices(list)
  if (!$('input:not(:checked)', list)) { const m = $('.meter', list.parentElement); if (!still()) m.animate({ rotate: ['0deg', '360deg'], scale: [1, 1.25, 1] }, spring(0.6, 0.7)); finished(icon('check'), 'All done!', list.dataset.name) }
})
// A little citrus beside each list fills up, one segment for each step you tick
const slices = list => { const m = $('.meter', list.parentElement); [...list.querySelectorAll('input')].forEach((b, i) => m.children[i + 1].classList.toggle('full', b.checked)) }
for (const list of document.querySelectorAll('.steps')) {
  const n = list.children.length, at = (r, a) => `${(20 + r * Math.sin(a)).toFixed(2)} ${(20 - r * Math.cos(a)).toFixed(2)}`
  $('h2', list.parentElement).insertAdjacentHTML('beforeend', `<svg class="meter" viewBox="0 0 40 40" aria-hidden="true"><circle cx="20" cy="20" r="18.500"/>${Array.from({ length: n }, (_, i) => { const a = i * 2 * Math.PI / n, b = (i + 1) * 2 * Math.PI / n, m = (a + b) / 2, g = 0.09; return `<path d="M${at(3.5, m)}L${at(14.5, a + g)}A14.500 14.500 0 0 1 ${at(14.5, b - g)}Z"/>` }).join('')}</svg>`)
  slices(list)
}

const find = $('.index input')
if (find) {
  const kinds = [...document.querySelectorAll('.sorts button')]
  let only = null
  const items = [...document.querySelectorAll('.links li')], groups = [...document.querySelectorAll('.group')]
  const look = () => {
    const words = find.value.toLowerCase().split(/\s+/).filter(Boolean)
    for (const i of items) i.hidden = !words.every(w => i.dataset.find.includes(w)) || (only && i.closest('.group').dataset.fruit !== only)
    for (const b of kinds) b.ariaPressed = String(b.dataset.kind === only)
    for (const g of groups) g.hidden = !$('li:not([hidden])', g)
    $('.none').hidden = groups.some(g => !g.hidden)
  }
  find.addEventListener('input', () => { only = null; look() }); look()
  const sort = kind => { only = kind; find.value = ''; look(); }
  for (const b of kinds) b.onclick = () => sort(only === b.dataset.kind ? null : b.dataset.kind)
  // Drop a real file on the page. Only its name is read, never what is in it
  const types = { pdf: /\.pdf$/i, image: /\.(heic|heif|jpe?g|png|webp|tiff?|gif|avif|bmp)$/i, video: /\.(mov|mp4|m4v|avi|mkv|webm|mp3|m4a|wav|aiff?|flac)$/i, quick: /\.(app|zip|dmg|docx?|rtf|txt|pages)$/i }
  const page = $('.index'), has = e => e.dataTransfer?.types.includes('Files')
  let deep = 0
  addEventListener('dragenter', e => { if (has(e)) { deep++; page.classList.add('over') } })
  addEventListener('dragleave', e => { if (has(e) && --deep <= 0) { deep = 0; page.classList.remove('over') } })
  addEventListener('dragover', e => { if (has(e)) e.preventDefault() })
  addEventListener('drop', e => {
    if (!has(e)) return
    e.preventDefault(); deep = 0; page.classList.remove('over')
    const name = e.dataTransfer.files[0]?.name ?? '', kind = Object.keys(types).find(k => types[k].test(name))
    if (!kind) return finished(icon('search'), 'Hmm, not that one', 'We don\'t have guides for it yet', false)
    sort(kind); finished(icon('lock'), 'Here\'s what you can do', 'We only read its name')
  })
  find.addEventListener('keydown', e => { if (e.key === 'Enter') $('.links li:not([hidden]) a')?.click(); if (e.key === 'Escape') { find.value = ''; only = null; look() } })
  addEventListener('keydown', e => { if (e.key === '/' && !e.metaKey && !e.ctrlKey && document.activeElement !== find) { e.preventDefault(); find.focus() } })
}

// The privacy policy and the terms come short or in full
const brief = $('.legal .lengths')
if (brief) {
  const legal = $('.legal'), [short, full] = brief.children
  const set = on => {
    const now = () => { legal.classList.toggle('short', on); short.ariaPressed = String(on); full.ariaPressed = String(!on) }
    now(); if (!still()) for (const p of legal.querySelectorAll('.part')) p.animate({ opacity: [0, 1], translate: ['0 10px', '0 0'] }, { duration: 300, easing: 'cubic-bezier(.2,.74,.26,1)' })
    for (const p of legal.querySelectorAll('.part')) p.classList.remove('open')
  }
  short.onclick = () => set(true); full.onclick = () => set(false)
  for (const b of legal.querySelectorAll('.whole')) b.onclick = () => b.closest('.part').classList.add('open')
}
