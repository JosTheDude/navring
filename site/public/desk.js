import { Ring, spring, still } from './ring.js'
import { icons } from './icons.js'

export const results = {
  Convert: f => ['Converted', `${f.to} is ready`],
  Compress: f => ['Compressed', `${f.small}, was ${f.size}`],
  Background: () => ['Background removed', 'Saved as a new file'],
  'Share Safely': () => ['Safe to share', '2 faces and 1 email hidden'],
  Join: () => ['Joined', 'Saved as a new file'],
  Merge: () => ['Merged', 'Saved as a new file'],
}

/** A desk of files that open the ring when dragged, like in the app. */
export class Desk {
  /** `tell` hears what happens: lift, open, pick, done, rest. */
  constructor(root, tell = () => {}, kind = 'image') {
    this.root = root
    this.tell = tell
    this.ring = new Ring(kind)
    // Tells a screen reader which tool the arrow keys are on
    this.said = Object.assign(document.createElement('span'), { className: 'said', role: 'status' })
    root.append(this.ring.el, this.said)
    this.turn = 0 // Goes up when anything new starts, so an earlier drop doesn't tidy up over it
    this.files = [...root.querySelectorAll('.file')]
    this.files.forEach(f => this.bind(f))
  }

  bind(file) {
    file.addEventListener('pointerdown', e => {
      if (e.button) return
      e.preventDefault()
      file.focus({ preventScroll: true })
      const resting = this.stay && this.intro && this.held === file && this.at ? this.ring.current : null // Shown over a slice, waiting for you
      file.classList.add('touched') // The keyboard outline is only for the keyboard
      if (!this.stay) this.reset()
      else { this.cancel?.(); this.turn++; this.intro = 0; this.keyFile = null; if (this.held) this.home(this.held) }
      file.setPointerCapture(e.pointerId)
      const start = { x: e.clientX, y: e.clientY }
      let last = e, timer
      const open = () => { clearTimeout(timer); if (!this.at || this.stay) this.openRing(file, last.clientX, last.clientY) }
      const key = k => { if (k.key === 'Alt') { k.preventDefault(); open() } else if (k.key === 'Escape') cancel() }
      const move = m => {
        last = m
        const { scale } = this.local(0, 0), x = (m.clientX - start.x) / scale, y = (m.clientY - start.y) / scale
        if (!this.held && Math.hypot(x, y) > 5) {
          this.held = file
          file.classList.add('held')
          this.tell('lift', file)
          // A phone has no Option key, and most people won't know to press it yet
          if (m.altKey || this.meet) open(); else timer = setTimeout(open, 420)
        }
        if (this.held) file.style.translate = `${x}px ${y}px`
        if (this.at) this.point(m.clientX, m.clientY)
      }
      const stop = () => {
        this.cancel = null
        clearTimeout(timer)
        file.removeEventListener('pointermove', move); file.removeEventListener('pointerup', up); file.removeEventListener('pointercancel', cancel)
        removeEventListener('keydown', key)
      }
      const cancel = () => { stop(); this.home(file); this.closeRing(); this.tell('rest') }
      const up = () => { stop(); if (this.held && this.at && this.ring.current !== null) this.drop(file); else if (this.held) cancel(); else if (resting !== null) { this.ring.highlight(resting); this.drop(file) } else if (this.stay) this.tell('rest') }
      this.cancel = cancel
      file.addEventListener('pointermove', move); file.addEventListener('pointerup', up); file.addEventListener('pointercancel', cancel)
      addEventListener('keydown', key)
    })
    // The same thing without a pointer: Return opens the ring, the arrows choose
    file.addEventListener('keydown', e => {
      const here = this.keyFile === file
      file.classList.remove('touched')
      if (e.key === 'Enter' || e.key === ' ') {
        e.preventDefault()
        if (here) return this.drop(file)
        this.reset()
        this.keyFile = file
        this.tell('lift', file)
        const r = this.ring.el.parentElement.getBoundingClientRect()
        this.openRing(file, r.left + r.width / 2, r.top + r.height / 2)
        this.choose(0)
      } else if (here && /^Arrow/.test(e.key)) {
        e.preventDefault()
        const n = this.ring.slices.length
        this.choose((this.ring.current + (/Right|Down/.test(e.key) ? 1 : n - 1)) % n)
      } else if (here && e.key === 'Escape') { this.reset(); this.tell('rest') }
    })
    file.addEventListener('blur', () => { file.classList.remove('touched'); if (this.keyFile === file) { this.reset(); this.tell('rest') } })
  }

