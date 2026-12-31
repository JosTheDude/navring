// The photo's window is a padlock. A sketchy cloud wants the photo and never gets it. On the front page and the Security page.
import { $, icon, finished, ticked, pull, seen } from './common.js'
import { photo } from './art.js'
import { still, spring } from './ring.js'
import { hand } from './hand.js'

const pause = ms => new Promise(r => setTimeout(r, still() ? 0 : ms))
const el = $('#offline')
el.innerHTML = `<div class="menubar"><b>Finder</b><span>File</span><span>Edit</span><i></i><button class="wifi" aria-pressed="true" aria-label="Wi-Fi">${icon('wifi')}</button><time>9:41</time></div>
  <button class="cloud" aria-label="A sketchy cloud converter. Offer it the photo."><svg viewBox="0 0 150 92" aria-hidden="true"><path class="puff" d="M38 84a26 26 0 0 1-5-51.500a38 38 0 0 1 72-6a30 30 0 0 1 8 57.500z"/><g class="eyes"><g><circle cx="58" cy="52" r="10"/><circle class="dot" cx="58" cy="52" r="4.500"/></g><g><circle cx="90" cy="52" r="10"/><circle class="dot" cx="90" cy="52" r="4.500"/></g></g><g class="lids"><path d="M49 53q9 7 18 0M81 53q9 7 18 0"/></g><path class="brow" d="m47 37 17 5M101 37l-17 5"/></svg><span class="hums" role="status">Psst, upload it here</span></button>
  <div class="safe"><button class="shackle" aria-label="The lock. Try to open it."><svg viewBox="0 0 156 122" aria-hidden="true"><path class="rim" d="M24 130V64a54 54 0 0 1 108 0v40"/><path d="M24 130V64a54 54 0 0 1 108 0v40"/><path class="shine" d="M34 62a44 44 0 0 1 26-38"/></svg></button>
    <div class="job"><div class="win plain"><button class="pic" aria-label="Mountains.heic. Offer it to the cloud.">${photo}</button><div><b>Mountains.heic</b><small role="status">8.4 MB</small></div><button class="push">Compress</button></div><progress max="100" value="0" aria-hidden="true"></progress></div></div>
  <button class="pill" aria-pressed="false">${icon('wifi')}<span>Turn Wi-Fi off</span></button>`
const wifi = $('.wifi', el), pill = $('.pill', el), push = $('.push', el), say = $('small', el), meter = $('progress', el), pic = $('.pic', el), cloud = $('.cloud', el), hums = $('.hums', el), safe = $('.safe', el), shackle = $('.shackle', el)
let online = true, done = false, calm

/** What the cloud says. It goes back to its usual line by itself. */
const usual = () => online ? 'Psst, upload it here' : 'Zzz'
function hum(words, ms = 1800) { clearTimeout(calm); hums.textContent = words; if (words !== usual()) calm = setTimeout(() => { hums.textContent = usual() }, ms) }
const look = e => {
  const r = $('.eyes', cloud).getBoundingClientRect(), x = e.clientX - r.left - r.width / 2, y = e.clientY - r.top - r.height / 2, d = Math.hypot(x, y) || 1, k = Math.min(1, d / 60) * 5
  cloud.style.setProperty('--eye', `${(x / d * k).toFixed(1)}px ${(y / d * k).toFixed(1)}px`)
}
el.addEventListener('pointermove', look)

/** The lock falls shut, and the window under it feels it. */
const shut = () => { if (!safe.classList.contains('locked') && !still()) $('.job', el).animate({ translate: ['0 0', '0 5px', '0 0'] }, { duration: 260, delay: 90, easing: 'ease-out' }); safe.classList.add('locked') }
const rattle = () => { if (!still()) safe.animate({ rotate: ['0deg', '-1.8deg', '1.5deg', '-.8deg', '0deg'] }, { duration: 340, easing: 'ease-out' }) }
function refuse() {
  shut(); rattle(); hum(online ? 'Aww, come on' : 'Zzz... huh?')
  finished(icon('lock'), 'Nope!', 'It stays on your Mac')
}
shackle.onclick = () => { safe.classList.remove('locked'); hum(online ? 'Ooh, is it open?' : 'Zzz'); setTimeout(() => { shut(); rattle(); hum(online ? 'Aww, come on' : 'Zzz') }, still() ? 0 : 620) }
pull(pic, { far: 110, move: ({ d }) => { if (d > 12 && online) hum('Ooh, gimme!') }, drop: ({ d }) => { if (d > 40) refuse(); else hum(usual()) } })
// Without a drag, the photo has a go by itself and is pulled straight back
const offer = () => {
  if (!still()) { const a = pic.getBoundingClientRect(), b = cloud.getBoundingClientRect(), x = (b.left + b.width / 2 - a.left - a.width / 2) * 0.3, y = (b.top + b.height / 2 - a.top - a.height / 2) * 0.3; pic.animate([{ translate: '0 0', easing: 'cubic-bezier(.2,.74,.26,1)' }, { translate: `${x}px ${y}px`, offset: 0.36, easing: spring(0.42, 0.58).easing }, { translate: '0 0' }], 900) }
  hum('Ooh, gimme!'); setTimeout(refuse, still() ? 0 : 330)
}
pic.onclick = cloud.onclick = offer

const flip = () => {
  online = !online; el.classList.toggle('off', !online)
  for (const b of [wifi, pill]) $('.icon', b).outerHTML = icon(online ? 'wifi' : 'wifi-off')
  wifi.ariaPressed = String(online); pill.ariaPressed = String(!online); $('span', pill).textContent = online ? 'Turn Wi-Fi off' : 'Turn Wi-Fi on'; hum(usual())
}
wifi.onclick = pill.onclick = flip
push.onclick = async () => {
  if (done) { done = false; meter.value = 0; say.textContent = '8.4 MB'; push.textContent = 'Compress'; el.classList.remove('full'); return }
  push.disabled = true; shut(); el.classList.add('full'); say.textContent = 'Compressing on this Mac…'
  if (!still()) $('svg', pic).animate({ scale: [1, 0.78, 1] }, { duration: 820, easing: 'cubic-bezier(.5,0,.2,1)' })
  for (let v = 0; v <= 100; v += 4) { meter.value = v; await pause(24) }
  say.textContent = `2.1 MB, was 8.4 MB${online ? '' : '. No internet used'}`; push.disabled = false; push.textContent = 'Again'; done = true; ticked(push); hum(online ? 'Wait, how?' : 'Zzz')
  finished(photo, 'Compressed', online ? '2.1 MB, was 8.4 MB' : '2.1 MB, with Wi-Fi off')
}
seen(safe, () => setTimeout(shut, still() ? 0 : 420))
hand(el, async h => { await h.wait(1100); await h.drag(pic, cloud, 700); await h.wait(500) })
