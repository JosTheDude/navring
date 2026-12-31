// The small windows a tool opens on the stage. What you do in one is what comes out of it.
import { $, icon, ticked } from './common.js'
import { spring, still } from './ring.js'

const LONG = 12, colours = [['Orange', '#f2600c'], ['Blue', '#2f6fed'], ['Plum', '#2a0f33'], ['White', '#ffffff']]
const all = (s, el) => [...el.querySelectorAll(s)], clamp = (v, a, b) => Math.max(a, Math.min(b, v)), s = v => `${v.toFixed(1)} s`
const add = (art, shapes) => art.replace('</svg>', `${shapes}</svg>`), size = art => art.match(/viewBox="0 0 (\d+) (\d+)"/).slice(1).map(Number)
const picks = (label, names, on = 0) => `<div class="picks" role="group" aria-label="${label}">${names.map((n, i) => `<button aria-pressed="${i === on}">${n}</button>`).join('')}</div>`
const dots = on => `<div class="picks inks" role="group" aria-label="Colour">${colours.map(([n, c], i) => `<button aria-pressed="${i === on}" aria-label="${n}" title="${n}" style="--c:${c}"></button>`).join('')}</div>`
/** One of a row of buttons is on. */
const choose = (el, then) => all('.picks button', el).forEach((b, i, row) => b.onclick = () => { row.forEach(x => x.ariaPressed = String(x === b)); then(i) })
const sheet = (el, art) => { $('.work', el).innerHTML = art; const svg = $('.work svg', el), [w, h] = size(art); svg.insertAdjacentHTML('beforeend', '<g class="made-here"></g>')
  const spot = e => { const p = new DOMPoint(e.clientX, e.clientY).matrixTransform(svg.getScreenCTM().inverse()); return [clamp(p.x, 0, w), clamp(p.y, 0, h)] }
  return { svg, w, h, spot, top: $('.made-here', svg) } }
/** Follows the pointer from a press until it lets go. */
function drag(el, start) {
  el.onpointerdown = e => {
    if (e.button) return
    const move = start(e); if (!move) return
    e.preventDefault(); el.setPointerCapture(e.pointerId); el.onpointermove = move
    el.onpointerup = el.onpointercancel = () => { el.onpointermove = null; move.end?.() }
  }
}

/** Boxes you can draw, move and pull by their corners. Crop has one. The others have as many as you like. */
function boxes(el, art, list, one, changed) {
  const { svg, w, h, spot, top } = sheet(el, art); let on = 0
  const draw = () => {
    const b = list[on], solid = list.map(r => `<rect x="${r[0]}" y="${r[1]}" width="${r[2]}" height="${r[3]}"/>`).join('')
    top.innerHTML = (one ? `<path fill="#141216" fill-opacity=".68" fill-rule="evenodd" d="M0 0h${w}v${h}H0zM${b[0]} ${b[1]}v${b[3]}h${b[2]}v${-b[3]}z"/>` : `<g fill="#161616">${solid}</g>`) +
      (b ? `<rect class="rim" x="${b[0]}" y="${b[1]}" width="${b[2]}" height="${b[3]}"/>` + [0, 1, 2, 3].map(c => `<circle class="corner" data-c="${c}" cx="${b[0] + (c & 1) * b[2]}" cy="${b[1] + (c >> 1) * b[3]}" r="${w / 44}"/>`).join('') : '')
    changed(list)
  }
  const pull = (b, c) => { // The corner across stays where it is
    const fix = [b[0] + (c & 1 ? 0 : b[2]), b[1] + (c >> 1 ? 0 : b[3])]
    return e => { const p = spot(e), q = [0, 1].map(k => { const far = p[k] >= fix[k] ? 1 : -1, end = clamp(fix[k] + far * Math.max(8, Math.abs(p[k] - fix[k])), 0, [w, h][k]); return [Math.min(end, fix[k]), Math.abs(end - fix[k])] }); b.splice(0, 4, q[0][0], q[1][0], q[0][1], q[1][1]); draw() }
  }
  drag(svg, e => {
    const p = spot(e), near = w / 11, b = list[on]
    const corner = b ? [0, 1, 2, 3].find(c => Math.hypot(p[0] - b[0] - (c & 1) * b[2], p[1] - b[1] - (c >> 1) * b[3]) < near) : undefined
    if (corner !== undefined) return pull(b, corner)
    const hit = list.findLastIndex(r => p[0] > r[0] && p[0] < r[0] + r[2] && p[1] > r[1] && p[1] < r[1] + r[3])
    if (hit >= 0) { on = hit; const r = list[hit], off = [p[0] - r[0], p[1] - r[1]]; draw(); return m => { const q = spot(m); r[0] = clamp(q[0] - off[0], 0, w - r[2]); r[1] = clamp(q[1] - off[1], 0, h - r[3]); draw() } }
    if (one) return
    let fresh; const move = m => { const q = spot(m); if (!fresh && Math.hypot(q[0] - p[0], q[1] - p[1]) > 3) { list.push([p[0], p[1], 0, 0]); on = list.length - 1; fresh = pull(list[on], 3) } fresh?.(m) }
    return move
  })
  draw()
  return { draw, undo: () => { list.splice(on, 1); on = list.length - 1; draw() }, set: b => { list[0] = b; draw() }, w, h }
}

