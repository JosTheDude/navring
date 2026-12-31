// The About page: the three moves, a race between a list and a ring, and controls that answer the real keys.
import { $, icon, finished, delivered, pull } from './common.js'
import { Ring, still, spring } from './ring.js'
import { job } from './jobs.js'
import { photo } from './art.js'
import { hand, at, used } from './hand.js'

const pop = el => { if (!still()) el.animate({ scale: [1, 1.12, 1] }, spring(0.34, 0.6)) }

// Pick it up
for (const f of document.querySelectorAll('.pickup .file')) {
  const hi = () => finished($('.thumb', f).innerHTML, 'Got it', 'Now press Option')
  pull(f, { drop: hi }); f.onclick = () => { pop(f); hi() }
}

// Press Option. The ring already knows what you are holding, so every press shows another kind
const cap = $('.cap'), box = cap.parentElement, kinds = ['image', 'video', 'audio', 'pdf'], names = { image: 'a photo', video: 'a video', audio: 'a sound', pdf: 'a PDF' }, small = new Ring('image'), hint = $('.told', box)
const idle = hint.innerHTML
let turn = -1, shutting, down = false
$('.desk', box).append(small.el)
const open = () => {
  if (down) return
  down = true; clearTimeout(shutting); turn = (turn + 1) % kinds.length; const kind = kinds[turn]
  box.dataset.fruit = kind; small.show(kind); small.open(); cap.classList.add('down'); hint.textContent = `Holding ${names[kind]}`
}
const close = () => { if (!down) return; down = false; cap.classList.remove('down'); shutting = setTimeout(() => { small.close(); hint.innerHTML = idle }, 900) }
cap.addEventListener('pointerdown', open); addEventListener('pointerup', close); addEventListener('pointercancel', close); addEventListener('blur', close)
cap.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); open() } }); cap.addEventListener('keyup', close)
addEventListener('keydown', e => { const r = box.getBoundingClientRect(); if (e.key === 'Alt' && r.bottom > 0 && r.top < innerHeight) { used(box); open() } }); addEventListener('keyup', e => { if (e.key === 'Alt') close() })

// Let go
const land = $('.letgo'), ring = new Ring('image'), held = $('.file', land), file = { kind: 'image', name: 'Mountains.heic', to: 'Mountains.jpg', size: '8.4 MB', small: '2.1 MB' }
$('.desk', land).append(ring.el); ring.open()
const over = e => { const r = ring.el.getBoundingClientRect(); return ring.hit(e.clientX - r.left - r.width / 2, e.clientY - r.top - r.height / 2, r.width) }
const go = i => { ring.highlight(i); ring.choose(i); const { title, detail, art } = job(ring.slices[i], file, photo); delivered(ring, art, title, detail) }
pull(held, { move: (_, e) => { const i = over(e); if (i !== ring.current) ring.highlight(i) }, drop: (_, e) => { const i = over(e); if (i === null) ring.highlight(null); else go(i) } })
held.onclick = () => go(1)
const slice = e => ring.groups.indexOf(e.target.closest('.slice'))
ring.el.addEventListener('pointermove', e => { const i = slice(e); if (e.pointerType === 'mouse' && i >= 0 && i !== ring.current) ring.highlight(i) })
ring.el.addEventListener('pointerleave', () => ring.highlight(null))
ring.el.addEventListener('click', e => { const i = slice(e); if (i >= 0) go(i) })

// Press a real key and its row lights up
const does = { Alt: 0, Meta: 1, ArrowUp: 4, Backspace: 4, Escape: 5 }, controls = [...document.querySelectorAll('.answers > div')]
let lit
addEventListener('keydown', e => {
  const row = controls[does[e.key]], r = row?.getBoundingClientRect()
  if (!row || e.repeat || r.bottom < 0 || r.top > innerHeight) return
  clearTimeout(lit); for (const c of controls) c.classList.toggle('here', c === row); lit = setTimeout(() => row.classList.remove('here'), 1400)
})

// Shown in order: pick it up, press, let go
const pickup = $('.pickup'), one = pickup.querySelectorAll('.file')[2]
hand(pickup, async h => { await h.drag($('.thumb', one), at(pickup, 0.62, 0.34), 620) })
hand(box, async h => { await h.go(at(cap, 0.6, 0.6)); h.down(); await h.wait(1500); h.up() })
hand(land, async h => {
  const [w, r] = [$('.thumb', held), ring.el]
  await h.drag(w, at(r, 0.73, 0.27), 900); await h.wait(700)
})
