// What every page shares: the island, buttons that turn into a tick, fruit you can touch, and the live keycaps.
import { acting } from './hand.js'
import { icons } from './icons.js'
import { spring, still } from './ring.js'
import { tile } from './fruit.js'
import './juice.js'

export const $ = (s, el = document) => el.querySelector(s)
export const icon = n => `<svg class="icon" viewBox="0 0 24 24" aria-hidden="true">${icons[n]}</svg>`
export const css = ({ duration, easing }) => `${duration.toFixed(0)}ms ${easing}`
export const brew = 'brew install --cask JosTheDude/tap/navring'

const root = document.documentElement
root.style.setProperty('--morph', css(spring(0.42, 0.78)))
root.style.setProperty('--dial', css(spring(0.62, 0.84)))
root.style.setProperty('--snap', css(spring(0.3, 0.82)))
root.style.setProperty('--jelly', css(spring(0.5, 0.58)))
root.style.setProperty('--dither', tile())

// The island is the menu, and it always stays usable. It grows downward to say what just happened, all in one piece.
const island = $('#island'), news = $('#news'), views = Object.fromEntries([...document.querySelectorAll('header .view')].map(v => [v.dataset.view, v]))
const dots = $('.dots', island), places = $('.places', island)
let busy = false, calm, parcel, opened = null // Where the page was when the phone menu opened
// Scrolling folds the menu: the links slide shut and GitHub keeps only its icon
let sizes = {}, unfolded = -Infinity
function menu(small) {
  const v = views.nav
  if (sizes.at !== innerWidth) {
    v.classList.add('sizing'); v.style.minWidth = ''; v.classList.remove('folded'); const open = v.offsetWidth
    v.classList.add('folded'); sizes = { at: innerWidth, open, small: v.offsetWidth }
    v.classList.toggle('folded', island.dataset.menu === 'small'); v.offsetWidth; v.classList.remove('sizing')
  }
  if (!small && island.dataset.menu === 'small') unfolded = performance.now()
  v.classList.toggle('folded', small); island.dataset.menu = small ? 'small' : 'open'
  return small ? sizes.small : sizes.open
}
let said = null // The message that shows
/** How wide a view wants to be, whatever it is stretched to. */
const natural = v => { v.classList.add('sizing'); const was = v.style.minWidth; v.style.minWidth = ''; const w = v.offsetWidth; v.style.minWidth = was; v.offsetWidth; v.classList.remove('sizing'); return w }
/** Shows a message in the lower half of the island, or tucks it away again without a name. */
function tell(name) {
  if (name && name !== said) { const v = views[name]; v.classList.add('sizing'); v.style.minWidth = `${island.offsetWidth}px`; v.offsetWidth; v.classList.remove('sizing') } // Starts as wide as the menu is now
  said = name
  for (const n of ['file', 'done']) views[n].classList.toggle('on', n === name)
  news.classList.toggle('fell', !!name); rest()
  root.style.setProperty('--room', name ? `${views[name].offsetHeight - 36}px` : '0px') // The opening's headline makes room
}
/** One black shape: the menu, and under it the list of pages on a phone or what just happened. */
export const rest = () => {
  const v = opened === null && said ? views[said] : null, nav = views.nav
  const bar = menu(!(opened !== null || scrollY < innerHeight * 0.3 || island.matches(':hover, :focus-within')))
  const w = v ? Math.max(bar, Math.min(Math.max(bar + 40, natural(v)), root.clientWidth - 24)) : bar // Swells a little past the menu for a message
  const h = nav.offsetHeight + (opened !== null ? places.offsetHeight : v ? v.offsetHeight : 0)
  Object.assign(island.style, { width: `${w}px`, height: `${h}px`, borderRadius: `${Math.min(h / 2, v ? 26 : 30)}px` })
  nav.style.minWidth = `${w}px`; if (v) v.style.minWidth = `${w}px`
}
for (const e of ['pointerenter', 'pointerleave', 'focusin']) island.addEventListener(e, rest)
island.addEventListener('focusout', () => setTimeout(rest))

