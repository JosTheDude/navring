// The Security page: what goes over the wire, permissions you can flip, and code you can take.
import './offline.js'
import { $, icon, finished, ticked } from './common.js'
import { still, spring } from './ring.js'

// One request there, one answer back
for (const wire of document.querySelectorAll('.wire')) {
  const { sent, back } = wire.dataset, [mac, line, far] = wire.children, b = $('.push', wire.parentElement), say = $('.told', wire.parentElement), bit = $('i', line)
  const trip = async (from, to, mark) => {
    bit.innerHTML = icon(mark); if (still()) return
    const w = line.clientWidth - bit.offsetWidth
    await bit.animate([{ translate: `${from * w}px 0`, scale: 0, easing: 'ease-out' }, { translate: `${(from + (to - from) * 0.12) * w}px 0`, scale: 1, offset: 0.16, easing: 'cubic-bezier(.5,0,.2,1)' }, { translate: `${(to - (to - from) * 0.12) * w}px 0`, scale: 1, offset: 0.84, easing: 'ease-in' }, { translate: `${to * w}px 0`, scale: 0 }], 900).finished
  }
  const bump = el => { if (!still()) el.animate({ scale: [1, 1.16, 1] }, spring(0.34, 0.6)) }
  b.onclick = async () => {
    b.disabled = true
    say.textContent = `We send: ${sent}`; await trip(0, 1, 'message-circle'); bump(far)
    await new Promise(r => setTimeout(r, still() ? 900 : 260))
    say.textContent = `We get back: ${back}`; await trip(1, 0, wire.dataset.mark); bump(mac)
    b.disabled = false; ticked(b); wire.dataset.mark === 'link' ? finished(icon('link'), 'Link copied', 'Only the file you picked went along') : finished(icon('lock'), 'That\'s all of it', 'None of your files went along')
  }
}

for (const b of document.querySelectorAll('.flick')) b.onclick = () => {
  const on = b.ariaChecked !== 'true', row = b.closest('.rows > div'), name = b.getAttribute('aria-label')
  b.ariaChecked = String(on); row.classList.toggle('allowed', on)
  $('.told', row).textContent = on ? b.dataset.on : b.dataset.off
  finished(icon(on ? 'lock-open' : 'lock'), on ? `${name} allowed` : `${name} taken back`, on ? 'Change your mind any time' : 'Navring keeps working')
}

const loot = $('.loot')
$('.push', loot).onclick = async e => {
  const b = e.currentTarget
  if (!still()) [...loot.querySelectorAll('pre span.l')].forEach((l, i) => l.animate([{ background: 'transparent' }, { background: 'color-mix(in srgb, var(--zest) 34%, transparent)', offset: 0.3 }, { background: 'transparent' }], { duration: 620, delay: i * 45 }))
  try { await navigator.clipboard.writeText($('pre', loot).textContent); ticked(b); finished(icon('code'), 'Stolen!', 'Enjoy, it\'s all yours') }
  catch { finished(icon('code'), 'Couldn\'t copy it', 'Feel free to grab it on GitHub', false) }
}