  /** A point on the page as a point on the desk, which may be scaled down. */
  local(x, y) {
    const box = this.root.getBoundingClientRect(), scale = box.width / this.root.offsetWidth
    return { x: (x - box.left) / scale, y: (y - box.top) / scale, scale }
  }

  get size() { return parseFloat(getComputedStyle(this.ring.el).width) }

  openRing(file, clientX, clientY) {
    const spot = this.meet?.() ?? { x: clientX, y: clientY }, { x, y } = this.local(spot.x, spot.y), size = this.size, box = { width: this.root.offsetWidth, height: this.root.offsetHeight }
    const inside = (v, max) => Math.max(Math.min(size / 2, max / 2), Math.min(max - Math.min(size / 2, max / 2), v))
    this.at = { x: inside(x, box.width), y: inside(y, box.height), size }
    this.ring.show(file.dataset.kind)
    this.ring.el.style.left = `${this.at.x}px`
    this.ring.el.style.top = `${this.at.y}px`
    if (!this.ring.el.classList.contains('open')) this.ring.open()
    this.root.classList.add('ringing')
    this.tell('open', file)
    this.point(clientX, clientY)
  }

  point(clientX, clientY) {
    const { x, y } = this.local(clientX, clientY)
    const i = this.ring.hit(x - this.at.x, y - this.at.y, this.at.size)
    if (i !== this.ring.current) this.choose(i)
  }

  choose(i) {
    const from = this.ring.current
    this.ring.highlight(i)
    if (this.keyFile) this.said.textContent = `${this.ring.slices[i][0]}, ${i + 1} of ${this.ring.slices.length}`
    this.tell('pick', i, from)
  }

  closeRing(really) {
    if (!this.at) return
    if (this.stay && !really) return this.ring.highlight(null)
    this.at = null
    this.root.classList.remove('ringing')
    this.ring.close()
  }

  drop(file) {
    const i = this.ring.current, name = this.ring.slices[i][0], turn = ++this.turn
    this.keyFile = null
    this.ring.choose(i)
    const gone = file.animate({ scale: [1, 0.4], opacity: [1, 0] }, { duration: 160, easing: 'ease-in' })
    gone.finished.then(() => { if (this.turn === turn) this.home(file, true) }).catch(() => {})
    setTimeout(() => { if (this.turn === turn) this.closeRing() }, 170)
    const known = results[name]
    this.tell('done', file, i, ...(known ? known(file.dataset) : [name, 'Opens a window in the app']), !!known)
  }

  home(file, appear) {
    const from = file.style.translate || '0 0'
    file.style.translate = ''
    file.classList.remove('held', 'shown')
    this.held = null
    if (appear || still()) file.animate({ opacity: [0, 1] }, 200)
    else file.animate({ translate: [from, '0 0'] }, spring(0.34, 0.86))
  }

  reset(really) {
    this.turn++
    this.cancel?.() // Lets go of a drag, listeners included
    this.keyFile = null
    this.intro = 0
    if (this.held) this.home(this.held)
    this.closeRing(really)
  }

  /** Shows the ring for a kind of file, with that file held over one slice. With `drop` it lets go once, else it stays like that until someone takes over. */
  async play({ file, kind, x, y, pick, drop }) {
    this.turn++
    const run = this.intro = Symbol(), wait = ms => new Promise(r => setTimeout(r, still() ? 0 : ms))
    this.keyFile = null
    if (this.held && this.held !== file) this.home(this.held)
    const open = !!this.at, size = this.size
    if (file) {
      const a = (pick * 45 - 90) * Math.PI / 180, reach = size * 0.46, from = this.held ? file.style.translate : '0 0'
      const to = `${x + reach * Math.cos(a) - file.offsetLeft - file.offsetWidth / 2}px ${y + reach * Math.sin(a) - file.offsetTop - 36}px`
      this.held = file
      file.classList.add('held', 'shown')
      file.style.translate = to
      if (!still()) file.animate({ translate: [from, to] }, { duration: 620, easing: 'cubic-bezier(.5,0,.12,1)' })
    }
    if (open) this.ring.highlight(null)
    await wait(open ? 60 : 380)
    if (this.intro !== run) return
    this.at = { x, y, size }
    this.ring.el.style.left = `${x}px`
    this.ring.el.style.top = `${y}px`
    const fresh = this.ring.kind !== kind
    this.ring.show(kind)
    if (!open) this.ring.open()
    else if (fresh) this.ring.fade()
    this.root.classList.add('ringing')
    await wait(open ? 480 : 260)
    if (this.intro !== run) return
    this.choose(pick)
    if (!drop || still()) return
    await wait(900)
    if (this.intro === run) this.drop(file)
  }
}
