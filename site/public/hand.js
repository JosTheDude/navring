// A hand that plays with each toy once as you come to it, so it is clear that you can too.
// It sends the same pointer events yours does, so a toy answers it exactly as it would answer you.
import { still } from './ring.js'

const ID = 4242, calm = t => t < 0.5 ? 4 * t ** 3 : 1 - (2 - 2 * t) ** 3 / 2, rush = t => t * t
const toys = [], near = new Set()
let now = null, grip = null, timer, scrolled = 0, moved = { t: -Infinity }
/** Is the hand playing? Then nothing it does is announced, because you didn't do it. */
export const acting = () => !!now

// A made up pointer can't be captured for real, so remember who asked
const capture = Element.prototype.setPointerCapture
Element.prototype.setPointerCapture = function (id) { if (id === ID) grip = this; else capture.call(this, id) }

/** A point in an element, wherever it has moved to by then. */
export const at = (el, x = 0.5, y = 0.5) => () => { const r = el.getBoundingClientRect(); return [r.left + r.width * x, r.top + r.height * y] }
const spot = to => typeof to === 'function' ? to() : at(to)()
const glove = `<svg viewBox="0 0 24 24"><path class="skin" d="M6 14V4a2 2 0 0 1 4 0v5a2 2 0 0 1 4 0 2 2 0 0 1 4 1 2 2 0 0 1 4 1v3a8 8 0 0 1-8 8h-2c-2.8 0-4.5-.86-5.99-2.34l-3.6-3.6a2 2 0 0 1 2.83-2.82L6 14Z"/><path d="M10 9v2M14 9v2M18 10v1"/></svg>`

class Hand {
  constructor(toy) { this.toy = toy; this.el = Object.assign(document.createElement('div'), { className: 'hand', ariaHidden: 'true', innerHTML: `<i></i>${glove}` }) }
  /** Where the hand is on the page now. It is kept as a place in the toy, so it scrolls along. */
  get here() { const r = this.toy.el.getBoundingClientRect(); return [r.left + this.x, r.top + this.y] }
  put([x, y]) { const r = this.toy.el.getBoundingClientRect(); this.x = x - r.left; this.y = y - r.top; this.el.style.translate = `${this.x}px ${this.y}px` }
  send(type, [x, y] = this.here, Kind = PointerEvent) {
    let to = grip ?? document.elementFromPoint(x, y); if (!this.toy.el.contains(to)) to = this.toy.el
    if (this.toy.mouse && this.over && this.over !== to && !this.over.contains(to)) this.leave(to)
    this.over = to
    if (type === 'click') to = to.closest('label')?.control ?? to // Pressing a label would take the keyboard's focus
    to.dispatchEvent(new Kind(type, { bubbles: true, cancelable: true, composed: true, clientX: x, clientY: y, pointerId: ID, pointerType: this.toy.mouse ? 'mouse' : 'touch', buttons: this.held ? 1 : 0, button: type === 'pointermove' ? -1 : 0 }))
  }
  leave(to) { for (let e = this.over; e && this.toy.el.contains(e) && !(to && e.contains(to)); e = e.parentElement) e.dispatchEvent(new PointerEvent('pointerleave', { pointerId: ID, pointerType: 'mouse' })); this.over = null }
  mine() { if (now !== this) throw this }
  async wait(ms) { this.mine(); await new Promise(r => setTimeout(r, ms)); this.mine() }
  /** Moves to a place. `each` hears how far along it is, from 0 to 1. */
  async go(to, ms = 620, { ease = calm, each } = {}) {
    this.mine()
    if (!this.el.isConnected) { // Comes in from a little below
      const [x, y] = spot(to); this.toy.el.append(this.el); this.put([x + 46, y + 70])
      this.el.animate({ opacity: [0, 1] }, { duration: 260, easing: 'ease-out' })
    }
    const r = this.toy.el.getBoundingClientRect(), from = [this.here[0] - r.left, this.here[1] - r.top], start = performance.now()
    for (let k = 0; k < 1;) {
      const t = await new Promise(requestAnimationFrame); this.mine()
      k = Math.max(0, Math.min(1, (t - start) / ms)); const e = ease(k), box = this.toy.el.getBoundingClientRect(), end = spot(to)
      this.put([box.left + from[0] + (end[0] - box.left - from[0]) * e, box.top + from[1] + (end[1] - box.top - from[1]) * e])
      each?.(e); this.send('pointermove')
    }
  }
  down() { this.mine(); this.held = this.here; this.el.classList.add('down'); this.send('pointerdown'); $ring(this.el) }
  up(click) { this.mine(); this.send('pointerup'); grip = this.held = null; this.el.classList.remove('down'); if (click) this.send('click', this.here, MouseEvent) }
  async tap(to, ms) { await this.go(to, ms); await this.wait(90); this.down(); await this.wait(130); this.up(true); await this.wait(120) }
  async drag(a, b, ms = 760) { await this.go(a); await this.wait(90); this.down(); await this.wait(140); await this.go(b, ms); await this.wait(180); this.up() }
  /** A real slider doesn't listen to made up pointers, so this moves it along with the hand. */
  async slide(input, to, ms = 900) {
    const from = +input.value, max = +input.max, x = v => at(input, v / max)
    await this.go(x(from)); this.el.classList.add('down'); $ring(this.el); await this.wait(140)
    await this.go(x(to), ms, { each: k => { input.value = from + (to - from) * k; input.dispatchEvent(new Event('input', { bubbles: true })) } })
    this.el.classList.remove('down')
  }
  /** Takes a fruit by its edge and lets it run. */
  async spin({ x, y, radius, tilt }) {
    const rim = a => () => { const r = this.toy.el.getBoundingClientRect(); return [r.left + x + radius * 0.8 * Math.cos(a), r.top + y + radius * 0.8 * Math.sin(a) * Math.cos(tilt)] }
    await this.go(rim(-2.5)); await this.wait(90); this.down(); await this.wait(140)
    let a = -2.5; await this.go(() => rim(a)(), 520, { ease: rush, each: k => { a = -2.5 + 1.5 * k; this.put(rim(a)()) } })
    this.up()
  }
  /** Lets go of everything. Something still in the hand goes back to where it was picked up. */
  end() {
    if (now !== this) return
    if (this.held) { const home = this.home ?? this.held; this.send('pointermove', home); this.send('pointercancel', home) }
    if (this.toy.mouse && this.over) this.leave()
    this.undo?.(); grip = this.held = null; now = null
    this.el.classList.remove('down'); const el = this.el
    if (el.isConnected) el.animate({ opacity: [1, 0], scale: [1, 0.8] }, { duration: 200, easing: 'ease-in', fill: 'forwards' }).finished.finally(() => el.remove())
  }
}
const $ring = el => el.querySelector('i').animate({ scale: [0.3, 1.5], opacity: [0.9, 0] }, { duration: 460, easing: 'cubic-bezier(.2,.74,.26,1)' })