// On a phone the island opens downward into the list of pages, and gets out of the way as soon as you look elsewhere
function shut() { if (opened !== null) { opened = null; dots.ariaExpanded = 'false'; dots.blur(); island.classList.remove('opened') } }
const fold = () => { if (opened !== null) { shut(); rest() } }
dots.onclick = () => { if (opened !== null) return fold(); free(); opened = scrollY; dots.ariaExpanded = 'true'; island.classList.add('opened'); rest() }
addEventListener('pointerdown', e => { if (!island.contains(e.target)) fold() })
addEventListener('scroll', () => { if (opened !== null && Math.abs(scrollY - opened) > 24) fold() }, { passive: true })
addEventListener('keydown', e => { if (e.key === 'Escape' && opened !== null) { fold(); dots.focus() } })
addEventListener('resize', fold); addEventListener('pageshow', e => { if (e.persisted) fold() })
// The small menu button only shows while the menu is folded. Pointing at the island opens it, and so does a tap
$('.unfold', island).onclick = e => { if (e.pointerType !== 'mouse') $('.wide a', views.nav).focus() }
// A click meant for that button must not land on the link that slides in under the pointer
$('.wide', views.nav).addEventListener('click', e => { if (e.detail && e.timeStamp - unfolded < 600) { e.preventDefault(); e.stopPropagation(); document.activeElement.blur() } }, true)
// Light until you choose. The choice stays in this browser
function lights(now) {
  const bar = $('meta[name=theme-color]'); if (bar) bar.content = now === 'dark' ? '#421322' : '#ffb42e'
  if (root.dataset.theme !== now) { root.dataset.theme = now; dispatchEvent(new Event('theme')) }
}
function chosen() { try { lights(localStorage.theme === 'dark' ? 'dark' : 'light') } catch {} }
for (const b of document.querySelectorAll('.lamp')) b.onclick = e => {
  const next = root.dataset.theme === 'dark' ? 'light' : 'dark', r = b.getBoundingClientRect(), x = r.left + r.width / 2, y = r.top + r.height / 2
  const flip = () => { lights(next); try { localStorage.theme = next } catch {} }
  if (e.detail) b.blur() // Pressed with a pointer, so the menu may fold again
  if (still() || !document.startViewTransition) return flip()
  root.style.setProperty('--x', `${x}px`); root.style.setProperty('--y', `${y}px`); root.style.setProperty('--far', `${Math.hypot(Math.max(x, innerWidth - x), Math.max(y, innerHeight - y))}px`)
  root.classList.add('flip'); document.startViewTransition(flip).finished.finally(() => root.classList.remove('flip'))
}
chosen(); addEventListener('storage', chosen); addEventListener('pageshow', chosen)
/** A message is on its way or showing. `relax` puts it away. */
export const hold = () => { clearTimeout(calm); clearTimeout(parcel); busy = true }
export const relax = ms => { clearTimeout(calm); calm = setTimeout(free, ms) }
export const free = () => { clearTimeout(calm); clearTimeout(parcel); busy = false; tell(null); rest() }
export const holds = () => busy
// The first size is just there. Growing into it on every page would be an entrance nobody asked for
island.classList.add('sizing'); rest(); island.offsetWidth; island.classList.remove('sizing')
/** What to do once a message has been read. The opening also brings its ring back. */
export const after = { message: relax }

