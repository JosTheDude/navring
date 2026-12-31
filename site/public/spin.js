// The FAQ: spin the lemon and it picks a question for you.
import { $, touchable } from './common.js'
import { Fruit, blend } from './fruit.js'
import { still, spring } from './ring.js'
import { hand } from './hand.js'

const el = $('.wheel'), desk = $('.desk', el), hub = $('.hubcap', el), card = $('.answer', el), [q, a] = card.children
const fruit = new Fruit($('canvas', el), { colors: blend('pdf', 'pdf', 0), tilt: 0.5 }), all = [...document.querySelectorAll('.faq details')]
let last = -1, busy = false, run = 0
const pick = () => { let i; do i = Math.floor(Math.random() * all.length); while (i === last); return last = i }
const land = i => {
  q.textContent = $('summary', all[i]).textContent; a.innerHTML = $('p', all[i]).innerHTML
  for (const b of a.querySelectorAll('.copy')) b.replaceWith(...b.childNodes)
  card.classList.remove('waits'); if (!still()) card.animate({ scale: [0.94, 1], opacity: [0.4, 1] }, spring(0.36, 0.7))
}
hub.onclick = () => {
  if (busy) return
  const i = pick()
  if (still()) return land(i)
  busy = true; card.classList.add('waits'); a.textContent = ''
  const from = fruit.look.turn, by = 900 + Math.random() * 360, time = 1700, mine = ++run; let shown = -1, start
  requestAnimationFrame(function step(now) {
    start ??= now; const t = Math.min(1, (now - start) / time), k = 1 - (1 - t) ** 3
    if (mine !== run) return
    fruit.look.turn = from + by * k; fruit.draw()
    const n = Math.floor(by * k / 45); if (n !== shown && t < 1) { shown = n; q.textContent = $('summary', all[(i + 1 + n) % all.length]).textContent }
    if (t < 1) return requestAnimationFrame(step)
    busy = false; land(i); fruit.push(Math.random() * 8)
  })
}
// Spun by hand works too
touchable(fruit, desk, true, () => { if (!busy) land(pick()) })
const place = () => {
  const w = el.clientWidth, h = el.clientHeight, wide = w > 760, radius = wide ? Math.min(h * 0.4, w * 0.21) : Math.min(130, w * 0.36)
  Object.assign(fruit.look, { x: wide ? w * 0.27 : w / 2, y: wide ? h / 2 : radius + 34, radius, cell: wide ? 2 : 1.5 })
  desk.style.setProperty('--x', `${fruit.look.x}px`); desk.style.setProperty('--y', `${fruit.look.y}px`); fruit.draw()
}
new ResizeObserver(place).observe(el); place()
hand(desk, h => h.spin(fruit.look))
