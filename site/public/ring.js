import { icons } from './icons.js'

// The slices the app shows for each kind of file.
export const rings = {
  image: ['Images', [['Convert', 'refresh-cw'], ['Compress', 'minimize-2'], ['Background', 'user-square'], ['Crop', 'crop'], ['Annotate', 'pen-tool'], ['Share Safely', 'eye-off'], ['File tools', 'folder'], ['More', 'circle-ellipsis']]],
  video: ['Video', [['Convert', 'refresh-cw'], ['Compress', 'minimize-2'], ['Trim', 'scissors'], ['Speed', 'gauge'], ['Crop', 'crop'], ['Split', 'columns-2'], ['File tools', 'folder'], ['More', 'circle-ellipsis']]],
  audio: ['Audio', [['Convert', 'refresh-cw'], ['Compress', 'minimize-2'], ['Trim', 'scissors'], ['Speed', 'gauge'], ['Split', 'columns-2'], ['Join', 'link'], ['File tools', 'folder'], ['More', 'circle-ellipsis']]],
  pdf: ['PDF', [['Convert', 'refresh-cw'], ['Merge', 'layers'], ['Split', 'columns-2'], ['Organize', 'layout-grid'], ['Sign', 'signature'], ['Compress', 'minimize-2'], ['File tools', 'folder'], ['More', 'circle-ellipsis']]],
  quick: ['Navring', [['Clipboard', 'clipboard'], ['Screenshot', 'scan'], ['Focus', 'eye'], ['Keep Awake', 'coffee'], ['Mission Control', 'app-window'], ['Dark Mode', 'moon'], ['Music', 'music'], ['Utilities', 'circle-ellipsis']]],
  get: ['Navring', [['Download', 'download'], ['Homebrew', 'terminal'], ['Source code', 'code'], ['Releases', 'history']]],
}

export const still = () => matchMedia('(prefers-reduced-motion: reduce)').matches

/** SwiftUI's spring(response:dampingFraction:) as a CSS easing, so the page moves the way the app does. */
export function spring(response, damping) {
  const w = 2 * Math.PI / response, d = w * Math.sqrt(1 - damping * damping), length = Math.min(1.2, 6 / (damping * w))
  const points = Array.from({ length: 41 }, (_, i) => {
    const t = i / 40 * length
    return (1 - Math.exp(-damping * w * t) * (Math.cos(d * t) + damping * w / d * Math.sin(d * t))).toFixed(4)
  })
  points[40] = 1
  return { duration: length * 1000, easing: `linear(${points})` }
}

export const OUTER = 216, INNER = 82, HUB = 69, GAP = 4.5
const at = (r, a) => `${(r * Math.cos(a)).toFixed(2)} ${(r * Math.sin(a)).toFixed(2)}`

// The gap between two slices has the same width all the way out.
export function wedge(i, n) {
  const mid = -Math.PI / 2 + i * 2 * Math.PI / n, half = Math.PI / n
  const o = half - Math.asin(GAP / OUTER), k = half - Math.asin(GAP / INNER)
  return `M${at(INNER, mid - k)}L${at(OUTER, mid - o)}A${OUTER} ${OUTER} 0 0 1 ${at(OUTER, mid + o)}L${at(INNER, mid + k)}A${INNER} ${INNER} 0 0 0 ${at(INNER, mid - k)}Z`
}

export class Ring {
  constructor(kind) {
    this.el = document.createElementNS('http://www.w3.org/2000/svg', 'svg')
    this.el.setAttribute('viewBox', '-226 -226 452 452')
    this.el.setAttribute('class', 'ring')
    this.el.setAttribute('aria-hidden', 'true')
    this.show(kind)
  }

