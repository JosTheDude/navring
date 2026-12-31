// The small working pieces further down the page. Each one does what the app does, with pretend files.
import { $, icon, finished, ticked, got, touchable, copyBrew, css, squeeze, holding, aim, delivered, pull, seen, effect } from './common.js'
import { release } from './stage.js'
import { Fruit, blend } from './fruit.js'
import { photo, video, pdf, arts, fileButtons } from './art.js'
import { Ring, rings, wedge, spring, still } from './ring.js'
import { Desk } from './desk.js'
import { job } from './jobs.js'
import { edit, editors } from './editor.js'
import { hand, at as part } from './hand.js'
import './offline.js'

const all = (s, el = document) => [...el.querySelectorAll(s)]
const fill = (id, html) => { const el = $('#' + id); el.innerHTML = html; return el }
/** Runs once, when most of the piece is on screen. */
const once = (el, run) => new IntersectionObserver((seen, o) => { if (seen[0].isIntersecting) { o.disconnect(); run() } }, { threshold: 0.4 }).observe(el)
const pause = ms => new Promise(r => setTimeout(r, still() ? 0 : ms))
const bar = (title, more = '') => `<div class="bar"><i></i><i></i><i></i><b>${title}</b>${more}</div>`


/** A Mac segmented control. The light part slides to the choice. */
const seg = (name, options, on = 0) => `<div class="seg" role="radiogroup" aria-label="${name}">${options.map((o, i) => `<label><input type="radio" name="${name}" value="${o}"${i === on ? ' checked' : ''}><span>${o}</span></label>`).join('')}</div>`
function slide(el) {
  const at = $(':checked', el)?.parentElement
  if (at) { el.style.setProperty('--at', `${at.offsetLeft}px`); el.style.setProperty('--wide', `${at.offsetWidth}px`) }
}
const segs = () => all('.seg').forEach(slide)
addEventListener('change', e => { const s = e.target.closest?.('.seg'); if (s) slide(s) })
addEventListener('resize', segs)

// The opening again as a stack of playing cards. Pointing at a tool shows what it does, pressing it does it
const pip = `<svg class="pip" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="12"/><circle cx="12" cy="12" r="10"/><circle cx="12" cy="12" r="8.6"/><path d="M12 3v18M3 12h18M5.6 5.6l12.8 12.8M18.4 5.6 5.6 18.4"/></svg>`
for (const el of all('.card')) {
  const { kind } = el.dataset, tools = rings[kind][1].slice(0, 6) // The last two are rings of their own
  $('h3 button', el).insertAdjacentHTML('afterbegin', pip); el.insertAdjacentHTML('beforeend', pip)
  $('.front', el).insertAdjacentHTML('afterend', `<div class="holds">${all('.file', new DOMParser().parseFromString(fileButtons, 'text/html')).find(f => f.dataset.kind === kind).outerHTML}<small></small></div>`)
  $('.front', el).insertAdjacentHTML('beforeend', `<div class="chips">${tools.map(([name, mark]) => `<button class="pill">${icon(mark)}<span>${name}</span></button>`).join('')}<a href="/tools/#${kind}">All ${{ image: 'image', video: 'video', audio: 'audio', pdf: 'PDF' }[kind]} tools</a></div>`)
  const file = $('.file', el), thumb = $('.thumb', file), chips = all('.pill', el), f = file.dataset, start = { art: arts[kind], detail: f.size }
  let now = start // What the file is. Pointing at a tool only shows what it would be
  const see = ({ art, called, detail }) => { thumb.innerHTML = art; $('.name', file).textContent = called ?? f.name; $('small', el).textContent = detail }
  const made = i => job(tools[i], f, arts[kind])
  const turns = { Convert: ['none', 'perspective(400px) rotateY(90deg)', 'none'], Compress: ['none', 'scale(.62, .5)', 'none'], Speed: ['none', 'translateX(-16px) skewX(8deg)', 'translateX(10px) skewX(-6deg)', 'none'] }
  const move = to => { if (!still()) thumb.animate({ transform: to }, spring(0.42, 0.62)) }
  const hop = ['none', 'translateY(-14px) scale(1.06)', 'none']
  const press = i => {
    now = made(i); ticked(chips[i]); move(turns[tools[i][0]] ?? hop); setTimeout(() => see(now), still() ? 0 : 90)
    finished(now.art, now.title, now.detail)
  }
  file.ariaLabel = `${f.name}. Drop it on a tool, or press it to start over.`
  see(start)
  chips.forEach((b, i) => {
    b.onclick = () => press(i)
    b.onpointerenter = e => { if (e.pointerType === 'mouse' && !e.buttons) see(made(i)) }
    b.onpointerleave = () => see(now)
  })
  let over = -1
  const at = i => { if (i === over) return; over = i; chips.forEach((b, n) => b.classList.toggle('near', n === i)); see(i < 0 ? now : made(i)) }
  pull(file, {
    move: (_, e) => at(chips.findIndex(b => { const r = b.getBoundingClientRect(); return e.clientX > r.left - 4 && e.clientX < r.right + 4 && e.clientY > r.top - 4 && e.clientY < r.bottom + 4 })),
    drop: () => { const i = over; at(-1); if (i >= 0) press(i) },
  })
  file.onclick = () => { now = start; see(now); move(hop) }
}
// The stack. One card is open and the others are folded to their edge. The CSS lays them out, side by side or one under the other
{
  const deck = $('.deck'), cards = all('.card', deck), names = cards.map(c => $('h3 button', c))
  let on = 0
  function lay() {
    cards.forEach((c, i) => {
      c.classList.toggle('faceup', i === on); names[i].ariaExpanded = String(i === on)
      for (const part of ['p', '.chips', '.holds']) $(part, c).inert = i !== on
    })
  }
  const open = i => { on = (i + 4) % 4; lay() }
  cards.forEach((c, i) => {
    names[i].onclick = () => { if (i !== on) open(i) }
    names[i].onkeydown = e => { const by = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key]; if (by) { e.preventDefault(); open(i + by); names[on].focus({ preventScroll: true }) } }
    // The open card leans to the pointer. Throw it to either side and the next one opens
    let from
    const lean = (x = 0, y = 0) => { c.style.setProperty('--x', `${x * 5}deg`); c.style.setProperty('--y', `${y * -5}deg`) }
    c.addEventListener('pointerdown', e => { if (i === on && !e.button && !e.target.closest('.pill, a, .file')) from = { x: e.clientX, id: e.pointerId, by: 0 } })
    c.addEventListener('pointermove', e => {
      if (from) {
        from.by = e.clientX - from.x; if (!from.held && Math.abs(from.by) < 6) return
        if (!from.held) { from.held = true; c.setPointerCapture(from.id); c.classList.add('thrown') }
        c.style.translate = `${from.by}px ${Math.abs(from.by) * -0.06}px`; c.style.rotate = `${from.by / 40}deg`
      } else if (i === on && e.pointerType === 'mouse' && !e.buttons && !still()) { const r = c.getBoundingClientRect(); lean((e.clientX - r.left) / r.width - 0.5, (e.clientY - r.top) / r.height - 0.5) }
    })
    c.addEventListener('pointerleave', () => lean())
    const end = e => {
      if (!from) return
      const { by, held } = from, was = [c.style.translate, c.style.rotate]; from = null; if (!held) return
      c.classList.remove('thrown'); c.style.translate = c.style.rotate = ''; lean()
      if (!still()) c.animate({ translate: [was[0], '0 0'], rotate: [was[1], '0deg'] }, spring(0.46, 0.72))
      if (e.type === 'pointerup' && Math.abs(by) > 80) open(on + (by < 0 ? 1 : -1))
    }
    c.addEventListener('pointerup', end); c.addEventListener('pointercancel', end)
  })
  // As tall as the tallest card needs
  const fit = () => deck.style.setProperty('--high', `${Math.max(...cards.map(c => $('.front', c).offsetHeight))}px`)
  let wide; new ResizeObserver(() => { if (deck.clientWidth === wide) return; wide = deck.clientWidth; deck.classList.add('sizing'); fit(); deck.offsetWidth; deck.classList.remove('sizing') }).observe(deck)
  lay()
  // A riffle from left to right, once
  if (!still()) seen(deck, () => cards.forEach((c, i) => c.animate({ translate: ['0 0', '0 -14px', '0 0'] }, { duration: 420, delay: i * 70, easing: 'ease-in-out' })))
  hand(deck, async h => {
    const c = cards[on], file = $('.file', c)
    await h.wait(700); await h.drag($('.thumb', file), $('.pill', c)); await h.wait(1300); await h.tap($('.thumb', file))
  })
}

