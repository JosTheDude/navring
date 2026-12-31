import { Desk } from './desk.js'
import { job } from './jobs.js'
import { edit, editors } from './editor.js'
import { fileButtons, photo, video as clip, pdf as paper, others } from './art.js'
import { rings, spring, still } from './ring.js'
import { Fruit, blend } from './fruit.js'
import { $, icon, rest, relax, free, holds, after, delivered, holding, aim, squeeze, touchable } from './common.js'

const root = document.documentElement, island = $('#island')
const mac = $('.imac'), screen = $('.screen'), words = $('.words'), dock = $('.stops', screen), desk = $('.desk', screen)

const onStage = () => scrollY < innerHeight * 4.7
let back, stale // The ring on the stage is from a drag that ended after you scrolled away
const later = ms => {
  relax(ms); clearTimeout(back)
  // The ring for this stop comes back
  back = setTimeout(() => { if (!onStage()) stale = true; else if (!shut && !d.held && !d.keyFile && !d.ring.el.matches(':hover')) { tint(steps[step].kind); restore(); d.play({ ...steps[step], ...middle }) } }, Math.min(ms, 500) + 900)
}
after.message = later

// The fruit under the ring. It turns with the scroll, leans toward the slice you point at and rocks when you drop.
const half = new Fruit($('canvas', screen))
const tint = kind => { root.dataset.fruit = screen.dataset.fruit = kind; if (kind !== steps[step].kind || half.held) { half.look.colors = blend(kind, kind, 0); half.held = kind !== steps[step].kind }; half.draw() }
export const release = () => later(0)

desk.insertAdjacentHTML('afterbegin', fileButtons)
let dwell, effect, shut // Closes the tool's window, while there is one
const d = new Desk(desk, (what, ...a) => {
  clearTimeout(dwell)
  if (what === 'pick') lean(a[0])
  if (d.intro && what !== 'done') return
  if (what === 'lift') { shut?.(); clearTimeout(back); holding(what, d, a); tint(a[0].dataset.kind) }
  else if (what === 'pick') {
    if (d.held || d.keyFile) holding(what, d, a)
    // Resting on a slice opens the ring inside it, as in the app
    if (d.held && a[0] !== null && rings[inside(a[0])]) dwell = setTimeout(() => enter(inside(a[0])), 420)
  }
  else if (what === 'done') done(...a)
  else if (what === 'rest') release()
})

const lean = i => aim(half, d.ring.el, i, d.ring.slices.length)
const inside = i => `${d.ring.kind}/${d.ring.slices[i][0]}`, kinds = ['image', 'video', 'audio', 'pdf', 'quick']
function enter(kind) {
  d.ring.show(kind); d.ring.fade(); lean(null)
  if (!still()) d.ring.el.animate({ scale: [0.94, 1] }, spring(0.32, 0.76))
  if (d.held && !d.intro) holding('pick', d, [null])
}
// The file on the desk becomes the result, until the ring starts over
const own = new Map(d.files.map(f => [f, f.innerHTML])), restore = () => { for (const [f, was] of own) if (f.innerHTML !== was) f.innerHTML = was }
const first = file => ({ image: photo, video: clip, audio: others.audio, pdf: paper })[file.dataset.kind]
const effects = { Area: 'flash', Window: 'flash', Screen: 'flash', Focus: 'focus', 'Mission Control': 'windows', Lock: 'lock' }
function done(file, i, made) {
  const slice = d.ring.slices[i], n = d.ring.slices.length, picture = file && $('.thumb', file)
  const { title, detail, art, called } = { ...job(slice, file?.dataset, file && first(file)), ...made }
  shown.add(step)
  squeeze(desk, d.at, i, n); half.push(i, n); if (file) setTimeout(() => lean(d.ring.current), 180)
  // A file that drops by itself never takes the menu from someone using it
  if (d.intro && island.matches(':hover, :focus-within')) { d.ring.finish(title); later(0) }
  else delivered(d.ring, art ?? icon(slice[1]), title, detail)
  if (file && !d.intro) setTimeout(() => { picture.innerHTML = art; $('.name', file).textContent = called ?? file.dataset.name }, 160)
  if (slice[0] === 'Dark Mode') $('.lamp').click()
  if (effects[slice[0]]) {
    clearTimeout(effect); delete screen.dataset.now; screen.offsetWidth // Starts over when pressed twice
    screen.dataset.now = effects[slice[0]]; effect = setTimeout(() => delete screen.dataset.now, 1800)
  }
}

