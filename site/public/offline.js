// Compressing a picture with the Wi-Fi off. On the front page and the Security page.
import { $, icon, finished, ticked } from './common.js'
import { photo } from './art.js'
import { still } from './ring.js'

const pause = ms => new Promise(r => setTimeout(r, still() ? 0 : ms))
const el = $('#offline')
el.innerHTML = `<div class="menubar"><b>Finder</b><span>File</span><span>Edit</span><i></i><button class="wifi" aria-pressed="true" aria-label="Wi-Fi">${icon('wifi')}</button><time>9:41</time></div>
  <div class="job"><div class="win plain"><span class="pic">${photo}</span><div><b>Mountains.heic</b><small role="status">8.4 MB</small></div><button class="push">Compress</button></div><progress max="100" value="0" aria-hidden="true"></progress></div>
  <button class="pill" aria-pressed="false">${icon('wifi')}<span>Turn Wi-Fi off</span></button>`
const wifi = $('.wifi', el), pill = $('.pill', el), push = $('.push', el), say = $('small', el), meter = $('progress', el)
let online = true, done = false
const flip = () => { online = !online; for (const b of [wifi, pill]) $('.icon', b).outerHTML = icon(online ? 'wifi' : 'wifi-off'); wifi.ariaPressed = String(online); pill.ariaPressed = String(!online); $('span', pill).textContent = online ? 'Turn Wi-Fi off' : 'Turn Wi-Fi on' }
wifi.onclick = pill.onclick = flip
push.onclick = async () => {
  if (done) { done = false; meter.value = 0; say.textContent = '8.4 MB'; push.textContent = 'Compress'; return }
  push.disabled = true; say.textContent = 'Compressing on this Mac…'
  for (let v = 0; v <= 100; v += 4) { meter.value = v; await pause(24) }
  say.textContent = `2.1 MB, was 8.4 MB${online ? '' : '. No internet used'}`; push.disabled = false; push.textContent = 'Again'; done = true; ticked(push)
  finished(photo, 'Compressed', online ? '2.1 MB, was 8.4 MB' : '2.1 MB, with Wi-Fi off')
}
