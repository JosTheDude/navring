// Writes the About, Tools, Security and FAQ pages, the guides, the privacy policy, the terms, the sitemap and robots.txt into public/. Run it with `bun pages.js`; wrangler runs it too.
import { mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { groups } from './guides.js'
import { privacy, terms, updated } from './legal.js'
import { moves, controls, tools, online, permissions, loot, questions } from './about.js'
import { photo, video, pdf, others } from './public/art.js'
import { rings } from './public/ring.js'
import { job } from './public/jobs.js'

const site = 'https://ring.barnav.pizza', out = new URL('./public/', import.meta.url)
const home = readFileSync(new URL('index.html', out), 'utf8')
// The menu and footer come from the front page. Its #links need the front page in front of them.
const part = tag => home.match(new RegExp(`<${tag}[ >].*?</${tag}>`, 's'))[0].replaceAll('href="#top"', 'href="/"').replaceAll('href="#', 'href="/#')
// How one page turns into the next, and loading it a moment early
const swap = home.match(/<style>.*?speculationrules.*?<\/script>\n/s)[0]
const plain = s => s.replace(/<[^>]+>/g, '').replaceAll('"', '&quot;')
const addresses = ['/']

// What search engines read. Words only, and nothing that could close the script tag.
const words = s => s.replace(/<kbd>⌥<\/kbd>/g, 'Option').replace(/<kbd>⌘<\/kbd>/g, 'Command').replace(/<[^>]+>/g, '')
const facts = graph => `<script type="application/ld+json">${JSON.stringify({ '@context': 'https://schema.org', '@graph': graph }).replaceAll('<', '\\u003c')}</script>\n`

function page(path, { title, about, fruit = 'image', graph, script }, body) {
  const html = `<!doctype html>
<html lang="en" data-fruit="${fruit}">
<head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover"><meta name="darkreader-lock">
<title>${plain(title)} | Navring</title>
<meta name="description" content="${plain(about)}">
<meta property="og:title" content="${plain(title)}"><meta property="og:description" content="${plain(about)}"><meta property="og:url" content="${site}${path}"><meta property="og:image" content="${site}/icon.png">
<meta name="twitter:card" content="summary"><meta name="twitter:creator" content="@barnav"><meta name="author" content="@barnav">
<link rel="canonical" href="${site}${path}"><link rel="icon" href="/icon.png"><link rel="stylesheet" href="/desk.css"><link rel="stylesheet" href="/site.css"><link rel="stylesheet" href="/guide.css">
<link rel="modulepreload" href="/common.js"><link rel="modulepreload" href="/hand.js"><link rel="modulepreload" href="/desk.js"><link rel="modulepreload" href="/jobs.js"><link rel="modulepreload" href="/ring.js"><link rel="modulepreload" href="/fruit.js"><link rel="modulepreload" href="/icons.js">
<script type="module" src="/guide.js"></script>
${script ? `<script type="module" src="${script}"></script>\n` : ''}${swap}${graph ? facts(graph) : ''}</head>
<body>
<a class="skip" href="#main">Skip to the page</a>
${part('header').replaceAll(`href="${path.startsWith('/guides/') ? '/guides/' : path}"`, '$& aria-current="page"')}

<main id="main">
${body}
</main>
${part('footer')}
</body></html>
`
  const dir = new URL(`.${path}`, out)
  mkdirSync(dir, { recursive: true }); writeFileSync(new URL('index.html', dir), html); addresses.push(path)
}

const get = `<div class="actions"><a class="btn dark" href="/download" data-icon="download"><span class="here">Download for Mac</span><span class="away">Send to your Mac</span></a><button class="btn soft" data-brew data-icon="copy">Copy Homebrew command</button><button class="btn soft more" data-more data-icon="ellipsis" aria-label="More ways to get Navring"></button></div>`
const steps = (list, name) => `<ol class="steps" data-name="${plain(name)}">${list.map(s => `<li><label><input type="checkbox"><span class="n"></span><span>${s}</span></label></li>`).join('')}</ol>`
const tile = name => `<span class="tile" data-icon="${name}"></span>`
// The icon a slice has in the app's rings
const marks = Object.fromEntries(Object.values(rings).flatMap(([, slices]) => slices))
const mark = name => { if (!marks[name]) throw new Error(`no icon for ${name}`); return marks[name] }
Object.assign(marks, { 'Info': 'info', 'Uninstall': 'trash-2', 'Clean keyboard': 'keyboard' })
const own = { 'what-is-a-radial-menu': 'info', 'convert-without-uploading': 'lock', 'compress-a-photo': 'image', 'compress-a-video': 'play', 'mov-to-mp4': 'play', 'heic-to-jpg': 'image', 'extract-audio-from-a-video': 'music' }
const links = list => `<ul class="links">${list.map(g => `<li><a href="/guides/${g.slug}/">${tile(own[g.slug] ?? mark(g.path.at(-1) === '1920 px' || g.path[0] === 'Background' ? g.path[g.path.length > 2 ? 1 : 0] : g.path.at(-1)))}${g.short}</a></li>`).join('')}</ul>`
const art = file => /pdf/i.test(file) ? pdf : /\.mov/.test(file) ? video : /Orange/.test(file) ? others.orange : /Screenshot/.test(file) ? others.shot : /\.app/.test(file) ? others.app : photo

// Just enough colour for a few lines of Swift
const swift = code => code.split('\n').map(l => `<span class="l">${l.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/\b(static|func|guard|else|return|let)\b|\b(Int|CGPoint|CGFloat)\b|\b(\d+)\b|\b(sin|cos|position)\b/g, (m, a, b, c, d) => `<i class="${a ? 'k' : b ? 't' : c ? 'd' : 'f'}">${m}</i>`)}</span>`).join('\n')

// The four pages in the menu
const rows = (list, kind = '') => `<dl class="rows ${kind}">${list.map(([mark, t, d, more = '']) => `<div><dt>${tile(mark)}${t}</dt><dd>${d}${more}</dd></div>`).join('')}</dl>`
const ask = ([mark, q, a]) => `<details name="faq"><summary>${tile(mark)}<span>${q}</span></summary><p>${a}</p></details>`
const asked = list => ({ '@type': 'FAQPage', mainEntity: list.map(([q, a]) => ({ '@type': 'Question', name: words(q), acceptedAnswer: { '@type': 'Answer', text: words(a) } })) })
const menu = [['about', 'About', 'info'], ['tools', 'Every tool', 'layout-grid'], ['security', 'Security', 'lock'], ['faq', 'Questions', 'message-circle']]
const next = here => `<section class="more"><div><h2>Keep going.</h2><ul class="links">${menu.filter(([s]) => s !== here).map(([s, n, m]) => `<li><a href="/${s}/">${tile(m)}${n}</a></li>`).join('')}</ul></div>
  <div><h2>Get Navring.</h2><p class="lead">It's free, fully open source, and runs on macOS 14 or later.</p>${get}</div></section>`

const file = (kind, art, name, label) => `<button class="file" data-kind="${kind}" aria-label="${name}. ${label}"><span class="thumb">${art}</span><span class="name">${name}</span></button>`
const plays = {
  pickup: `<div class="desk">${file('pdf', pdf, 'Lease.pdf', 'Pick it up.')}${file('video', video, 'Launch.mov', 'Pick it up.')}${file('image', photo, 'Mountains.heic', 'Pick it up.')}</div>`,
  summon: `<div class="desk tight"></div><button class="cap" aria-label="The Option key. Hold it to open the ring."><span>⌥</span><small>option</small></button><p class="told" role="status">Press it<span data-mac>, or the real one</span></p>`,
  letgo: `<div class="desk tight"></div>${file('image', photo, 'Mountains.heic', 'Drag it onto the ring, or press Return to compress it.')}`,
}
page('/about/', { title: 'About', about: 'Navring is a ring of tools for your Mac. It opens right under your pointer with what fits the file you\'re holding, and it\'s gone once you choose.', script: '/moves.js' }, `<section class="hello"><h1>A ring, right where your pointer is.</h1>
  <p class="lead">We put all your Mac's little file jobs in one ring. It waits in the menu bar, opens with what fits the file you're holding, and it's gone once you choose.</p>
  <figure><div class="wall try" data-fruit="image" data-kind="image" data-path="Compress" data-done="Compressed|2.1 MB, was 8.4 MB"><canvas aria-hidden="true"></canvas><div class="desk">${file('image', photo, 'Mountains.heic', 'Drag it, or press Return to open its ring.')}</div></div>
  <figcaption>Go on, try it! Drag the photo onto the ring and let go on <b>Compress</b>.</figcaption></figure></section>

<section><h2>Three moves, one hand</h2><p class="lead">That's really all there is to it. Feel free to poke at these.</p>
  <div class="moves">${moves.map(([id, t, d], i) => `<div><div class="wall ${id}" data-fruit="${['pdf', 'image', 'quick'][i]}">${plays[id]}</div><h3>${t}</h3><p>${d}</p></div>`).join('')}</div></section>

<section><h2>All the controls</h2><p data-mac class="lead">Try the real keys on this page, their row lights up.</p>${rows(controls, 'answers')}</section>

<section class="row"><div class="say"><h2>Made in the open</h2></div><div><p class="lead">Navring is made by <a href="https://x.com/barnav">@barnav</a>. It's free, fully open source <a href="https://github.com/JosTheDude/navring">on GitHub</a>, and built with Apple's own frameworks and nothing else. Found a bug or have an idea? Feel free to send it our way!</p></div></section>

${next('about')}`)

page('/tools/', { title: 'Every tool', about: 'Every tool in Navring: convert, compress, trim, merge, sign and more, for images, video, audio, PDFs, files and the Mac itself.', script: '/tools.js' }, `<section class="hello"><h1>Everything in the rings.</h1><p class="lead">We made six rings: one for each kind of thing you can hold, and one for the Mac itself. Every tool has its own direction, so your hand gets to know them. Press any of them to see what it does!</p></section>
<section class="atlas"><div class="map"><div class="wall" data-fruit="image"><canvas aria-hidden="true"></canvas><div class="desk"></div>
    <div class="stops" role="group" aria-label="Which ring">${tools.map(([k, n], i) => `<button data-kind="${k}" aria-current="${!i}">${{ file: 'Files', quick: 'Quick' }[k] ?? n}</button>`).join('')}</div></div></div>
  <div>${tools.map(([k, n, list]) => `<div class="kind" data-kind="${k}" id="${k}"><h2>${n}</h2><ul>${list.map(([slice, name, text, guide, does = '', says]) => `<li data-slice="${slice}" data-does="${does || slice || name}" data-mark="${mark(does || slice || name)}"${says ? ` data-says="${plain(says)}"` : ''}>${tile(mark(does || slice || name))}<b><button>${name}</button></b><span>${text}${guide ? ` <a href="/guides/${guide}/" aria-label="Guide: ${groups.flatMap(g => g.guides).find(g => g.slug === guide).short}">Guide</a>` : ''}</span></li>`).join('')}</ul></div>`).join('')}</div></section>
${next('tools')}`)

page('/security/', { title: 'Security', about: 'Navring runs its tools entirely on your Mac. Here is every time it touches the internet, how we use permissions, and where to find the code.', fruit: 'quick', script: '/security.js' }, `<section class="hello"><h1>Your files stay put.</h1>
  <p class="lead">Navring runs its tools entirely on your Mac. No more relying on sketchy cloud convert services to keep your files safe. Want to share a link? Upload is there, but it's off until you set it up.</p>
  <figure><div class="wall" data-fruit="quick" id="offline"></div></figure></section>

<section><h2>Here's every time Navring touches the internet</h2><p class="lead">Yup, we keep it all public for you to review. Feel free to check our <a href="https://github.com/JosTheDude/navring">codebase</a> to back it up.</p>${rows(online.map(([t, d, to, sent, back, m]) => [to === 'package' ? 'refresh-cw' : to, t, d, `<div class="wire" data-sent="${plain(sent)}" data-back="${plain(back)}" data-mark="${m}"><span data-icon="laptop"></span><span class="wireway"><i></i></span><span data-icon="${to}"></span></div><div class="under"><p class="told" role="status">Curious what we send?</p><button class="push">Show me</button></div>`]))}</section>

<section><h2>Permissions information</h2><p class="lead">All permissions are fully optional and can be taken back. But if you're curious how we use them...</p>${rows(permissions.map(([t, d, on, off], i) => [['accessibility', 'monitor', 'workflow'][i], t, d, `<div class="under"><p class="told" role="status">Off until you say so.</p><button class="flick" role="switch" aria-checked="false" aria-label="${t}" data-on="${plain(on)}" data-off="${plain(off)}"><i></i></button></div>`]))}</section>

<section class="row"><div class="say"><h2>Feel free to steal the code</h2><p class="lead">Navring is fully open source, so there's nothing to hide. Read it, build it yourself, or take the parts you like for your own app.</p><p class="lead">It's all <a href="https://github.com/JosTheDude/navring">on GitHub</a> under the <a href="https://github.com/JosTheDude/navring/blob/main/LICENSE">MIT license</a>, so just keep our copyright notice with it.</p></div>
  <div class="wall" data-fruit="quick"><div class="win loot"><div class="bar"><b>RingGeometry.swift</b><button class="push" data-icon="copy">Steal it</button></div><pre tabindex="0" aria-label="The code that puts every slice in its place">${swift(loot)}</pre></div></div></section>

${next('security')}`)

page('/faq/', { title: 'Questions and answers', about: 'Is Navring free? Do my files get uploaded? How do I open the ring? Short answers about installing, using and removing Navring.', fruit: 'pdf', script: '/spin.js', graph: [asked(questions.flatMap(([, list]) => list.map(([, ...qa]) => qa)))] }, `<section class="hello"><h1>Before you ask.</h1><p class="lead">We kept the answers short. If yours isn't here, feel free to <a href="https://github.com/JosTheDude/navring/issues">ask us on GitHub</a>! Not sure what to ask? Give the lemon a spin.</p>
  <figure><div class="wall wheel" data-fruit="pdf"><canvas aria-hidden="true"></canvas><div class="desk"><button class="hubcap" aria-label="Spin for a question">Spin</button></div><div class="win answer" role="status"><b>What should I ask?</b><p>Spin the lemon and we'll pick one for you.</p></div></div></figure></section>
${questions.map(([n, list]) => `<section class="faq"><h2>${n}</h2><div>${list.map(ask).join('')}</div></section>`).join('\n')}
${next('faq')}`)

rmSync(new URL('guides', out), { recursive: true, force: true })
for (const { name, kind: usual, guides } of groups) guides.forEach((g, i) => {
  const kind = g.kind ?? usual, fruit = kind === 'app' ? 'quick' : kind, others = [1, 2, 3].map(n => guides[(i + n) % guides.length]).filter(o => o !== g)
  const way = `${g.file ? `Drag it onto the ring` : `Point at the ring`}. ${g.path.length > 1 ? `Open <b>${g.path.slice(0, -1).join('</b>, then <b>')}</b> and choose <b>${g.path.at(-1)}</b>.` : `Let go on <b>${g.path[0]}</b>.`}`
  const url = `${site}/guides/${g.slug}/`, about = `${words(g.answer)} See how with Navring, free for Mac, or Apple's own apps.`
  const graph = [
    ...(g.slug === 'what-is-a-radial-menu' ? [] : [{ '@type': 'HowTo', name: g.title, description: words(g.answer), url, tool: { '@type': 'HowToTool', name: 'Navring' }, step: g.app.map((s, n) => ({ '@type': 'HowToStep', position: n + 1, text: words(s) })) }]),
    asked(g.asks),
    { '@type': 'BreadcrumbList', itemListElement: [['Navring', `${site}/`], ['Guides', `${site}/guides/`], [g.short, url]].map(([name, item], n) => ({ '@type': 'ListItem', position: n + 1, name, item })) },
  ]
  const quick = `${g.file ? `Drag the file, press <kbd>⌥</kbd>` : `Hold <kbd>⌥</kbd> <kbd>⌘</kbd>`} and pick <b>${g.path.join('</b>, then <b>')}</b>.`
  page(`/guides/${g.slug}/`, { title: g.title, about, fruit, graph }, `<section class="ask"><div><h1>${g.title}</h1><p class="lead">${g.answer}</p>
    <div class="quick"><img src="/icon.png" alt="" width="48" height="48"><p><b>The easy way is Navring.</b> ${quick} It's free, and it all happens on your Mac.</p></div>${get}</div>
  <figure><div class="wall try" data-fruit="${fruit}" data-kind="${kind}" data-path="${plain(g.path.join('|'))}" data-done="${plain(g.done.join('|'))}"><canvas aria-hidden="true"></canvas><div class="desk">${g.file ? `<button class="file${g.pile ? ' pile' : ''}" data-kind="${kind}" aria-label="${g.file}. Drag it, or press Return to open its ring."><span class="thumb">${art(g.file)}</span><span class="name">${g.file}</span></button>` : ''}</div></div>
  <figcaption>Go on, try it here! ${way}</figcaption></figure></section>

<section class="ways"><div><h2>${g.two?.[1] ?? `${g.short} with Navring`}</h2>${steps(g.app, g.short)}<p class="catch">${g.note}</p></div>
  <div><h2>${g.two?.[0] ?? `${g.short} with Apple's own apps`}</h2>${steps(g.mac, g.short)}<p class="catch"><b>The catch.</b> ${g.limit}</p></div></section>

<section class="faq"><h2>Good to know</h2><div>${g.asks.map(qa => ask(['message-circle', ...qa])).join('')}</div></section>

<section class="more"><div><h2>More like this</h2>${links(others)}<p><a class="all" href="/guides/">All guides</a></p></div>
  <div><h2>Get Navring.</h2><p class="lead">It's free, fully open source, and runs on macOS 14 or later.</p>${get}</div></section>`)
})

page('/guides/', { title: 'Mac guides for PDFs, photos and video', about: 'How to compress, convert, merge, sign and resize files on a Mac. Short guides, with Navring or the apps you already have.' }, `<section class="index"><h1>What do you need done?</h1>
  <p class="lead">Short guides for everyday jobs on your Mac. We'll show you the easy way, plus how to do it with only Apple's apps.</p>
  <label class="find"><span data-icon="search"></span><input type="search" placeholder="Try “compress” or “heic”" aria-label="Search the guides" autocomplete="off" spellcheck="false"><kbd>/</kbd></label>
  <div class="sorts" role="group" aria-label="What do you have?">${[['pdf', 'file-text', 'A PDF'], ['image', 'image', 'A photo'], ['video', 'play', 'A video or sound'], ['quick', 'folder', 'Something else']].map(([k, m, n]) => `<button data-kind="${k}" data-fruit="${k}" aria-pressed="false" data-icon="${m}">${n}</button>`).join('')}<p data-mac>Or drop a file anywhere on this page. We only read its name!</p></div>
  <p class="none" role="status" hidden>We don't have that one yet. Feel free to <a href="https://github.com/JosTheDude/navring/issues">ask for it on GitHub</a>!</p>
  ${groups.map(g => `<div class="group" data-fruit="${g.kind}"><h2>${g.name}</h2>${links(g.guides).replace(/<li><a href="\/guides\/(.*?)\/"/g, (_, slug) => { const it = g.guides.find(x => x.slug === slug); return `<li data-find="${plain(`${it.title} ${it.short} ${it.also} ${it.answer} ${it.path.join(' ')} ${slug}`).toLowerCase()}"><a href="/guides/${slug}/"` })}</div>`).join('\n  ')}</section>`)

for (const p of [privacy, terms]) page(`/${p.slug}/`, p, `<article class="legal"><h1>${p.title}</h1><p class="lead">${p.lead}</p><p class="date">Last changed ${updated}</p>
<div class="lengths" role="group" aria-label="How much to read"><button aria-pressed="false" data-icon="type">Short version</button><button aria-pressed="true" data-icon="book-open">Full version</button><p>The full version is the one that counts.</p></div>
${p.parts.map(([m, short, h, html]) => `<div class="part"><h2>${tile(m)}${h}</h2><p class="brief">${short} <button class="whole">Read it all</button></p><div class="whole-text">${html}</div></div>`).join('\n')}</article>`)

writeFileSync(new URL('robots.txt', out), `User-agent: *\nAllow: /\n\nSitemap: ${site}/sitemap.xml\n`)
writeFileSync(new URL('sitemap.xml', out), `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${addresses.map(a => `<url><loc>${site}${a}</loc></url>`).join('\n')}
</urlset>
`)
console.log(`${addresses.length - 1} pages`)

// A slice that opens nothing and says nothing stops the build
for (const [kind, [, slices]] of Object.entries(rings)) for (const slice of slices) {
  const root = kind.split('/')[0]
  if (['get', 'app'].includes(root) || rings[`${kind}/${slice[0]}`]) continue
  const { title, detail } = job(slice, root === 'quick' ? undefined : { kind: root, name: 'A.b', to: 'A.c', size: '2 MB', small: '1 MB' }, root === 'quick' ? undefined : photo)
  if (!title || !detail || /undefined/.test(title + detail)) throw new Error(`${kind}/${slice[0]} does nothing`)
}
for (const [kind, , list] of tools) for (const [slice, name, , , does, says] of list) if (!says && !job([does || slice || name, ''], { kind: 'image', name: 'A.b', to: 'A.c', size: '2 MB', small: '1 MB' }).detail) throw new Error(`${kind}/${name} does nothing on the Tools page`)