// Some tools open a window first, as in the app. What you make there is what lands on the desk
function open(file, i) {
  const keys = !!d.keyFile, { x, y } = d.at
  d.keyFile = null; if (d.held) d.home(d.held)
  clearTimeout(back); free(); d.ring.clear(); d.ring.choose(i); squeeze(desk, d.at, i, d.ring.slices.length); half.push(i, d.ring.slices.length)
  desk.classList.add('working')
  shut = edit(screen, { x, y }, d.ring.slices[i][0], file && { ...file.dataset }, file && first(file), made => {
    shut = null; desk.classList.remove('working'); d.ring.highlight(null); lean(null)
    if (keys) file.focus({ preventScroll: true })
    if (made) done(file, i, made); else later(0)
  })
}

// The ring stays over the middle of the fruit, clear of the words
d.stay = true
touchable(half, desk)
// A slice with a ring inside opens it. The others do their job
const drop = d.drop.bind(d)
d.drop = file => {
  const i = d.ring.current, next = inside(i)
  if (!d.intro && !rings[next] && editors[d.ring.slices[i][0]]) return open(file, i)
  if (d.intro || !rings[next]) return file ? drop(file) : (d.ring.choose(i), done(null, i))
  clearTimeout(dwell); enter(next)
  if (d.keyFile) d.choose(0)
  else if (d.held) { d.home(d.held); relax(0) }
}
// You can also point at the ring and press, anywhere on it
{
  const ring = d.ring.el, hub = e => e.target.closest('.hub'), yours = () => (d.held && !d.intro) || d.keyFile
  const slice = e => {
    const i = d.ring.groups.indexOf(e.target.closest('.slice')), { x, y } = d.local(e.clientX, e.clientY)
    return i < 0 && !hub(e) ? d.ring.hit(x - d.at.x, y - d.at.y, d.at.size) : i // A gap belongs to the slice nearest to it
  }
  const take = () => { clearTimeout(back); if (d.intro) { d.turn++; d.intro = 0; if (d.held) d.home(d.held) } }
  let last = ''
  ring.addEventListener('pointermove', e => {
    const at = `${e.clientX} ${e.clientY}`, moved = last && at !== last; last = at // Scrolling also sends moves, from the same place
    if (e.pointerType !== 'mouse' || !moved || yours()) return
    take()
    if (hub(e)) { if (d.ring.current !== null) d.choose(null); if (!d.ring.telling) d.ring.label.textContent = d.ring.kind.includes('/') ? 'Back' : 'Next ring'; return }
    const i = slice(e); if (i !== null && i !== d.ring.current) d.choose(i)
  })
  ring.addEventListener('pointerleave', () => { last = ''; if (yours() || d.intro) return; d.ring.highlight(null); lean(null); if (!holds()) later(0) })
  ring.addEventListener('click', e => {
    if (yours()) return
    take()
    const { kind } = d.ring, [root] = kind.split('/')
    if (hub(e)) {
      if (kind !== root) return enter(kind.slice(0, kind.lastIndexOf('/')))
      return stops[(kinds.indexOf(root) + 1) % kinds.length].click()
    }
    const i = slice(e); if (i === null) return
    d.ring.highlight(i); d.drop(d.files.find(f => f.dataset.kind === root))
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
  shut?.()
  step = to; stale = false
  stops.forEach((b, i) => b.ariaCurrent = String(i + 1 === to))
  const now = stops[to - 1]; dock.classList.toggle('none', !now)
  if (now) { dock.style.setProperty('--at', `${now.offsetLeft}px`); dock.style.setProperty('--wide', `${now.offsetWidth}px`) }
  panels.forEach((p, i) => { p.classList.toggle('on', i === to); p.classList.toggle('past', i < to); p.inert = i !== to })
  if (d.held && !d.intro) return // Someone is dragging a file: leave it in their hand
  const s = steps[to]
  clearTimeout(back); free(); restore()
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
