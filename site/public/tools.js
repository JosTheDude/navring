// The Tools page: one ring that follows the list. Point at a tool to see its slice, press a slice to find its tool.
import { $, aim, squeeze, touchable, icon, delivered, finished } from './common.js'
import { Fruit, blend } from './fruit.js'
import { Ring, rings, still } from './ring.js'
import { job } from './jobs.js'
import { fileButtons, others } from './art.js'
import { hand } from './hand.js'

rings.file = ['Files', [['Convert', 'refresh-cw'], ['Uninstall', 'trash-2'], ['Float', 'layers'], ['AirDrop', 'wifi'], ['Move to', 'folder'], ['Copy to', 'copy'], ['Terminal', 'terminal'], ['More', 'circle-ellipsis']]]

const el = $('.map .wall'), desk = $('.desk', el), bar = $('.stops', el), stops = [...bar.children], kinds = [...document.querySelectorAll('.kind')]
const beside = matchMedia('(min-width: 1001px)') // The ring stays next to the list. Otherwise it is above it
const fruit = new Fruit($('canvas', el), { colors: blend('image', 'image', 0) }), ring = new Ring('image'), spot = {}
desk.append(ring.el); ring.open(); touchable(fruit, desk, true)

function show(kind) {
  if (kind === ring.kind) return
  const juice = kind === 'file' ? 'audio' : kind
  document.documentElement.dataset.fruit = el.dataset.fruit = juice; fruit.look.colors = blend(juice, juice, 0)
  ring.show(kind); ring.fade(); mark(); light(null)
}
function mark() {
  for (const b of stops) { b.ariaCurrent = String(b.dataset.kind === ring.kind); if (b.ariaCurrent === 'true') { bar.style.setProperty('--at', `${b.offsetLeft}px`); bar.style.setProperty('--wide', `${b.offsetWidth}px`) } }
}
const light = i => { ring.highlight(i); aim(fruit, ring.el, i, ring.slices.length) }
const sliceOf = li => { const i = ring.slices.findIndex(([name]) => name === li.dataset.slice); return i < 0 ? ring.slices.length - 1 : i }

// The list leads
const list = kinds[0].parentElement, point = e => { const li = e.target.closest('li'); if (li) { show(li.closest('.kind').dataset.kind); light(sliceOf(li)) } }
list.addEventListener('pointerover', e => { if (e.pointerType === 'mouse') point(e) })
list.addEventListener('pointerleave', () => light(null))
list.addEventListener('focusin', point); list.addEventListener('focusout', () => light(null))
const follow = () => { if (beside.matches) show((kinds.findLast(k => k.getBoundingClientRect().top < innerHeight * 0.45) ?? kinds[0]).dataset.kind) }
addEventListener('scroll', follow, { passive: true })
for (const b of stops) b.onclick = () => beside.matches ? kinds.find(k => k.dataset.kind === b.dataset.kind).scrollIntoView({ block: 'start' }) : show(b.dataset.kind)

// And so does the ring
const slice = e => ring.groups.indexOf(e.target.closest('.slice'))
ring.el.addEventListener('pointermove', e => { const i = slice(e); if (e.pointerType === 'mouse' && i >= 0 && i !== ring.current) light(i) })
ring.el.addEventListener('pointerleave', () => light(null))
let lit, timer
ring.el.addEventListener('click', e => {
  const i = slice(e); if (i < 0) return
  const rows = [...document.querySelectorAll(`.kind[data-kind=${ring.kind}] li`)], name = ring.slices[i][0], last = i === ring.slices.length - 1
  // File tools are listed under Files, and Copy to shares a row with Move to
  const row = rows.find(r => r.dataset.slice === name) ?? (name === 'File tools' ? $('[data-kind=file] li') : name === 'Copy to' ? rows.find(r => r.dataset.slice === 'Move to') : last ? rows.find(r => !r.dataset.slice) : null) ?? rows.at(-1)
  light(i); ring.choose(i); squeeze(desk, spot, i, ring.slices.length); fruit.push(i, ring.slices.length)
  clearTimeout(timer); lit?.classList.remove('here'); lit = row; row.classList.add('here'); timer = setTimeout(() => row.classList.remove('here'), 2200)
  row.scrollIntoView({ block: 'center', behavior: still() ? 'auto' : 'smooth' })
})

// Pressing a tool in the list does it, on the ring beside it
const samples = Object.fromEntries([...new DOMParser().parseFromString(fileButtons, 'text/html').querySelectorAll('.file')].map(f => [f.dataset.kind, [f.dataset, $('.thumb', f).innerHTML]]))
samples.file = [{ kind: 'pdf', name: 'Notes.rtf', to: 'Notes.pdf', size: '1.2 MB', small: '400 KB' }, others.shot]
list.addEventListener('click', e => {
  const b = e.target.closest('li button'); if (!b) return
  const li = b.closest('li'), kind = li.closest('.kind').dataset.kind, [file, art] = samples[kind] ?? []
  if (li.dataset.does === 'Dark Mode') $('.lamp').click()
  show(kind); const i = sliceOf(li), mark = li.dataset.mark
  const { title, detail, art: made } = li.dataset.says ? { title: li.dataset.says.split('|')[0], detail: li.dataset.says.split('|')[1] } : job([li.dataset.does, mark], file, art)
  light(i); ring.choose(i); squeeze(desk, spot, i, ring.slices.length); fruit.push(i, ring.slices.length)
  const r = el.getBoundingClientRect(), near = r.bottom > 60 && r.top < innerHeight - 60 // On a phone the ring may be out of sight
  if (near) delivered(ring, made ?? icon(mark), title, detail); else finished(made ?? icon(mark), title, detail)
})

const place = () => {
  const w = el.clientWidth, h = el.clientHeight, size = Math.min(400, w - 28, h - 84)
  desk.style.setProperty('--ring', `${size}px`); desk.classList.toggle('tight', size < 300)
  Object.assign(spot, { x: w / 2, y: (h - 52) / 2, size }); ring.el.style.left = `${spot.x}px`; ring.el.style.top = `${spot.y}px`
  Object.assign(fruit.look, { x: spot.x, y: spot.y + size * 0.05, radius: size * 0.62, shade: size / 2, cell: w < 480 ? 1.5 : 2 }); fruit.draw(); mark()
}
new ResizeObserver(place).observe(el); place(); light(null); follow()
hand(el, async h => {
  for (const i of [0, 1, 2, 3]) { await h.go(() => { const r = el.getBoundingClientRect(), a = (i * 45 - 90) * Math.PI / 180; return [r.left + spot.x + spot.size * 0.33 * Math.cos(a), r.top + spot.y + spot.size * 0.33 * Math.sin(a)] }, i ? 420 : 620); await h.wait(180) }
}, true)