/** A line you draw by hand, as many as you like. */
function pen(el, art, look, start, changed) {
  const { svg, spot, top } = sheet(el, art), lines = [...start], text = l => `<path d="${l.d}" fill="none" stroke="${l.c}" stroke-width="${look.width}" stroke-linecap="round" stroke-linejoin="round"/>`
  const draw = () => { top.innerHTML = lines.map(text).join(''); changed(lines) }
  drag(svg, e => { const l = { d: `M${spot(e).map(v => v.toFixed(1)).join(' ')}l.1 0`, c: look.colour }; lines.push(l); draw(); return m => { l.d += `L${spot(m).map(v => v.toFixed(1)).join(' ')}`; draw() } })
  draw()
  return { undo: () => { lines.pop(); draw() }, shapes: () => lines.map(text).join('') }
}

/** The clip laid out in time, with one or two handles. */
function strip(el, art, ends, names, changed) {
  $('.work', el).insertAdjacentHTML('beforeend', `<div class="strip"><div class="frames">${`<span>${art}</span>`.repeat(8)}</div>${ends.length > 1 ? '<i class="shade a"></i><i class="shade b"></i><div class="keep"></div>' : '<i class="head"></i>'}${names.map(n => `<button role="slider" aria-label="${n}" aria-valuemin="0" aria-valuemax="${LONG}"></button>`).join('')}</div>`)
  const bar = $('.strip', el), grips = all('button', bar)
  const set = (i, v) => { ends[i] = clamp(v, i ? ends[0] + 1 : 0.5 * (ends.length < 2), ends.length < 2 ? LONG - 0.5 : i ? LONG : ends[1] - 1); draw() }
  const draw = () => { bar.style.setProperty('--from', ends[0] / LONG); bar.style.setProperty('--to', (ends[1] ?? LONG) / LONG); if (ends.length < 2) bar.style.setProperty('--head', ends[0] / LONG); grips.forEach((g, i) => { g.ariaValueNow = ends[i].toFixed(1); g.ariaValueText = s(ends[i]) }); changed(ends) }
  grips.forEach((g, i) => {
    drag(g, e => { const r = bar.getBoundingClientRect(), off = e.clientX - r.left - ends[i] / LONG * r.width; return m => set(i, (m.clientX - r.left - off) / r.width * LONG) })
    g.onkeydown = k => { const by = { ArrowLeft: -1, ArrowDown: -1, ArrowRight: 1, ArrowUp: 1 }[k.key]; if (by) { k.preventDefault(); set(i, ends[i] + by * (k.shiftKey ? 1 : 0.2)) } }
  })
  draw(); return bar
}

