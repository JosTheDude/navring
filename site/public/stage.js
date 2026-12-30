import { Desk } from './desk.js'
import { fileButtons } from './art.js'
import { still } from './ring.js'
import { Fruit, blend } from './fruit.js'
import { $, icon, rest, relax, free, holds, after, delivered, holding, aim, squeeze, touchable } from './common.js'

const root = document.documentElement, island = $('#island')
const mac = $('.imac'), screen = $('.screen'), words = $('.words'), dock = $('.stops', screen), desk = $('.desk', screen)

const onStage = () => scrollY < innerHeight * 4.7
let back, stale // The ring on the stage is from a drag that ended after you scrolled away
const later = ms => {
  relax(ms); clearTimeout(back)
  // The ring for this stop comes back
  back = setTimeout(() => { if (!onStage()) stale = true; else if (!d.held && !d.keyFile && !d.ring.el.matches(':hover')) { tint(steps[step].kind); d.play({ ...steps[step], ...middle }) } }, Math.min(ms, 500) + 900)
}
after.message = later

// The fruit under the ring. It turns with the scroll, leans toward the slice you point at and rocks when you drop.
const half = new Fruit($('canvas', screen))
const tint = kind => { root.dataset.fruit = screen.dataset.fruit = kind; if (kind !== steps[step].kind || half.held) { half.look.colors = blend(kind, kind, 0); half.held = kind !== steps[step].kind }; half.draw() }
export const release = () => later(0)

desk.insertAdjacentHTML('afterbegin', fileButtons)
const d = new Desk(desk, (what, ...a) => {
  if (what === 'pick') aim(half, d.ring.el, a[0])
  if (d.intro && what !== 'done') return
  if (what === 'lift') { clearTimeout(back); holding(what, d, a); tint(a[0].dataset.kind) }
  else if (what === 'pick') { if (d.held || d.keyFile) holding(what, d, a) }
  else if (what === 'done') {
    const [file, i, title, detail, works] = a
    shown.add(step)
    squeeze(desk, d.at, i); half.push(i); setTimeout(() => aim(half, d.ring.el, null), 170)
    // A file that drops by itself never takes the menu from someone using it
    if (d.intro && island.matches(':hover, :focus-within')) { d.ring.finish(title); later(0) }
    else delivered(d.ring, $('.thumb', file).innerHTML, title, detail, works)
  } else if (what === 'rest') release()
})

// The ring stays over the middle of the fruit, clear of the words
d.stay = true
touchable(half, desk)
// You can also point at the ring and press a slice
{
  const ring = d.ring.el, slice = e => d.ring.groups.indexOf(e.target.closest('.slice')), yours = () => (d.held && !d.intro) || d.keyFile
  const take = () => { clearTimeout(back); if (d.intro) { d.turn++; d.intro = 0; if (d.held) d.home(d.held) } }
  let last = ''
  ring.addEventListener('pointermove', e => {
    const at = `${e.clientX} ${e.clientY}`, i = slice(e), moved = last && at !== last; last = at // Scrolling also sends moves, from the same place
    if (e.pointerType !== 'mouse' || !moved || yours() || i < 0) return
    take(); if (i !== d.ring.current) d.choose(i)
  })
  ring.addEventListener('pointerleave', () => { last = ''; if (yours() || d.intro) return; d.ring.highlight(null); aim(half, ring, null); if (!holds()) later(0) })
  ring.addEventListener('click', e => {
    const i = slice(e), file = d.files.find(f => f.dataset.kind === d.ring.kind); if (yours() || i < 0) return
    take(); d.ring.highlight(i)
    if (file) return d.drop(file)
    d.ring.choose(i); squeeze(desk, d.at, i); half.push(i)
    delivered(d.ring, icon(d.ring.slices[i][1]), d.ring.slices[i][0], 'Opens in the app', false)
  })
}
d.meet = () => { const r = desk.getBoundingClientRect(), k = r.width / desk.offsetWidth; return { x: r.left + middle.x * k, y: r.top + middle.y * k } }