// Share Safely
{
  const hide = (text, kind) => `<button class="secret" aria-pressed="false" aria-label="${kind}">${text}</button>`
  const el = fill('safely', `<div class="win safely" data-cover="Solid">${bar('Share Safely')}
    <div class="shot"><p>${hide('Priya Shah', 'Name')}<span>Dinner at mine on Friday? It's ${hide('18 Orchard Lane', 'Address')}</span></p>
      <p>${hide('Tom Reyes', 'Name')}<span>Yes! I'll be late, call ${hide('555 0142', 'Phone number')}</span></p>
      <p class="me"><span>Door code is ${hide('4471', 'Code')}. Menu goes to ${hide('tom@example.com', 'Email')}</span></p><div class="scan"></div></div>
    <div class="tray"><span class="count" role="status">Looking…</span>${seg('Cover with', ['Solid', 'Pixelate', 'Blur'])}<button class="push">Save safe copy</button></div></div>`)
  const win = $('.win', el), secrets = all('.secret', el)
  const count = () => { const n = secrets.filter(s => s.ariaPressed === 'true').length; $('.count', el).textContent = `${n} of ${secrets.length} hidden`; $('.push', el).disabled = !n }
  secrets.forEach(s => s.onclick = () => { s.ariaPressed = String(s.ariaPressed !== 'true'); count() })
  el.addEventListener('change', e => { win.dataset.cover = e.target.value })
  $('.push', el).onclick = e => { ticked(e.currentTarget); finished(icon('eye-off'), 'Safe copy saved', $('.count', el).textContent) }
  once(win, async () => {
    if (!still()) $('.scan', el).animate({ top: ['-10%', '100%'], opacity: [1, 1] }, { duration: 1100, easing: 'cubic-bezier(.4,0,.3,1)' })
    for (const s of secrets) { await pause(180); s.ariaPressed = 'true' }
    count()
  })
  hand(el, async h => { await h.wait(2300); await h.tap(secrets[1]); await h.wait(700); await h.tap(secrets[1], 200) })
}

// Clipboard
{
  const kinds = [['All', 'clipboard'], ['Starred', 'star'], ['Text', 'file-text'], ['Links', 'link'], ['Colours', 'palette'], ['Images', 'image']]
  const items = [
    ['Text', 'Thanks, see you at the station at six', 'Messages, just now'], ['Links', 'github.com/JosTheDude/navring', 'Safari, 4 minutes ago', true],
    ['Colours', '#f2600c', 'Colour picker, 12 minutes ago'], ['Images', 'Mountains.jpg', 'Finder, 40 minutes ago'],
    ['Text', 'Two lemons, flour, butter, a bag of ice', 'Notes, an hour ago', true], ['Links', 'lrclib.net', 'Safari, 2 hours ago'], ['Text', 'Flat 4, buzzer is broken so knock', 'Mail, yesterday'],
  ].map(([kind, text, from, star]) => ({ kind, text, from, star }))
  const el = fill('clipboard', `<div class="win clip"><div class="find">${icon('search')}<input type="search" placeholder="Search clipboard" aria-label="Search clipboard" autocomplete="off" spellcheck="false"></div>
    <div class="kinds" role="group" aria-label="Show">${kinds.map(([k, i], n) => `<button aria-pressed="${!n}" title="${k}" aria-label="${k}">${icon(i)}</button>`).join('')}</div>
    <div class="list"></div><div class="look"></div>
    <div class="tray"><button class="star">${icon('star')}<span>Star</span></button><button class="push">Paste <kbd>↩</kbd></button></div></div>`)
  const find = $('input', el), list = $('.list', el), look = $('.look', el)
  let kind = 'All', at = 0, shown = items
  const face = i => i.kind === 'Colours' ? `<i class="dot" style="background:${i.text}"></i>` : i.kind === 'Images' ? photo : icon(i.kind === 'Links' ? 'link' : 'file-text')
  function pick(n) {
    at = Math.max(0, Math.min(shown.length - 1, n))
    all('button', list).forEach((b, i) => { b.ariaPressed = String(i === at); if (i === at) list.scrollTo({ top: Math.max(0, b.offsetTop - list.clientHeight / 2 + 20), behavior: still() ? 'instant' : 'smooth' }) })
    const i = shown[at]
    look.innerHTML = i ? `<div>${i.kind === 'Text' || i.kind === 'Links' ? '' : face(i)}<p></p></div><small>${i.from}</small>` : ''
    if (i) $('p', look).textContent = i.text
    $('.star span', el).textContent = i?.star ? 'Unstar' : 'Star'
    for (const b of all('.tray button', el)) b.disabled = !i
  }
  function draw(n = 0) {
    const words = find.value.trim().toLowerCase()
    shown = items.filter(i => (kind === 'All' || (kind === 'Starred' ? i.star : i.kind === kind)) && `${i.text} ${i.from}`.toLowerCase().includes(words))
    list.innerHTML = shown.map(i => `<button aria-pressed="false">${face(i)}<span>${i.text}</span>${i.star ? icon('star') : ''}</button>`).join('') || '<p>Nothing matches.</p>'
    pick(n)
  }
  const paste = () => { if (shown[at]) { ticked($('.push', el)); finished(icon('clipboard'), 'Pasted', shown[at].text) } }
  find.oninput = () => draw()
  find.onkeydown = e => {
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); pick(at + (e.key === 'ArrowDown' ? 1 : -1)) }
    else if (e.key === 'Enter') { e.preventDefault(); paste() } else if (e.key === 'Escape') { find.value = ''; draw() }
  }
  list.onclick = e => { const b = e.target.closest('button'); if (b) pick(all('button', list).indexOf(b)) }
  list.ondblclick = paste
  $('.kinds', el).onclick = e => { const b = e.target.closest('button'); if (!b) return; kind = b.title; all('.kinds button', el).forEach(x => x.ariaPressed = String(x === b)); draw() }
  $('.star', el).onclick = () => { shown[at].star = !shown[at].star; draw(at) }
  $('.push', el).onclick = paste
  draw()
  hand(el, async h => { for (const i of [2, 3]) { await h.tap(part(all('button', list)[i], 0.3)); await h.wait(420) } })
}