const undo = '<button class="ghost undo">Undo</button>', count = '<span class="count" role="status"></span>', say = (el, t) => { $('.count', el).textContent = t }
const areas = n => `${n} ${n === 1 ? 'area' : 'areas'} covered`
const cover = (title, list, done) => ({ title, tray: count + undo, start(el, f, art) {
  const mine = list.map(b => [...b]), b = boxes(el, art, mine, false, l => { say(el, l.length ? areas(l.length) : 'Drag over what to hide'); $('.push', el).disabled = $('.undo', el).disabled = !l.length })
  $('.undo', el).onclick = b.undo
  return () => ({ title: done, detail: areas(mine.length), art: add(art, `<g fill="#161616">${mine.map(r => `<rect x="${r[0]}" y="${r[1]}" width="${r[2]}" height="${r[3]}"/>`).join('')}</g>`) })
} })

/** Every tool with a window: its title, what goes in the tray, and `start`, which gives back what saving makes. */
export const editors = {
  Crop: { title: 'Crop', tray: count + picks('Shape', ['Free', 'Square', 'Wide']), start(el, f, art) {
    const [w, h] = size(art), px = (f.kind === 'video' ? 1920 : 4032) / w, now = [[w * 0.36, h * 0.06, w * 0.58, h * 0.7]], words = () => `${Math.round(now[0][2] * px)} × ${Math.round(now[0][3] * px)}`
    const b = boxes(el, art, now, true, () => say(el, words()))
    choose(el, i => i && b.set(i === 1 ? [(w - h * 0.8) / 2, h * 0.1, h * 0.8, h * 0.8] : [w * 0.04, h / 2 - w * 0.92 * 9 / 32, w * 0.92, w * 0.92 * 9 / 16]))
    return () => ({ detail: `${words()} px`, art: art.replace(/viewBox="[^"]+"/, `viewBox="${now[0].map(v => v.toFixed(2)).join(' ')}"`) })
  } },
  Annotate: { title: 'Annotate', tray: dots(0) + undo, start(el, f, art) {
    const look = { width: 2.6, colour: colours[0][1] }, p = pen(el, art, look, [{ d: 'M56 20c0-9 8-14 16-13s14 8 12 15-10 12-18 10-11-6-10-14', c: look.colour }], l => { $('.push', el).disabled = $('.undo', el).disabled = !l.length })
    choose(el, i => { look.colour = colours[i][1] }); $('.undo', el).onclick = p.undo
    return () => ({ art: add(art, p.shapes()) })
  } },
  'Share Safely': cover('Share Safely', [[57, 7, 26, 26]], 'Safe to share'), Redact: cover('Redact', [], 'Redacted'),
  Add: { title: 'Add background', tray: dots(0), start(el, f, art) {
    const paint = i => art.replace(/<rect[^>]*fill="#8fb7e8"\/>/, `<rect width="96" height="72" fill="${colours[i][1]}"/>`).replace(/<circle.*?\/>/, ''); let on = 0
    const draw = i => { on = i; $('.work', el).innerHTML = paint(i) }; choose(el, draw); draw(0)
    return () => ({ detail: `${colours[on][0]}, saved as a new file`, art: paint(on) })
  } },
  Compress: { title: 'Compress', tray: count, start(el, f, art) {
    const was = parseFloat(f.size), at = q => { const v = was * (0.06 + 0.8 * (q / 100) ** 1.6); return `${v < 10 ? v.toFixed(1) : Math.round(v)} MB` }
    $('.work', el).innerHTML = `${art}<label class="amount seek"><span>Smaller</span><input type="range" min="0" max="100" value="40" aria-label="Quality"><span>Sharper</span></label>`
    const q = $('input', el), draw = () => { say(el, `${f.size} to ${at(q.value)}`); q.style.setProperty('--done', `${q.value}%`); q.ariaValueText = at(q.value) }; q.oninput = draw; draw()
    return () => ({ detail: `${at(q.value)}, was ${f.size}` })
  } },
  Trim: { title: 'Trim', tray: count, start(el, f, art) {
    const ends = [2, 9.4]; $('.work', el).innerHTML = art; strip(el, art, ends, ['Start', 'End'], () => say(el, `${s(ends[1] - ends[0])} selected`))
    return () => ({ detail: `${s(ends[1] - ends[0])} kept of ${LONG} s` })
  } },
  Split: { title: 'Split', tray: count, start(el, f, art) {
    if (f.kind === 'pdf') return pages(el, 'Press the last page of the first file', 'halve')
    const ends = [5]; $('.work', el).innerHTML = art; strip(el, art, ends, ['Cut'], () => say(el, `${s(ends[0])} and ${s(LONG - ends[0])}`))
    return () => ({ detail: `${s(ends[0])} and ${s(LONG - ends[0])}` })
  } },
  Speed: { title: 'Speed', tray: count + picks('Speed', ['0.5×', '1.25×', '1.5×', '2×'], 2), start(el, f, art) {
    const rates = [0.5, 1.25, 1.5, 2]; let rate = 1.5; $('.work', el).innerHTML = art; const bar = strip(el, art, [0], [], () => {}), words = () => `Now ${s(LONG / rate)}`
    const run = still() ? null : $('.head', bar).animate({ left: ['0%', '100%'] }, { duration: 4000, iterations: Infinity }) // You see the speed, not only read it
    const set = i => { rate = rates[i]; run?.updatePlaybackRate(rate); say(el, words()) }; choose(el, set); set(2)
    return () => ({ title: rate < 1 ? 'Slowed down' : 'Sped up', detail: `${LONG} s is now ${s(LONG / rate)}` })
  } },
  Organize: { title: 'Organize pages', tray: count, start: el => pages(el, 'Press a page to put it first', 'order') },
  Sign: { title: 'Sign', tray: '<span>Draw on the page</span>' + undo, start(el, f, art) {
    const blank = art.replace(/<path d="M30 64[^>]*>/, '<path d="M9 66h42" stroke="#c9c9ce"/>'), p = pen(el, blank, { width: 1.3, colour: '#2f5fd0' }, [{ d: 'M14 63c4-9 7-10 6-3s3 4 5 0 4 2 8-1 5-5 6-2-1 4 2 4 4-2 7-3', c: '#2f5fd0' }], l => { $('.push', el).disabled = $('.undo', el).disabled = !l.length })
    $('.undo', el).onclick = p.undo
    return () => ({ art: add(blank, p.shapes()) })
  } },
  Rename: { title: 'Rename', save: 'Rename', tray: count, start(el, f, art) {
    $('.work', el).innerHTML = `${art}<label class="rename"><input maxlength="18" spellcheck="false" autocomplete="off" aria-label="New name" value="${f.stem}"><span>${f.ext}</span></label>`
    const field = $('input', el), name = () => field.value.trim() + f.ext, look = () => { $('.push', el).disabled = !field.value.trim(); say(el, name() === f.name ? 'Type a new name' : `Was ${f.name}`) }
    field.oninput = look; field.onkeydown = e => { if (e.key === 'Enter') $('.push', el).click() }; look()
    return () => ({ detail: `Now it's ${name()}`, called: name() })
  } },
  Clipboard: { title: 'Clipboard', save: 'Paste', tray: count, start(el) {
    const kept = [['file-text', 'Two lemons, flour, butter, a bag of ice', 'Notes, an hour ago'], ['link', 'github.com/JosTheDude/navring', 'Safari, 2 hours ago'], ['palette', '#f2600c', 'Colour picker, this morning'], ['file-text', 'See you at the station at six', 'Messages, yesterday']]; let on = 0
    $('.work', el).innerHTML = `<div class="picks kept" role="group" aria-label="What you copied">${kept.map(([i, t], n) => `<button aria-pressed="${!n}">${icon(i)}<span>${t}</span></button>`).join('')}</div>`
    const set = i => { on = i; say(el, kept[i][2]) }; choose(el, set); set(0); all('.kept button', el).forEach(b => b.ondblclick = () => $('.push', el).click())
    return () => ({ detail: kept[on][1] })
  } },
}
/** Four little pages, to put in order or to cut in two. */
function pages(el, hint, what) {
  $('.work', el).innerHTML = `<div class="leaves ${what}">${[1, 2, 3, 4].map(n => `<button aria-label="Page ${n}"><i></i><i></i><i></i><b>${n}</b></button>`).join('')}</div>`
  const leaves = all('.leaves button', el); let order = [0, 1, 2, 3], at = 1
  const draw = () => leaves.forEach((b, i) => { const n = order.indexOf(i); b.style.setProperty('--n', n); b.classList.toggle('after', what === 'halve' && i > at) })
  const words = () => what === 'halve' ? `${at + 1} and ${3 - at} ${at === 2 ? 'page' : 'pages'}` : `Now ${order.map(i => i + 1).join(', ')}`
  leaves.forEach((b, i) => { if (what === 'halve' && i === 3) b.disabled = true; b.onclick = () => { if (what === 'halve') at = i; else order = [i, ...order.filter(x => x !== i)]; draw(); say(el, words()) } })
  draw(); say(el, hint)
  return () => ({ detail: words() })
}

/** Opens a tool's window over the point `at`. `end` hears what was made, or nothing if it was closed. Returns a way to close it. */
export function edit(where, at, name, file, art, end) {
  const tool = editors[name], dot = file?.name.lastIndexOf('.'), f = file && { ...file, stem: file.name.slice(0, dot), ext: file.name.slice(dot) }
  const el = Object.assign(document.createElement('div'), { className: 'win tool-win', tabIndex: -1, innerHTML: `<div class="bar"><button class="shut" aria-label="Close"></button><i></i><i></i><b>${tool.title}</b>${f ? `<span>${f.name}</span>` : ''}</div><div class="work"></div><div class="tray">${tool.tray}<button class="push">${tool.save ?? 'Save copy'}</button></div>` })
  el.setAttribute('role', 'dialog'); el.ariaLabel = tool.title
  where.append(el)
  const save = tool.start(el, f, art), w = el.offsetWidth, h = el.offsetHeight
  const left = clamp(at.x - w / 2, 12, where.offsetWidth - w - 12), top = Math.max(64, Math.min(at.y - h / 2, where.offsetHeight - h - 68))
  Object.assign(el.style, { left: `${left}px`, top: `${top}px`, transformOrigin: `${at.x - left}px ${at.y - top}px` }) // It grows out of the ring's middle
  const quiet = still()
  el.animate(quiet ? { opacity: [0, 1] } : { scale: [0.3, 1] }, quiet ? 150 : spring(0.42, 0.8)); if (!quiet) el.animate({ opacity: [0, 1] }, 120)
  let over = false
  const close = made => {
    if (over) return; over = true; el.inert = true
    el.animate({ opacity: [1, 0], scale: [1, quiet ? 1 : made ? 0.3 : 0.92] }, { duration: made ? 200 : 130, easing: 'ease-in', fill: 'forwards' }).finished.then(() => el.remove())
    end(made)
  }
  $('.shut', el).onclick = () => close()
  el.onkeydown = e => { if (e.key === 'Escape') { e.stopPropagation(); close() } }
  const push = $('.push', el)
  push.onclick = () => { if (el.saving) return; el.saving = true; const made = save(); ticked(push); setTimeout(() => close(made), quiet ? 300 : 560) }
  const field = $('.rename input', el); if (field) { field.focus({ preventScroll: true }); field.select() } else el.focus({ preventScroll: true })
  return () => close()
}