/** The island says what just happened. `works` is false for tools that only open in the app. */
export function finished(art, title, detail, works = true, time = 500) {
  if (acting()) return
  const v = views.done, wait = works && !still() ? time : 0
  $('.mini', v).innerHTML = art; $('.title', v).textContent = title; $('.detail', v).textContent = detail
  $('.ringed', v).style.display = works ? '' : 'none'
  $('.bar', v).animate({ strokeDashoffset: [1, 0] }, { duration: wait, easing: 'cubic-bezier(.4,0,.2,1)', fill: 'forwards' })
  $('.ringed path', v).animate({ strokeDashoffset: [24, 0] }, { duration: still() ? 0 : 220, delay: wait, easing: 'ease-out', fill: 'both' })
  hold(); tell('done'); after.message(wait + 2400)
}
/** For something done on a ring. The ring answers first, where you are looking, then hands the result up to the island. */
export function delivered(ring, art, title, detail, works = true, sub = 'in the app') {
  if (acting()) return ring.finish(title, works ? '' : sub)
  hold(); ring.finish(title, works ? '' : sub)
  if (still()) return finished(art, title, detail, works)
  parcel = setTimeout(() => {
    const from = $('.hub', ring.el).getBoundingClientRect(), v = views.done, mini = $('.mini', v), time = 620
    finished(art, title, detail, works, time)
    const x = from.left + from.width / 2, y = from.top + from.height / 2
    const to = [document.documentElement.clientWidth / 2 - parseFloat(v.style.minWidth) / 2 + mini.offsetLeft + mini.offsetWidth / 2, island.offsetTop + news.offsetTop + mini.offsetTop + mini.offsetHeight / 2] // Where it settles, not where it is on its way there
    const it = document.body.appendChild(Object.assign(document.createElement('div'), { className: 'parcel', ariaHidden: 'true', innerHTML: `<div>${art}</div>` }))
    mini.animate({ opacity: [0, 0] }, time)
    it.animate([
      { translate: `${x}px ${y}px`, scale: 0.4, opacity: 0, easing: 'cubic-bezier(.2,.74,.26,1)' },
      { translate: `${x}px ${y - 16}px`, scale: 1.3, opacity: 1, offset: 0.3, easing: 'cubic-bezier(.5,0,.2,1)' },
      { translate: `${to[0]}px ${to[1]}px`, scale: 1, opacity: 1 },
    ], { duration: time, fill: 'forwards' }).finished.then(() => {
      it.remove(); if (v.classList.contains('on')) news.animate({ scale: [1, 1.035, 1] }, { duration: 240, easing: 'ease-out' })
    })
  }, works ? 640 : 220)
}
/** The button's icon turns into a tick, then back. With no icon, its words do. The button never changes size. */
export function ticked(b) {
  if (!b) return
  const art = $(':scope > svg', b), run = b.ticking = Symbol(), tick = '<path class="yes" d="m5 12.6 4.6 4.6L19 7.4" pathLength="1"/>'
  if (!b.classList.contains('ticked')) b.style.setProperty('--ink', getComputedStyle(b).color)
  $('.yes', b)?.remove()
  b.classList.add('ticked');
  (art ?? b).insertAdjacentHTML('beforeend', art ? tick : `<span class="yes" aria-hidden="true"><svg viewBox="0 0 24 24">${tick.replace(' class="yes"', '')}</svg></span>`)
  const yes = $('.yes', b)
  if (!still()) {
    (art ?? $('svg', yes)).animate({ scale: [0.7, 1] }, spring(0.34, 0.6));
    (art ? yes : $('path', yes)).animate({ strokeDashoffset: [1, 0] }, { duration: 260, delay: 60, easing: 'cubic-bezier(.4,0,.2,1)', fill: 'backwards' })
  }
  setTimeout(() => { if (b.ticking === run) b.classList.remove('ticked') }, 1160)
  setTimeout(() => { if (b.ticking === run) yes.remove() }, 1400)
}
export const got = () => finished('<img src="/icon.png" width="42" alt="">', 'Downloading Navring', 'Free and open source')
// A phone can't run Navring, so there the download and the commands go to your Mac. site.css asks the same question to swap the words
export const away = matchMedia('(hover: none) and (pointer: coarse) and (scripting: enabled)')
export const app = { title: 'Navring', url: `${location.origin}/?get` } // Opened on a Mac, this starts the download
export async function copy(text, b) {
  const link = text === app.url, where = link ? 'Open it on your Mac' : away.matches ? "For your Mac's Terminal" : 'Paste it into Terminal'
  try { await navigator.clipboard.writeText(text); ticked(b); finished(icon('clipboard'), 'Copied', where) }
  catch { finished(icon(link ? 'laptop' : 'terminal'), link ? 'Open this on your Mac' : 'Copy this', text, false) }
}
/** Hands the app or a command to the phone's share sheet. Copies it where there is none. */
export async function send(what, b) {
  if (!navigator.share) return copy(what.url ?? what.text, b)
  try { await navigator.share(what); ticked(b); finished(icon('share'), 'Shared', what.url ? 'Open it on your Mac' : "For your Mac's Terminal") }
  catch (e) { if (!['AbortError', 'InvalidStateError'].includes(e.name)) copy(what.url ?? what.text, b) } // Closing the sheet is an answer too
}
export const command = (text, b) => away.matches ? send({ text }, b) : copy(text, b)
addEventListener('click', e => {
  const a = e.target.closest('a[href="/download"]')
  if (!a || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return
  const b = a.matches('.btn, .waiting, .offer a') ? a : null
  if (away.matches && !a.closest('.offer')) { e.preventDefault(); return send(app, b) }
  got(); ticked(b)
})
// Sent from a phone and opened on a Mac: get going
if (location.search === '?get') {
  history.replaceState(history.state, '', location.pathname)
  if (!away.matches && /Mac/.test(navigator.platform)) addEventListener('load', () => { got(); location.href = '/download' })
}

// The small menu on a phone, for when you'd rather do it right there
const offer = document.body.appendChild(Object.assign(document.createElement('div'), { className: 'offer', popover: 'auto' }))
const row = (art, words, act) => {
  const b = Object.assign(document.createElement(act ? 'button' : 'a'), { innerHTML: `${icon(art)}${words}` })
  if (act) b.onclick = () => act(b); else b.href = '/download'
  return b
}
/** Pressing `b` opens the menu beside it, with what `rows` makes. */
function offers(b, rows) {
  b.popoverTargetElement = offer // The browser opens and closes it, and gives the focus back
  b.addEventListener('click', () => {
    if (offer.matches(':popover-open')) return
    offer.replaceChildren(...rows())
    const r = b.getBoundingClientRect(), wide = 296, high = offer.children.length * 48 + 12, x = r.left + r.width / 2
    const up = r.bottom + high + 20 > innerHeight, beside = up && r.top - high < 80 && r.right + wide + 22 < innerWidth // Clear of the island on a phone on its side
    if (beside) return Object.assign(offer.style, { left: `${r.right + 10}px`, top: `${innerHeight - high - 12}px`, transformOrigin: `0 ${r.top + r.height / 2 - innerHeight + high + 12}px` })
    const left = Math.max(12, Math.min(x - wide / 2, root.clientWidth - wide - 12))
    Object.assign(offer.style, { left: `${left}px`, top: `${up ? r.top - high - 10 : r.bottom + 10}px`, transformOrigin: `${x - left}px ${up ? '100%' : '0'}` })
  })
}
const tuck = () => { if (offer.matches(':popover-open')) offer.hidePopover() }
offer.addEventListener('click', e => { if (e.target.closest('a, button')) setTimeout(tuck, 1160) }) // After its tick
addEventListener('scroll', tuck, { passive: true }); addEventListener('resize', tuck)

/** Leans a fruit toward slice `i` of `n`, and lights that segment. */
export function aim(f, ring, i, n = 8) {
  const a = i * 2 * Math.PI / n
  f.toward(i === null ? 0 : Math.sin(a), i === null ? 0 : Math.cos(a)); f.light(n === 8 ? i : null)
  ring.style.transform = `perspective(900px) rotateX(${i === null || still() ? 10 : 10 + 5 * Math.cos(a)}deg) rotateY(${i === null || still() ? 0 : 5 * Math.sin(a)}deg)`
}

/** Juice flies out of a point, starting `near` away from it, spread over an arc around the angle `a`. */
function splash(where, x, y, near, a, arc) {
  if (still()) return
  for (let k = 0; k < 9; k++) {
    const drop = where.appendChild(Object.assign(document.createElement('i'), { className: near < 10 ? 'drop pith' : 'drop' })), b = a + (k - 4) * arc / 9
    const from = near, to = from + 60 + (k * 37 % 70), big = 0.5 + (k * 53 % 10) / 10
    const spot = r => `${x + r * Math.cos(b)}px ${y + r * Math.sin(b)}px`
    drop.style.rotate = `${b * 180 / Math.PI + 225}deg`
    drop.animate({ translate: [spot(from), spot(to)], scale: [big, 0], opacity: [1, 1] }, { duration: 420 + k * 17, easing: 'cubic-bezier(.2,.74,.26,1)', fill: 'both' }).finished.then(() => drop.remove())
  }
}

export const squeeze = (where, { x, y, size }, i, n = 8) => splash(where, x, y, size * 0.47, (i * 360 / n - 90) * Math.PI / 180, 1.17)

/** Press a fruit and it gives, with a splash under your finger. With `spin` you can also turn it and let it run, and `stopped` hears when it is done. */
export function touchable(f, where, spin, stopped) {
  const { look } = f, spot = e => { const r = where.getBoundingClientRect(), x = e.clientX - r.left, y = e.clientY - r.top; return { x, y, dx: (x - look.x) / look.radius, dy: (y - look.y) / look.radius / Math.cos(look.tilt) } }
  const on = e => !e.target.closest('button, a, .slice, .floor, .hub, .controls, .answer, .win') && Math.hypot(spot(e).dx, spot(e).dy) < 1
  let grip, speed = 0
  where.addEventListener('pointermove', e => { if (!grip) where.style.cursor = on(e) ? spin ? 'grab' : 'pointer' : '' })
  where.addEventListener('pointerdown', e => {
    if (e.button || !on(e)) return
    const s = spot(e); speed = 0; grip = { far: 0, a: Math.atan2(s.dy, s.dx), t: e.timeStamp }
    if (spin) { where.setPointerCapture(e.pointerId); where.style.cursor = 'grabbing' }
  })
  if (spin) where.addEventListener('pointermove', e => {
    if (!grip) return
    const s = spot(e), a = Math.atan2(s.dy, s.dx), by = Math.atan2(Math.sin(a - grip.a), Math.cos(a - grip.a)) * 180 / Math.PI, ms = Math.max(1, e.timeStamp - grip.t)
    grip.far += Math.abs(by); grip.a = a; grip.t = e.timeStamp
    speed = speed * 0.6 + by / ms * 0.4; look.turn += by; f.draw()
  })
  where.addEventListener('pointerup', e => {
    if (!grip) return
    const { far, t } = grip, s = spot(e); grip = null; where.style.cursor = spin ? 'grab' : 'pointer'
    if (far < 2) { f.push(Math.atan2(s.dx, -s.dy) / Math.PI * 4); return splash(where, s.x, s.y, 6, 0, 2 * Math.PI) }
    if (still() || e.timeStamp - t > 80) return stopped?.()
    speed = Math.max(-1.2, Math.min(1.2, speed)); let was = performance.now()
    requestAnimationFrame(function run(now) {
      const ms = Math.min(32, Math.max(0, now - was)); was = now
      if (grip) return
      if (Math.abs(speed) < 0.004) return stopped?.()
      look.turn += speed * ms; speed *= Math.exp(-ms / 420); f.draw(); requestAnimationFrame(run)
    })
  })
  where.addEventListener('pointercancel', () => { grip = null })
}

/** What the island shows while a file is in the hand. */
export function holding(what, d, a) {
  if (acting()) return
  const v = views.file
  if (what === 'lift') {
    $('.mini', v).innerHTML = $('.thumb', a[0]).innerHTML; $('.what', v).textContent = $('.name', a[0]).textContent
    $('.tool', v).innerHTML = '<kbd>⌥ option</kbd>'
    hold()
  } else $('.tool', v).innerHTML = a[0] === null ? 'Choose a tool' : icon(d.ring.slices[a[0]][1]) + d.ring.slices[a[0]][0]
  tell('file')
}
// Hold the real key and the ones on the page go down with it
const keys = { Alt: '⌥', Meta: '⌘' }
const press = (e, on) => { if (keys[e.key]) for (const k of document.querySelectorAll('kbd')) if (k.textContent.startsWith(keys[e.key])) k.classList.toggle('down', on) }
addEventListener('keydown', e => press(e, true)); addEventListener('keyup', e => press(e, false))
addEventListener('blur', () => { for (const k of document.querySelectorAll('kbd.down')) k.classList.remove('down') })

/** Something you can pick up. It stretches after the hand, `far` at most, and springs home when you let go. `move` and `drop` hear where it is. */
export function pull(el, { far = Infinity, move, drop } = {}) {
  let from, was
  const by = e => { const x = e.clientX - from.x, y = e.clientY - from.y, d = Math.hypot(x, y), k = far === Infinity || !d ? 1 : far * (1 - Math.exp(-d / far)) / d; return { x: x * k, y: y * k, d } }
  el.addEventListener('pointerdown', e => { if (e.button) return; el.setPointerCapture(e.pointerId); from = { x: e.clientX, y: e.clientY }; was = 0 })
  el.addEventListener('pointermove', e => { if (!from) return; const p = by(e); was = Math.max(was, p.d); if (was < 4) return; el.classList.add('pulled'); el.style.translate = `${p.x}px ${p.y}px`; move?.(p, e) })
  const end = e => {
    if (!from) return
    const p = by(e), at = el.style.translate; from = null; el.classList.remove('pulled'); el.style.translate = ''
    if (was >= 4) { if (!still()) el.animate({ translate: [at, '0 0'] }, spring(0.42, 0.58)); drop?.(p, e) }
  }
  el.addEventListener('pointerup', end); el.addEventListener('pointercancel', end)
  el.addEventListener('click', e => { if (was >= 4) { e.stopImmediatePropagation(); was = 0 } }, true) // Letting go is not a press
}

const effects = { Area: 'flash', Window: 'flash', Screen: 'flash', Focus: 'focus', 'Mission Control': 'windows', Lock: 'lock' }
let playing
/** Some tools on the Quick ring do it to the page. The rest of the look is in the CSS, on `data-now`. */
export function effect(where, name) {
  if (name === 'Dark Mode') $('.lamp').click()
  if (!effects[name]) return
  clearTimeout(playing); delete where.dataset.now; where.offsetWidth // Starts over when pressed twice
  where.dataset.now = effects[name]; playing = setTimeout(() => delete where.dataset.now, 1800)
}

/** Calls `then` once, when most of `el` is on the screen. */
export function seen(el, then) {
  const eye = new IntersectionObserver(([e]) => { if (e.isIntersecting) { eye.disconnect(); then() } }, { threshold: 0.6 }); eye.observe(el)
}

for (const el of document.querySelectorAll('[data-icon]')) el.insertAdjacentHTML('afterbegin', icon(away.matches && el.matches('[href="/download"]') ? 'share' : el.dataset.icon))
for (const el of document.querySelectorAll('[data-brew]')) { el.onclick = () => command(brew, el); if (away.matches && el.ariaLabel) el.ariaLabel = el.ariaLabel.replace('Copy', 'Send') }
for (const el of document.querySelectorAll('[data-more]')) offers(el, () => [row('download', 'Download here'), row('copy', 'Copy Homebrew command', b => copy(brew, b)), row('share', 'Send Homebrew command', b => send({ text: brew }, b))])
// A command inside a sentence copies itself when you press it. On a phone it asks where to
for (const code of document.querySelectorAll('main :is(details, .part, .rows) code')) if (code.textContent.startsWith('brew')) {
  const text = code.textContent, b = Object.assign(document.createElement('button'), { className: 'copy', ariaLabel: `${away.matches ? 'Send or copy' : 'Copy'} ${text}` })
  code.replaceWith(b); b.append(code)
  if (away.matches) offers(b, () => [row('share', 'Send to your Mac', b => send({ text }, b)), row('copy', 'Copy command', b => copy(text, b))])
  else b.onclick = () => copy(text)
}