  show(kind) {
    this.clear()
    if (kind === this.kind) return
    this.kind = kind
    const [title, slices] = rings[kind]
    this.title = title
    this.slices = slices
    // The floor fills the gaps, so crossing one never counts as leaving
    this.el.innerHTML = `<circle class="floor" r="${OUTER}"/>` + slices.map(([name, icon], i) => {
      const a = -Math.PI / 2 + i * 2 * Math.PI / slices.length, x = 150 * Math.cos(a), y = 150 * Math.sin(a)
      return `<g class="slice"><path d="${wedge(i, slices.length)}"/><g class="what" transform="translate(${x} ${y})">
        <g class="mark"><svg x="-13" y="-25" width="26" height="26" viewBox="0 0 24 24" class="icon">${icons[icon]}</svg></g><text y="21">${name}</text></g></g>`
    }).join('') + `<circle class="hub" r="${HUB}"/><text class="title" y="6">${title}</text>${kind.includes('/') ? '<path class="back" d="m4-45-7 7 7 7"/>' : ''}`
    this.groups = [...this.el.querySelectorAll('.slice')]
    this.label = this.el.querySelector('.title')
    this.highlight(null)
  }

  highlight(i) {
    if (i !== null && i !== this.about) this.clear() // Pointing at something else is more interesting than the last result
    this.current = i
    this.groups.forEach((g, n) => g.classList.toggle('on', n === i))
    if (!this.telling) this.name()
    this.el.classList.toggle('lit', i !== null)
  }

  name() {
    this.label.textContent = this.current === null ? this.title : this.slices[this.current][0]
    this.label.style.fontSize = this.label.textContent.length > 13 ? '15px' : ''
  }

  /** The middle says how it went, right where you pressed. With `sub` it is a second line, without it a tick. */
  finish(title, sub) {
    this.clear(); this.about = this.current
    const end = (what, delay, duration) => this.el.querySelector(what).animate({ strokeDashoffset: [1, 0] }, { duration: still() ? 0 : duration, delay: still() ? 0 : delay, easing: 'cubic-bezier(.4,0,.2,1)', fill: 'both' })
    const word = () => { this.label.textContent = title.length > 10 && !sub ? 'Done' : title; this.label.style.fontSize = title.length > 13 && sub ? '15px' : ''; this.el.classList.add(sub ? 'told' : 'ticked-off') }
    this.el.insertAdjacentHTML('beforeend', sub ? `<text class="sub" y="20">${sub}</text>` : `<g class="yes-in"><circle r="${HUB - 1}" pathLength="1"/><path d="m-15 -14 10 10L16 -25" pathLength="1"/></g>`)
    if (sub) word()
    else { end('.yes-in circle', 0, 400); end('.yes-in path', 380, 220) }
    this.telling = [setTimeout(word, sub || still() ? 0 : 380), setTimeout(() => this.clear(), 2000)]
  }

  clear() {
    if (!this.telling) return
    this.telling.forEach(clearTimeout); this.telling = null
    this.el.classList.remove('told', 'ticked-off'); this.el.querySelector('.yes-in, .sub')?.remove()
    this.name()
  }

  /** Which slice is at a point measured from the middle, as a part of the ring's size. The middle and outside are none. */
  hit(x, y, size) {
    const r = Math.hypot(x, y) * 452 / size
    if (r < HUB || r > OUTER * 1.25) return null
    const n = this.slices.length
    return (Math.round((Math.atan2(y, x) + Math.PI / 2) / (2 * Math.PI / n)) + n) % n
  }

  open() {
    this.el.classList.add('open')
    if (still()) return this.el.animate({ opacity: [0, 1] }, 150)
    this.el.animate({ opacity: [0, 1] }, { duration: 120, easing: 'ease-out' })
    return this.el.animate({ scale: [0.82, 1] }, spring(0.32, 0.76))
  }

  /** New slices fade in where they are. */
  fade() { this.groups.forEach(g => g.animate({ opacity: [0, 1] }, { duration: 220, easing: 'ease-out' })) }

  close() {
    this.el.classList.remove('open')
    const end = this.el.animate({ opacity: [1, 0], scale: [1, still() ? 1 : 0.92] }, { duration: 130, easing: 'ease-out' })
    return end.finished.catch(() => {})
  }

  /** The chosen slice springs outward for a moment. */
  choose(i) {
    if (still()) return
    const a = -Math.PI / 2 + i * 2 * Math.PI / this.slices.length
    const out = `translate(${12 * Math.cos(a)}px, ${12 * Math.sin(a)}px)`
    this.groups[i].animate({ transform: ['none', out, 'none'] }, { duration: 260, easing: 'cubic-bezier(.2,.74,.26,1)' })
  }
}