// Each stop is one eighth of a turn. The fruit follows the scroll itself, so it only moves when the hand does.
const [image, video, audio, pdf] = d.files
const steps = [{ file: image, kind: 'image', pick: 0 }, { file: image, kind: 'image', pick: 1 }, { file: video, kind: 'video', pick: 2 }, { file: audio, kind: 'audio', pick: 3 }, { file: pdf, kind: 'pdf', pick: 1 }, { file: null, kind: 'quick', pick: 0 }]
const panels = [...document.querySelectorAll('.panel')], STOP = 0.7
const shown = new Set() // Each stop drops its file once
const stops = [...dock.querySelectorAll('button')]
stops.forEach((b, i) => b.onclick = () => scrollTo({ top: (i + 1) * STOP * innerHeight, behavior: still() ? 'auto' : 'smooth' }))
let step = -1, middle
function place() {
  const width = screen.offsetWidth, high = screen.offsetHeight, side = width > high && high < 520, small = !side && width < 761
  // Below the tallest words, above the row of stops (and the files, on a phone)
  const top = Math.max(...panels.map(p => words.offsetTop + p.offsetTop + p.offsetHeight)) + (small ? 26 : 40), foot = small ? 104 + dock.offsetHeight * 1.3 : 76, room = high - top - foot
  const clear = small ? Infinity : side ? width * 0.24 : width / 2 - 165 // Keeps the fruit off the words or the files
  const size = side ? high - 120 : Math.max(150, Math.min(small ? 270 : 360, room, clear * 1.25))
  desk.style.setProperty('--ring', `${size}px`)
  desk.classList.toggle('tight', size < 300) // Too small for the names, so bigger icons instead
  middle = side ? { x: width * 0.73, y: high / 2 + 14 } : { x: width / 2, y: top + size / 2 + Math.max(0, room - size) * 0.4 }
  Object.assign(half.look, { x: middle.x, y: middle.y + size * 0.05, radius: Math.min(size * (small ? 0.86 : 1.06), clear), shade: size / 2, cell: small ? 1.5 : 2 })
  half.draw()
  // How far the page steps back: the whole Mac fits under the island, stand and all
  const gap = 72, body = high > width ? high + 32 : high * 1.174 + 16 + Math.max(48, Math.min(110, high * 0.11)), far = Math.min(0.8, (high - gap - 24) / body)
  mac.style.setProperty('--far', far); mac.style.setProperty('--drop', `${gap + 16 * far + (high - gap - 24 - body * far) / 2}px`)
}
function go(to) {
  step = to; stale = false
  stops.forEach((b, i) => b.ariaCurrent = String(i + 1 === to))
  const now = stops[to - 1]; dock.classList.toggle('none', !now)
  if (now) { dock.style.setProperty('--at', `${now.offsetLeft}px`); dock.style.setProperty('--wide', `${now.offsetWidth}px`) }
  panels.forEach((p, i) => { p.classList.toggle('on', i === to); p.classList.toggle('past', i < to); p.inert = i !== to })
  if (d.held && !d.intro) return // Someone is dragging a file: leave it in their hand
  const s = steps[to]
  clearTimeout(back); free()
  root.dataset.fruit = screen.dataset.fruit = s.kind; half.held = false
  d.play({ ...s, ...middle, drop: s.file && !shown.has(to) })
}
// Rests at each stop, and moves only in the middle of the way between two
const ease = v => { const f = v % 1, t = Math.max(0, Math.min(1, (f - 0.25) / 0.5)); return Math.floor(v) + t * t * (3 - 2 * t) }
function scroll() {
  const at = scrollY / innerHeight, to = Math.max(0, Math.min(5, Math.round(at / STOP)))
  if (to !== step || (stale && onStage())) go(to)
  if (at < 5) {
    const way = still() ? to : ease(Math.max(0, Math.min(5, at / STOP))), from = Math.floor(way), next = Math.min(5, from + 1)
    if (!still()) half.look.turn = way * 45
    if (!half.held) half.look.colors = blend(steps[from].kind, steps[next].kind, way - from)
    half.draw()
  }
  const back = still() ? 0 : Math.max(0, Math.min(1, (at - 3.8) / 0.7))
  mac.style.setProperty('--p', back * back * (3 - 2 * back)); mac.classList.toggle('back', back > 0)
  root.dataset.fruit = at > 5.1 ? 'image' : screen.dataset.fruit
  rest()
}
addEventListener('scroll', scroll, { passive: true })
// A phone's address bar changes the window's height but not the stage's
let was = [screen.offsetWidth, screen.offsetHeight].join()
addEventListener('resize', () => { const now = [screen.offsetWidth, screen.offsetHeight].join(); if (now === was) return; was = now; place(); d.reset(true); step = -1; scroll() })

place()
scroll()