// Music
{
  const songs = [
    ['Slow Orange', 'The Pith', 168, '#ff8c1f', '#c4460a', ['Kitchen light at half past ten', 'Sugar on the sill again', 'Peel it in a single line', 'Half is yours and half is mine', 'Nothing here that needs a plan', 'Juice still running down your hand']],
    ['Late Tram', 'Juno Vale', 201, '#3b6fd4', '#1d2f66', ['Windows full of other rooms', 'Every stop a little tune', 'Lean your head against the glass', 'Let the quiet houses pass', 'One more bridge and we are there', 'Salt and winter in the air']],
    ['Paper Boats', 'Sunday Crew', 143, '#5a9d4c', '#1f4a33', ['Fold the letter, fold it twice', 'Float it past the melting ice', 'Someone further down the stream', 'Reads the words and knows the dream', 'Send another when you can', 'Paper boats from hand to hand']],
  ]
  const el = fill('music', `<div class="edge"><button class="tab" aria-label="Open the player" aria-expanded="false">${icon('music')}</button><div class="win player">
    <div class="now"><div class="cover"></div><div><b class="song"></b><span class="by"></span><div class="seek"><time></time><input type="range" min="0" step="1" aria-label="Position in the song"><time></time></div>
      <div class="keys"><button aria-label="Previous song">${icon('skip-back')}</button><button class="play" aria-label="Play">${icon('play')}</button><button aria-label="Next song">${icon('skip-forward')}</button><button class="words-on" aria-pressed="true" aria-label="Lyrics">${icon('captions')}</button></div></div></div>
    <div class="lyrics"><div></div></div></div></div>`)
  const edge = $('.edge', el), seek = $('.seek input', el), [now, left] = all('time', el), [back, play, next, words] = all('.keys button', el), lines = $('.lyrics div', el)
  const clock = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`
  let song = 0, t = 38, timer, away
  function tick() {
    const [, , long, , , lyric] = songs[song], n = Math.min(lyric.length - 1, Math.floor(t / long * lyric.length))
    seek.value = t; seek.style.setProperty('--done', `${t / long * 100}%`); now.textContent = clock(t); left.textContent = clock(long)
    all('p', lines).forEach((p, i) => p.classList.toggle('on', i === n))
    lines.style.translate = `0 ${54 - n * 34}px`
  }
  function load(to, from = 0) {
    song = (to + songs.length) % songs.length; t = from
    const [title, by, long, a, b, lyric] = songs[song]
    $('.song', el).textContent = title; $('.by', el).textContent = by; seek.max = long
    $('.cover', el).style.background = `radial-gradient(circle at 50% 50%, ${a} 0 34%, ${b} 35%)`
    lines.innerHTML = lyric.map(l => `<p>${l}</p>`).join(''); tick()
  }
  function playing(on) {
    clearInterval(timer); play.innerHTML = icon(on ? 'pause' : 'play'); play.ariaLabel = on ? 'Pause' : 'Play'
    timer = on && setInterval(() => { t += 1; if (t >= songs[song][2]) load(song + 1); else tick() }, 1000)
  }
  const open = on => { clearTimeout(away); edge.classList.toggle('open', on); $('.tab', el).ariaExpanded = String(on); $('.player', el).inert = !on }
  seek.oninput = () => { t = +seek.value; tick() }
  play.onclick = () => playing(!timer); back.onclick = () => load(song - 1); next.onclick = () => load(song + 1)
  words.onclick = () => { words.ariaPressed = String(words.ariaPressed !== 'true'); $('.player', el).classList.toggle('short', words.ariaPressed !== 'true') }
  $('.tab', el).onclick = () => { open(true); if (matchMedia('(hover: hover)').matches) play.focus({ preventScroll: true }) }
  el.onpointerenter = e => { if (e.pointerType === 'mouse') open(true) }
  el.onpointerleave = e => { if (e.pointerType === 'mouse') away = setTimeout(() => { if (!el.contains(document.activeElement) || !document.activeElement.matches(':focus-visible')) open(false) }, 700) }
  addEventListener('click', e => { if (e.isTrusted && !e.composedPath().includes(el)) open(false) }) // The path, since pressing play swaps the icon
  el.addEventListener('focusout', e => { if (e.relatedTarget && !el.contains(e.relatedTarget)) open(false) })
  load(0, 38); open(false); once(el, () => open(true))
  hand(el, async h => { await h.wait(700); open(true); await h.wait(600); await h.tap(next); await h.wait(420); await h.slide(seek, seek.max * 0.4) })
}

// Sign
{
  const mine = 'M8 52C18 20 30 6 34 16S18 62 22 60 42 26 50 30s-8 26 0 26 14-24 22-24-6 24 2 24 16-30 24-28-12 28 0 28 22-20 44-24'
  const el = fill('sign', `<div class="win">${bar('Lease.pdf')}<div class="desktop"><div class="sheet"><b>Lease agreement</b><i></i><i></i><i></i><i></i>
      <div class="line"><svg viewBox="0 0 260 74" role="img" aria-label="Signature. Draw your own here."><path d="${mine}" pathLength="1"/></svg><span class="date"></span></div><small><span>Signature</span><span>Date</span></small></div></div>
    <div class="tray"><span>Draw on the line</span><button class="ghost clear">Clear</button><button class="ghost day">Add date</button><button class="push">Save signed copy</button></div></div>`)
  const pad = $('svg', el), date = $('.date', el), save = $('.push', el)
  const path = () => pad.appendChild(document.createElementNS('http://www.w3.org/2000/svg', 'path'))
  const wipe = $('.clear', el), signed = on => { save.disabled = !on; wipe.textContent = on ? 'Clear' : 'Sign for me' }
  const clear = () => { pad.innerHTML = ''; pad.dataset.own = ''; signed(false) }
  const write = () => { if (!still()) $('path', pad).animate({ strokeDasharray: ['0 1', '1 0'] }, { duration: 1200, easing: 'cubic-bezier(.4,0,.3,1)' }) }
  pad.onpointerdown = e => {
    e.preventDefault(); pad.setPointerCapture(e.pointerId)
    if (pad.dataset.own === undefined) clear()
    const box = pad.getBoundingClientRect(), p = path(), spot = m => `${((m.clientX - box.left) / box.width * 260).toFixed(1)} ${((m.clientY - box.top) / box.height * 74).toFixed(1)}`
    let line = `M${spot(e)}l.1 0`; p.setAttribute('d', line)
    pad.onpointermove = m => { line += `L${spot(m)}`; p.setAttribute('d', line) }
    pad.onpointerup = pad.onpointercancel = () => { pad.onpointermove = null }
    signed(true)
  }
  wipe.onclick = () => { if (!save.disabled) return clear(); signed(true); pad.innerHTML = `<path d="${mine}" pathLength="1"/>`; write() }
  $('.day', el).onclick = e => {
    const on = !date.textContent
    date.textContent = on ? new Date().toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric' }) : ''
    e.currentTarget.textContent = on ? 'Remove date' : 'Add date'
  }
  save.onclick = () => { ticked(save); finished(pdf, 'Signed', 'Lease signed.pdf') }
  hand(el, async h => {
    const line = $('path', pad); if (pad.dataset.own !== undefined || save.disabled) return
    const long = line.getTotalLength(), pen = k => () => { const r = pad.getBoundingClientRect(), p = line.getPointAtLength(long * k); return [r.left + p.x / 260 * r.width, r.top + p.y / 74 * r.height] }
    let k = 0; h.undo = () => { line.style.strokeDasharray = '' }
    line.style.strokeDasharray = '0 2'; await h.go(pen(0)); h.el.classList.add('down')
    await h.go(() => pen(k)(), 1700, { each: e => { k = e; line.style.strokeDasharray = `${e} 2`; h.put(pen(e)()) } })
  }, true) // As a mouse, so passing over the line signs nothing
}

// Background
{
  const orange = '<g><ellipse cx="200" cy="262" rx="92" ry="12" fill="#2a0f33" opacity=".22"/><circle cx="200" cy="170" r="92" fill="#ff8c1f"/><path d="M118 212a92 92 0 0 0 172-20 104 104 0 0 1-172 20z" fill="#f2600c"/><ellipse cx="166" cy="130" rx="20" ry="13" fill="#ffc46b" transform="rotate(-35 166 130)"/><path d="M200 84c2-14 8-22 16-28" stroke="#4d3320" stroke-width="7" stroke-linecap="round" fill="none"/><path d="M206 74c18-34 60-36 82-22-12 26-48 40-82 22z" fill="#5c9d3a"/></g>'
  const tiles = `<rect width="400" height="320" fill="#bcd5dc"/><g stroke="#e9f3f5" stroke-width="4">${[0, 1, 2, 3, 4, 5].map(i => `<path d="M0 ${i * 44 + 20}H400M${i * 76 + 10} 0V240"/>`).join('')}</g><rect y="236" width="400" height="84" fill="#a8693d"/><path d="M0 250h400M0 284h400" stroke="#8d5530" stroke-width="3"/>`
  const pic = inner => `<svg viewBox="0 0 400 320" preserveAspectRatio="xMidYMid slice" aria-hidden="true">${inner}</svg>`
  const el = fill('background', `<div class="win peel"><div class="photo"><div class="cut">${pic(orange)}</div><div class="full">${pic(tiles + orange)}</div><input type="range" min="0" max="100" value="100" aria-label="How much of the background shows"><i class="grip"></i></div>
    <div class="tray swatches" role="group" aria-label="New background">${[['Clear', ''], ['Lime', '#a5d63f'], ['Plum', '#2a0f33'], ['Peach', '#ffbe93']].map(([n, c], i) => `<button aria-pressed="${!i}" aria-label="${n}" title="${n}" style="--c:${c || 'transparent'}"></button>`).join('')}<button class="push">Save PNG</button></div></div>`)
  const range = $('input', el), box = $('.photo', el), set = v => { range.value = v; box.style.setProperty('--cut', `${v}%`) }
  range.oninput = () => set(range.value)
  $('.swatches', el).addEventListener('click', e => {
    const b = e.target.closest('[title]'); if (!b) return
    all('[title]', el).forEach(x => x.ariaPressed = String(x === b)); $('.cut', el).style.background = b.style.getPropertyValue('--c') === 'transparent' ? '' : b.style.getPropertyValue('--c')
    if (range.value > 60) sweep(35)
  })
  $('.push', el).onclick = e => { ticked(e.currentTarget); finished(icon('user-square'), 'Background removed', 'Orange.png') }
  function sweep(to) {
    const from = +range.value, start = performance.now()
    if (still()) return set(to)
    requestAnimationFrame(function step(now) { const p = Math.min(1, (now - start) / 700); set(from + (to - from) * (1 - (1 - p) ** 4)); if (p < 1) requestAnimationFrame(step) })
  }
  set(still() ? 50 : 100); hand(el, h => h.slide(range, 45, 1100))
}

// Merge
{
  const el = fill('merge', `<div class="stack">${['Cover', 'Report', 'Receipts'].map((n, i) => `<button style="--n:${i}" aria-label="${n}.pdf. Press to move it to the front."><b>${n}</b><i></i><i></i><i></i><i></i><span></span></button>`).join('')}</div><div class="under"><small role="status">Pick a page to put it first</small><button class="push">Merge copy</button></div>`)
  const stack = $('.stack', el), pages = all('button', stack), push = $('.push', el), say = $('small', el)
  let order = [0, 1, 2]
  const lay = () => order.forEach((p, i) => { pages[p].style.setProperty('--n', i); $('span', pages[p]).textContent = i + 1 })
  pages.forEach((p, i) => p.onclick = () => { if (stack.classList.contains('one')) return push.click(); order = [i, ...order.filter(x => x !== i)]; lay() })
  push.onclick = () => {
    const one = stack.classList.toggle('one')
    push.textContent = one ? 'Split again' : 'Merge copy'; say.textContent = one ? 'Merged.pdf, 3 pages' : 'Pick a page to put it first'
    if (one) { ticked(push); finished(pdf, 'Merged', '3 PDFs, one file') }
  }
  lay()
  hand(el, async h => { await h.tap(part(pages[order[2]], 0.9, 0.3)); await h.wait(620); await h.tap(part(pages[order[2]], 0.9, 0.3)) })
}

// Trim
{
  const LONG = 12, mix = (a, b, t) => a.map((v, i) => Math.round(v + (b[i] - v) * t))
  const frame = s => { // A sunrise, drawn for any moment in the clip
    const t = s / LONG, sky = mix([52, 24, 74], [255, 190, 120], t), hill = mix([24, 14, 40], [63, 107, 87], t)
    return `<svg viewBox="0 0 160 90" preserveAspectRatio="xMidYMid slice"><rect width="160" height="90" fill="rgb(${sky})"/><circle cx="${40 + 80 * t}" cy="${92 - 66 * t}" r="13" fill="#fff1dc"/><path d="M0 90V62l34-20 30 18 32-26 64 36v20z" fill="rgb(${hill})"/><path d="M0 90V78l50-12 50 14 60-12v22z" fill="rgb(${mix(hill, [0, 0, 0], 0.35)})"/></svg>`
  }
  const el = fill('trim', `<div class="win trim">${bar('Trim video', '<span>Launch.mov</span>')}<div class="view-box"></div>
    <div class="strip"><div class="frames">${[...Array(8)].map((_, i) => frame((i + 0.5) * LONG / 8)).join('')}</div><i class="shade a"></i><i class="shade b"></i><div class="keep"></div><i class="head"></i>
      <button role="slider" aria-label="Start" aria-valuemin="0" aria-valuemax="${LONG}"></button><button role="slider" aria-label="End" aria-valuemin="0" aria-valuemax="${LONG}"></button></div>
    <div class="tray"><button class="ghost">${icon('play')}Play range</button><span class="count"></span><button class="push">Save trimmed copy</button></div></div>`)
  const strip = $('.strip', el), ends = all('[role=slider]', el), range = [4, 10.4], view = $('.view-box', el), play = $('.ghost', el)
  let run = 0
  const see = s => { view.innerHTML = frame(s); strip.style.setProperty('--head', s / LONG) }
  function set(i, s, quiet) {
    run++; play.classList.remove('on')
    range[i] = i ? Math.min(LONG, Math.max(range[0] + 1, s)) : Math.max(0, Math.min(range[1] - 1, s))
    strip.style.setProperty('--from', range[0] / LONG); strip.style.setProperty('--to', range[1] / LONG)
    ends.forEach((e, n) => { e.ariaValueNow = range[n].toFixed(1); e.ariaValueText = `${range[n].toFixed(1)} seconds` })
    $('.count', el).textContent = `${(range[1] - range[0]).toFixed(1)} s selected`
    see(quiet ? range[0] : range[i])
  }
  ends.forEach((e, i) => {
    e.onpointerdown = p => {
      e.setPointerCapture(p.pointerId); const box = strip.getBoundingClientRect(), off = p.clientX - box.left - range[i] / LONG * box.width
      e.onpointermove = m => set(i, (m.clientX - box.left - off) / box.width * LONG)
      e.onpointerup = e.onpointercancel = () => { e.onpointermove = null }
    }
    e.onkeydown = k => { const by = { ArrowLeft: -1, ArrowDown: -1, ArrowRight: 1, ArrowUp: 1 }[k.key]; if (by) { k.preventDefault(); set(i, range[i] + by * (k.shiftKey ? 1 : 0.2)) } }
  })
  play.onclick = () => {
    const mine = ++run, start = performance.now(), [a, b] = range
    if (play.classList.toggle('on')) requestAnimationFrame(function step(now) {
      if (run !== mine) return
      const s = Math.min(b, a + Math.max(0, now - start) / 1000 * 2.5); see(s)
      if (s < b) requestAnimationFrame(step); else play.classList.remove('on')
    })
  }
  $('.push', el).onclick = e => { ticked(e.currentTarget); finished(video, 'Trimmed', `${(range[1] - range[0]).toFixed(1)} s kept of ${LONG} s`) }
  set(1, 10.4, true); set(0, 4, true)
  hand(el, async h => { await h.drag(ends[1], part(strip, 0.56)); await h.wait(260); await h.drag(ends[0], part(strip, 0.16)) })
}

// Uninstall
{
  const parts = [['Sketchbook.app', 'Application', 48.3, 1], ['Caches', 'com.example.sketchbook', 126.4, 1], ['Settings', 'com.example.sketchbook.plist', 0.1, 1], ['Sketchbook', 'Might belong to another app', 12.8, 0]]
  const el = fill('uninstall', `<div class="win gone">${bar('Uninstall Sketchbook')}<div class="parts">${parts.map(([n, d, s, on]) => `<label><input type="checkbox"${on ? ' checked' : ''}><span><b>${n}</b><small>${d}</small></span><em>${s} MB</em></label>`).join('')}<div class="bin" aria-hidden="true">${icon('trash-2')}<b></b></div></div>
    <div class="tray"><span class="count" role="status"></span><button class="push"></button></div></div>`)
  const boxes = all('input', el), push = $('.push', el), sum = () => boxes.reduce((n, b, i) => n + (b.checked ? parts[i][2] : 0), 0).toFixed(1)
  let trashed = false
  function draw() {
    all('label', el).forEach((l, i) => { l.classList.toggle('out', trashed && boxes[i].checked); boxes[i].disabled = trashed })
    const n = boxes.filter(b => b.checked).length
    $('.bin', el).classList.toggle('on', trashed); $('.bin b', el).textContent = `${n} ${n === 1 ? 'item' : 'items'} in the Trash`
    $('.count', el).textContent = trashed ? `${sum()} MB in the Trash` : `${sum()} MB ticked`
    push.textContent = trashed ? 'Undo' : 'Move to Trash'; push.disabled = !boxes.some(b => b.checked)
  }
  el.addEventListener('change', draw)
  push.onclick = () => { trashed = !trashed; draw(); ticked(push); trashed ? finished(icon('trash-2'), 'Moved to Trash', `${sum()} MB. You can undo it`) : finished(icon('undo-2'), 'Put back', 'Everything is where it was') }
  draw()
  hand(el, async h => { await h.tap(boxes[3]); await h.wait(560); await h.tap(boxes[3], 200) })
}

// Keep Awake
{
  const el = fill('awake', `<div class="mac"><div class="lid"><div class="glass"><b>Exporting film</b><progress max="100" value="42">42%</progress><small>Still going</small></div></div><div class="base"></div><p class="going">Still exporting, lid closed</p></div>
    <div class="win plain tray">${seg('Stay awake for', ['1 hour', '3 hours', '8 hours', 'Until off'], 1)}<label class="switch"><input type="checkbox" role="switch"><i></i>Lid closed</label></div>`)
  const until = v => v === 'Until off' ? 'Until you turn it off' : `Until ${new Date(Date.now() + parseInt(v) * 36e5).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })}`
  const long = () => $('.seg :checked', el).value
  el.addEventListener('change', e => {
    if (e.target.role === 'switch') { $('.mac', el).classList.toggle('shut', e.target.checked); if (e.target.checked) finished(icon('laptop'), 'Lid closed, still running', until(long())) }
    else finished(icon('coffee'), 'Staying awake', until(long()))
  })
  hand(el, async h => { await h.tap($('.switch i', el)); await h.wait(1500); await h.tap($('.switch i', el), 200) })
}

// Focus
{
  const el = fill('focus', `<div class="windows">${[['Notes', '<i></i><i></i><i></i><i></i>'], ['Film', video], ['Draft', '<i></i><i></i><i></i>']].map(([n, inside], k) => `<button class="win" aria-pressed="${k === 2}">${bar(n)}<span>${inside}</span></button>`).join('')}</div><button class="pill" aria-pressed="true">${icon('eye')}<span>Exit Focus</span></button>`)
  const wins = all('.win', el), pill = $('.pill', el), desk = $('.windows', el)
  let top = 3
  wins.forEach(w => { w.onclick = () => { wins.forEach(x => x.ariaPressed = String(x === w)); w.style.zIndex = ++top }; w.onpointerenter = e => { if (e.pointerType === 'mouse' && desk.classList.contains('focus')) w.onclick() } })
  desk.classList.add('focus')
  pill.onclick = () => { const on = desk.classList.toggle('focus'); $('span', pill).textContent = on ? 'Exit Focus' : 'Turn on Focus'; pill.ariaPressed = String(on) }
  hand(el, async h => { await h.tap(part(wins[0], 0.3, 0.3)); await h.wait(620); await h.tap(part(wins[1], 0.5, 0.2)); await h.wait(620); await h.tap(part(wins[2], 0.8, 0.8)) })
}

// Clean keyboard
{
  const rows = ['1234567890', 'QWERTYUIOP', 'ASDFGHJKL', 'ZXCVBNM']
  const el = fill('keyboard', `<div class="keys-box" tabindex="0" role="group" aria-label="A locked keyboard. Type anything, nothing happens.">${rows.map(r => `<div>${[...r].map(k => `<span data-key="${k}">${k}</span>`).join('')}</div>`).join('')}<div><span class="cmd" data-key="Meta">⌘</span><span class="space" data-key=" "></span><span class="cmd" data-key="Meta2">⌘</span></div></div>
    <div class="under"><small role="status">Wipe across the keys, or click and type</small></div>`)
  const box = $('.keys-box', el), say = $('small', el), down = new Set()
  let n = 0, cmds = new Set()
  function hit(k) {
    if (!k || down.has(k)) return
    down.add(k); k.classList.add('down'); setTimeout(() => { down.delete(k); k.classList.remove('down') }, 260)
    if (box.classList.contains('open')) { say.textContent = 'Unlocked. Press a key to lock it again'; return }
    say.textContent = `${++n} ${n === 1 ? 'press' : 'presses'}, nothing typed. Press both ⌘ to unlock`
  }
  function unlock(k) { cmds.add(k.dataset.key); if (cmds.size === 2) { box.classList.add('open'); cmds.clear(); say.textContent = 'Unlocked. Press a key to lock it again'; finished(icon('check'), 'Keyboard unlocked', `${n} presses, nothing typed`) } }
  const lock = () => { box.classList.remove('open'); n = 0; say.textContent = 'Locked. Wipe away' }
  const under = e => document.elementFromPoint(e.clientX, e.clientY)?.closest('#keyboard [data-key]')
  box.onpointermove = e => hit(under(e))
  box.onclick = e => {
    const k = e.target.closest('[data-key]'); if (!k) return
    if (box.classList.contains('open')) return lock()
    hit(k); k.matches('.cmd') ? unlock(k) : cmds.clear()
  }
  box.onkeydown = e => {
    if (e.key === 'Tab' || e.ctrlKey || e.altKey) return
    const key = e.key === 'Meta' ? (e.code === 'MetaRight' ? 'Meta2' : 'Meta') : e.key.toUpperCase()
    const k = all('[data-key]', box).find(x => x.dataset.key === key)
    if (!k || (e.metaKey && e.key !== 'Meta')) return
    if (e.key !== 'Meta') e.preventDefault()
    if (box.classList.contains('open')) { if (!e.repeat) lock(); return }
    hit(k); if (k.matches('.cmd')) unlock(k)
  }
  hand(el, async h => { await h.go(part(box, 0.12, 0.3)); await h.go(part(box, 0.9, 0.3), 620); await h.go(part(box, 0.16, 0.5), 700); await h.go(part(box, 0.8, 0.7), 620) })
}

// Styles. A whole ring, sub-menus, windows and all, drawn five ways
{
  let kind = 'image', slices = rings[kind][1], N = slices.length // The ring that shows
  const ang = i => -Math.PI / 2 + i * 2 * Math.PI / N
  const disc = (x, y, r) => `M${x - r} ${y}a${r} ${r} 0 1 0 ${2 * r} 0a${r} ${r} 0 1 0 ${-2 * r} 0Z`
  const tile = (x, y, w, h, r) => `M${x - w / 2 + r} ${y - h / 2}h${w - 2 * r}a${r} ${r} 0 0 1 ${r} ${r}v${h - 2 * r}a${r} ${r} 0 0 1 ${-r} ${r}h${2 * r - w}a${r} ${r} 0 0 1 ${-r} ${-r}v${2 * r - h}a${r} ${r} 0 0 1 ${r} ${-r}Z`
  const band = (i, R, r) => { const p = (q, a) => `${(q * Math.cos(a)).toFixed(2)} ${(q * Math.sin(a)).toFixed(2)}`, a = ang(i) - Math.PI / N, b = ang(i) + Math.PI / N; return `M${p(r, a)}L${p(R, a)}A${R} ${R} 0 0 1 ${p(R, b)}L${p(r, b)}A${r} ${r} 0 0 0 ${p(r, a)}Z` }
  const styles = { // Where the middle of a slice is, its shape, its label and the hub
    Ring: { r: 150, shape: i => wedge(i, N), hub: disc(0, 0, 69) },
    Solar: { r: 152, shape: (i, x, y) => disc(x, y, 30), hub: disc(0, 0, 72), out: 48 },
    Glass: { r: 166, shape: (i, x, y) => tile(x, y, 94, 72, 18), hub: disc(0, 0, 70) },
    Liquid: { r: 172, shape: (i, x, y, on) => band(i, on ? 226 : 214, 132), hub: disc(0, 0, 70) },
    Mono: { r: 152, shape: (i, x, y) => disc(x, y, 27), hub: tile(0, 0, 140, 66, 33), out: 44, bare: true },
  }
  const colours = [['White', '#ffffff'], ['Orange', '#ffab40'], ['Lime', '#b6e34f'], ['Sky', '#7cc4ff']]
  const el = fill('look', `<canvas class="ground" aria-hidden="true"></canvas><div class="big"><div class="blur"><canvas></canvas></div><svg class="ring fixed" viewBox="-250 -250 500 500" role="slider" tabindex="0" aria-label="Slice. Return uses it" aria-valuemin="1"></svg></div>${fileButtons}
    <div class="win plain controls">${seg('Style', Object.keys(styles))}${seg('Material', ['Clear', 'Frosted', 'Solid'], 2)}
      <div class="colours" role="group" aria-label="Accent colour">${colours.map(([n, c], i) => `<button aria-pressed="${i === 1}" aria-label="${n}" title="${n}" style="--c:${c}"></button>`).join('')}<label title="Any colour">${icon('plus')}<input type="color" value="#ff7a5c" aria-label="Any colour"></label></div></div>`)
  const big = $('.big', el), svg = $('svg', big), blur = $('.blur', big)
  let style = 'Ring', on = 1 // The slice you point at, or null
  // Frosted glass is a blurred copy of the fruit, cut to the slices. Browsers don't all cut a real backdrop blur.
  const ground = $('.ground', el), copy = $('canvas', blur), under = new Fruit(ground, { tilt: 0.42, cell: 2 })
  const lay = () => { const small = innerWidth < 761; Object.assign(under.look, { x: ground.clientWidth / 2, y: small ? 210 : 330, radius: small ? 250 : 390, shade: 0 }); under.draw() }
  under.after = () => {
    const a = ground.getBoundingClientRect(), b = big.getBoundingClientRect(), k = ground.width / a.width
    copy.width = copy.height = 500
    copy.getContext('2d').drawImage(ground, (b.left - a.left) * k, (b.top - a.top) * k, b.width * k, b.height * k, 0, 0, 500, 500)
  }
  new ResizeObserver(lay).observe(ground); lay(); touchable(under, el, true)
  // These slices are drawn in five styles, but they answer like every other ring
  const files = all('.file', el), root = () => kind.split('/')[0], own = f => files.find(x => x.dataset.kind === f), inside = i => `${kind}/${slices[i][0]}`
  const teller = Object.assign(Object.create(Ring.prototype), { el: svg, name() {
    const says = this.label.textContent = on === null ? rings[kind][0] : slices[on][0]
    this.label.style.fontSize = says.length > (styles[style].bare ? 9 : 13) ? '15px' : ''
  } })
  const point = i => { if (i === on) return; on = i; teller.clear(); draw(); aim(under, big, i, N) }
  function enter(to) {
    if (to.split('/')[0] !== root()) { const juice = to.split('/')[0]; el.dataset.fruit = juice; under.look.colors = blend(juice, juice, 0) }
    kind = to; slices = rings[to][1]; N = slices.length; on = null
    draw('ring'); aim(under, big, null)
  }
  const middle = () => { const a = svg.getBoundingClientRect(), b = el.getBoundingClientRect(); return { x: a.left + a.width / 2 - b.left, y: a.top + a.height / 2 - b.top, size: a.width * 0.9 } }
  let shut // Closes the tool's window, while there is one
  // A slice with a ring inside opens it, a tool with a window opens that, and the others do their job
  function press(i) {
    const file = own(root()), name = slices[i][0]
    if (rings[inside(i)]) return enter(inside(i))
    point(i); teller.choose(i)
    if (!editors[name]) return done(i)
    const keys = svg.matches(':focus-visible') && !svg.classList.contains('touched')
    teller.clear(); squeeze(el, middle(), i, N); under.push(i, N); el.classList.add('working')
    shut = edit(el, middle(), name, file && { ...file.dataset }, file && arts[root()], made => {
      shut = null; el.classList.remove('working'); if (keys) svg.focus({ preventScroll: true })
      if (made) done(i, made); else release()
    })
  }
  function done(i, made) {
    const file = own(root()), { title, detail, called, art } = { ...job(slices[i], file?.dataset, file && arts[root()]), ...made }
    squeeze(el, middle(), i, N); under.push(i, N)
    delivered(teller, art ?? icon(slices[i][1]), title, detail)
    if (file) { $('.thumb', file).innerHTML = art; $('.name', file).textContent = called ?? file.dataset.name; if (!still()) $('.thumb', file).animate({ transform: ['scale(.7)', 'none'] }, spring(0.34, 0.6)) }
    effect(el, slices[i][0])
  }
  const back = () => kind.includes('/') ? enter(kind.slice(0, kind.lastIndexOf('/'))) : enter(kinds[(kinds.indexOf(kind) + 1) % kinds.length])
  const kinds = ['image', 'video', 'audio', 'pdf', 'quick']
  // Drop a file on a slice. Resting on one opens the ring inside it, as in the app
  const spot = e => { const r = svg.getBoundingClientRect(), x = e.clientX - r.left - r.width / 2, y = e.clientY - r.top - r.height / 2, far = Math.hypot(x, y) / r.width * 500; return far < 70 || far > 262 ? null : (Math.round((Math.atan2(y, x) + Math.PI / 2) / (2 * Math.PI / N)) + N) % N }
  let dwell, lifted
  for (const f of files) {
    pull(f, {
      move(_, e) {
        if (lifted !== f) { lifted = f; shut?.(); if (kind !== f.dataset.kind) enter(f.dataset.kind); else point(null); holding('lift', null, [f]) }
        const i = spot(e); if (i === on) return
        clearTimeout(dwell); point(i); holding('pick', { ring: { slices } }, [i])
        if (i !== null && rings[inside(i)]) dwell = setTimeout(() => { enter(inside(i)); holding('pick', null, [null]) }, 420)
      },
      drop(_, e) {
        clearTimeout(dwell); lifted = null; const i = e.type === 'pointerup' ? spot(e) : null
        release(); if (i !== null) press(i); else point(null)
      },
    })
    f.onclick = e => { // Its own ring, and the file as it was
      shut?.(); $('.thumb', f).innerHTML = arts[f.dataset.kind]; $('.name', f).textContent = f.dataset.name; enter(f.dataset.kind)
      if (!e.detail) { svg.focus(); point(0) }
    }
  }
  /** `fresh` builds the slices again, for another ring or, with 'style', another style. */
  function draw(fresh) {
    const s = styles[style], at = i => [Math.cos, Math.sin].map(f => +(s.r * f(ang(i))).toFixed(2)) // Rounded, so no number is written like 9e-15
    const shapes = slices.map((_, i) => s.shape(i, ...at(i), i === on))
    if (fresh) {
      teller.clear(); teller.slices = slices
      svg.innerHTML = slices.map(([name, ic], i) => {
        const [x, y] = at(i), o = s.out ? [(s.r + s.out) * Math.cos(ang(i)), (s.r + s.out) * Math.sin(ang(i))] : [x, y + 19]
        const side = s.out ? Math.cos(ang(i)) > 0.3 ? 'start' : Math.cos(ang(i)) < -0.3 ? 'end' : 'middle' : 'middle'
        return `<g class="slice" data-n="${i}"><path/><svg x="${x - 13}" y="${s.out ? y - 13 : y - 25}" width="26" height="26" viewBox="0 0 24 24" class="icon">${icon(ic).replace(/<\/?svg[^>]*>/g, '')}</svg><text x="${s.out ? o[0] - (side === 'start' ? 12 : side === 'end' ? -12 : 0) : x}" y="${s.out ? o[1] + 4 : o[1]}" style="text-anchor:${side}">${name}</text></g>`
      }).join('') + `<path class="hub" d="${s.hub}"/><text class="title" y="6"></text>${kind.includes('/') ? '<path class="back" d="m4-45-7 7 7 7"/>' : ''}`; svg.ariaValueMax = String(N)
      teller.label = $('.title', svg); teller.groups = all('.slice', svg)
      svg.classList.toggle('bare', !!s.bare); svg.classList.toggle('outside', !!s.out); svg.classList.toggle('roomy', N < 8)
      if (!still()) svg.animate(fresh === 'style' ? { scale: [0.86, 1], rotate: ['-24deg', '0deg'], opacity: [0, 1] } : { scale: [0.94, 1] }, spring(...fresh === 'style' ? [0.42, 0.8] : [0.32, 0.76]))
      if (fresh === 'ring') teller.fade()
    }
    all('.slice', svg).forEach((g, i) => { g.classList.toggle('on', i === on); $('path', g).setAttribute('d', shapes[i]) })
    teller.current = on; svg.classList.toggle('lit', on !== null); if (!teller.telling) teller.name()
    svg.ariaValueText = on === null ? rings[kind][0] : slices[on][0]; svg.ariaValueNow = String((on ?? 0) + 1)
    blur.style.clipPath = `path('${shapes.concat(s.hub).join('').replace(/([MLA])([^A-Za-z]*)/g, (_, c, n) => { n = n.trim().split(/[\s,]+/).map(Number); return c + n.map((v, i) => i < n.length - 2 ? v : v + 250).join(' ') })}')`
  }
  const slice = e => e.target.closest('.slice')?.dataset.n
  let last = ''
  svg.addEventListener('pointermove', e => {
    const at = `${e.clientX} ${e.clientY}`, moved = last && at !== last; last = at // New slices under a still pointer are not pointed at
    if (e.pointerType !== 'mouse' || !moved) return
    if (e.target.closest('.hub')) { point(null); if (!teller.telling) teller.label.textContent = kind.includes('/') ? 'Back' : 'Next ring' }
    else if (slice(e)) point(+slice(e))
  })
  svg.addEventListener('pointerleave', () => { last = ''; aim(under, big, null); if (on === null) teller.name() })
  svg.addEventListener('click', e => { if (slice(e)) press(+slice(e)); else if (e.target.closest('.hub')) back() })
  svg.addEventListener('pointerdown', () => svg.classList.add('touched')); svg.addEventListener('blur', () => svg.classList.remove('touched'))
  svg.addEventListener('keydown', e => {
    svg.classList.remove('touched')
    if (/^Arrow/.test(e.key)) { e.preventDefault(); const by = /Right|Down/.test(e.key) ? 1 : -1; point(on === null ? 0 : (on + by + N) % N) }
    else if ((e.key === 'Enter' || e.key === ' ') && !e.repeat) { e.preventDefault(); if (on === null) back(); else { const was = kind; press(on); if (kind !== was) point(0) } }
    else if ((e.key === 'Escape' || e.key === 'Backspace') && kind.includes('/')) { e.preventDefault(); back(); point(0) }
  })
  const paint = c => { el.style.setProperty('--zest', c); if (on === null) point(0) } // So there is something in that colour
  el.addEventListener('change', e => {
    if (e.target.name === 'Style') { style = e.target.value; on ??= 0; draw('style') }
    if (e.target.name === 'Material') big.dataset.material = e.target.value
  })
  const any = $('[type=color]', el), swatches = all('.colours button', el)
  swatches.forEach(b => b.onclick = () => { paint(b.style.getPropertyValue('--c')); swatches.forEach(x => x.ariaPressed = String(x === b)); any.parentElement.classList.remove('on') })
  any.oninput = () => { paint(any.value); any.parentElement.style.setProperty('--c', any.value); any.parentElement.classList.add('on'); swatches.forEach(x => x.ariaPressed = 'false') }
  big.dataset.material = 'Solid'; paint('#ffab40'); draw('style')
  hand(el, async h => {
    const over = i => () => { const r = svg.getBoundingClientRect(), a = ang(i); return [r.left + r.width / 2 + r.width * 0.31 * Math.cos(a), r.top + r.height / 2 + r.height * 0.31 * Math.sin(a)] }
    for (const i of [1, 2, 3, 4]) { await h.go(over(i), i === 1 ? 620 : 420); await h.wait(160) }
    await h.tap(over(6), 560); await h.wait(700); await h.tap(svg, 420) // In to File tools, and out again
  }, true)
}

// The last ring gets the app
{
  const el = $('#end'), desk = $('.desk', el), half = new Fruit($('canvas', el), { tilt: 0.8 })
  const all4 = rings.get[1], phone = matchMedia('(max-width: 760px)')
  let n
  const fit = () => { rings.get[1] = all4.filter(([name]) => !phone.matches || name !== 'Homebrew'); n = rings.get[1].length } // No Terminal on a phone
  fit()
  const go = { Download: () => { location.href = '/download' }, Homebrew: () => copyBrew({ currentTarget: wait }), 'Source code': () => { location.href = 'https://github.com/JosTheDude/navring' }, Releases: () => { location.href = 'https://github.com/JosTheDude/navring/releases' } }
  const d = new Desk(desk, (what, ...a) => {
    if (what === 'lift') holding(what, d, a)
    else if (what === 'pick') {
      aim(half, d.ring.el, a[0], n)
      holding(what, d, a)
    } else if (what === 'done') {
      const name = d.ring.slices[a[1]][0]
      squeeze(desk, d.at, a[1], n); half.push(a[1], n); aim(half, d.ring.el, null)
      if (name === 'Download') { got(); ticked(wait) }
      else if (name !== 'Homebrew') release()
      go[name]()
    } else if (what === 'rest') { aim(half, d.ring.el, null); release() }
  }, 'get')
  phone.addEventListener('change', () => { d.reset(true); fit(); d.ring.kind = null; d.ring.show('get') })
  // The ring waits in the middle of the fruit, so there is something to drop on
  const wait = Object.assign(document.createElement('a'), { className: 'waiting', href: '/download', ariaLabel: 'Download Navring', draggable: false, innerHTML: icon('download') }); desk.prepend(wait)
  touchable(half, desk, true)
  d.meet = () => { const r = wait.getBoundingClientRect(); return { x: r.left + r.width / 2, y: r.top + r.height / 2 } }
  const lay = () => { const small = innerWidth < 761; Object.assign(half.look, { x: el.clientWidth / 2, y: small ? 462 : 600, radius: small ? 270 : 420, shade: small ? 75 : 70 }); half.draw() }
  new ResizeObserver(lay).observe(el); lay()
  hand(el, h => h.spin(half.look))
}
segs(); document.fonts.ready.then(segs)