async function play(toy) {
  const h = now = new Hand(toy); toy.tries++
  try { await toy.play(h); await h.wait(160); toy.done = true } catch (e) { if (e !== h) { toy.done = true; h.end(); throw e } }
  h.end()
}
// It waits until you have stopped scrolling, and never starts under a mouse that is on the move
function look() {
  clearTimeout(timer)
  const next = toys.find(t => near.has(t.el) && !t.done && t.tries < 3); if (!next) return
  const t = performance.now(), busy = now || document.hidden || t - scrolled < 280 || (next.el.contains(moved.on) && t - moved.t < 1400) || document.querySelector('.island.opened')
  if (!busy && !still()) play(next)
  timer = setTimeout(look, 300)
}
const eye = new IntersectionObserver(list => {
  for (const { target, isIntersecting } of list) { if (isIntersecting) near.add(target); else { near.delete(target); if (now?.toy.el === target) now.end() } }
  clearTimeout(timer); timer = setTimeout(look, 300)
}, { threshold: 0.55 })

/** Shows once how `el` works. `mouse` is for toys that answer to pointing. */
export function hand(el, play, mouse = false) { toys.push({ el, play, mouse, tries: 0 }); eye.observe(el) }

/** For a toy you can use without touching it, like with a real key. */
export const used = el => { const t = toys.find(t => t.el === el); if (t) t.done = true }

const toyOf = e => toys.find(t => t.el.contains(e.target))
addEventListener('scroll', () => { scrolled = performance.now() }, { passive: true })
// You always win. Once you have used a toy it needs no showing, but a finger that only scrolls past doesn't count
addEventListener('pointerdown', e => { if (!e.isTrusted) return; now?.end(); const t = toyOf(e); if (t) t.done = true }, true)
addEventListener('pointercancel', e => { if (e.isTrusted) { const t = toyOf(e); if (t && e.pointerType === 'touch') { t.done = false; look() } } }, true)
addEventListener('keydown', e => { if (e.isTrusted) { now?.end(); const t = toyOf(e); if (t && e.key !== 'Tab') t.done = true } }, true)
addEventListener('pointermove', e => {
  if (!e.isTrusted || e.pointerType !== 'mouse') return
  const far = Math.hypot(e.clientX - (moved.x ?? e.clientX), e.clientY - (moved.y ?? e.clientY)) // Scrolling under a still mouse moves nothing
  if (far < 3 && moved.x !== undefined) return
  moved = { x: e.clientX, y: e.clientY, t: performance.now(), on: e.target, sum: performance.now() - moved.t < 400 ? (moved.sum ?? 0) + far : far }
  if (moved.sum > 40 && now?.toy.el.contains(e.target)) now.end()
}, { capture: true, passive: true })
