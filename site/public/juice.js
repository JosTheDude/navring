// The end of every page: the name, half sunk in juice. The level follows the scroll, and the surface moves when you do.
import { still } from './ring.js'
import { blend, dark } from './fruit.js'

const canvas = document.querySelector('.juice'), CELL = 3, kinds = ['image', 'video', 'audio', 'pdf', 'quick']
const two = (x, y) => (x / 2 + y * y * 0.75) % 1
const bayer = Array.from({ length: 64 }, (_, i) => { const x = i % 8, y = i >> 3; return two(x >> 2, y >> 2) / 16 + two(x >> 1 & 1, y >> 1 & 1) / 4 + two(x & 1, y & 1) + 1 / 128 })
const bytes = colors => colors.map(c => c.map(v => Math.round(v * 255)))
const PLUM = [42, 15, 51], CREAM = [255, 241, 220], page = () => dark() ? [29, 12, 36] : [255, 255, 255]

if (canvas) {
  const pen = canvas.getContext('2d'), sheet = () => document.createElement('canvas').getContext('2d'), back = sheet(), ink = sheet(), name = sheet()
  let wide, high, cols, rows, scale, size, up, speed, next, last, kind = 0, from = 0, turn = 1, full = 0, seen = false

  function fit() {
    if (!canvas.clientWidth) return
    scale = Math.min(2, devicePixelRatio); wide = canvas.clientWidth
    size = Math.min(wide - 48, 1400) / 3.52; high = Math.round(size * 0.68 + 56)
    canvas.style.height = `${high}px`
    for (const c of [canvas, name.canvas]) { c.width = Math.round(wide * scale); c.height = Math.round(high * scale) }
    cols = Math.ceil(wide / CELL); rows = Math.ceil(high / CELL)
    for (const c of [back.canvas, ink.canvas]) { c.width = cols; c.height = rows }
    up = new Float32Array(cols); speed = new Float32Array(cols)
    level(); draw()
  }
  // How much of the end you can see is how full it is
  const level = () => { const r = canvas.getBoundingClientRect(); full = still() ? 1 : Math.max(0, Math.min(1, (innerHeight - r.top) / r.height)); seen = r.top < innerHeight && r.bottom > 0 }

  function wave() {
    let most = 0
    for (let i = 0; i < cols; i++) speed[i] = (speed[i] + 0.24 * ((up[i - 1] ?? up[i]) + (up[i + 1] ?? up[i]) - 2 * up[i]) - 0.0016 * up[i]) * 0.984
    for (let i = 0; i < cols; i++) { up[i] += speed[i]; most = Math.max(most, Math.abs(up[i]), Math.abs(speed[i]) * 8) }
    return most > 0.15
  }

  function paint(now) {
    next = null
    const ms = Math.min(32, now - (last ?? now - 16)); last = now
    let moving = false
    for (let n = Math.round(ms / 4); n > 0; n--) moving = wave()
    if (turn < 1) { turn = Math.min(1, turn + ms / 420); moving = true }
    const [day, rind, flesh, night] = bytes(blend(kinds[from], kinds[kind], turn)), wall = dark() ? night : day, empty = page(), letters = dark() ? CREAM : PLUM, one = back.createImageData(cols, rows), other = ink.createImageData(cols, rows)
    const put = (data, at, c) => { data[at] = c[0]; data[at + 1] = c[1]; data[at + 2] = c[2]; data[at + 3] = 255 }
    const top = rows * (1.02 - 0.72 * full), band = rows * 0.42
    for (let x = 0; x < cols; x++) for (let y = 0; y < rows; y++) {
      const deep = (y - top + up[x]) / band, grid = bayer[(y & 7) << 3 | x & 7], at = (y * cols + x) * 4
      put(one.data, at, deep < 1 ? deep > grid ? wall : empty : (deep - 1) * 1.1 > grid ? flesh : wall)
      put(other.data, at, deep * 0.9 > grid ? rind : letters)
    }
    back.putImageData(one, 0, 0); ink.putImageData(other, 0, 0)
    // The squares stay sharp, and so do the edges of the letters
    name.globalCompositeOperation = 'source-over'; name.imageSmoothingEnabled = pen.imageSmoothingEnabled = false
    name.setTransform(scale, 0, 0, scale, 0, 0); name.clearRect(0, 0, wide, high); name.drawImage(ink.canvas, 0, 0, cols * CELL, rows * CELL)
    name.globalCompositeOperation = 'destination-in'; name.textAlign = 'center'
    name.font = `700 ${size}px -apple-system, BlinkMacSystemFont, "SF Pro Display", system-ui, sans-serif`; name.letterSpacing = `${size * -0.012}px`
    name.fillText('Navring', wide / 2, 40 + size * 0.73, wide - 32)
    pen.setTransform(scale, 0, 0, scale, 0, 0); pen.drawImage(back.canvas, 0, 0, cols * CELL, rows * CELL)
    pen.setTransform(1, 0, 0, 1, 0, 0); pen.drawImage(name.canvas, 0, 0)
    if (moving && seen) draw(); else last = null
  }
  const draw = () => { next ??= requestAnimationFrame(paint) }
  const push = (x, force, reach) => { if (still()) return; const mid = x / CELL; for (let i = Math.max(0, Math.floor(mid - reach * 3)); i < Math.min(cols, mid + reach * 3); i++) speed[i] += force * Math.exp(-(((i - mid) / reach) ** 2)); draw() }

  let was
  canvas.addEventListener('pointermove', e => { if (was !== undefined) push(e.offsetX, Math.min(1.1, Math.abs(e.offsetX - was) * 0.035), 13); was = e.offsetX })
  canvas.addEventListener('pointerleave', () => { was = undefined })
  canvas.addEventListener('click', e => { from = kind; kind = (kind + 1) % kinds.length; turn = still() ? 1 : 0; push(e.offsetX, -3.4, 16); draw() })
  addEventListener('theme', () => paint(performance.now()))
  addEventListener('scroll', () => { const before = full; level(); if (seen && full !== before) draw() }, { passive: true })
  new ResizeObserver(() => { if (canvas.clientWidth !== wide) fit() }).observe(canvas)
  fit()
}
