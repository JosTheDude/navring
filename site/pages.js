// Writes the guides, the privacy policy, the terms, the sitemap and robots.txt into public/. Run it with `bun pages.js`; wrangler runs it too.
import { mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { groups } from './guides.js'
import { privacy, terms, updated } from './legal.js'
import { photo, video, pdf, others } from './public/art.js'

const site = 'https://ring.barnav.pizza', out = new URL('./public/', import.meta.url)
const home = readFileSync(new URL('index.html', out), 'utf8')
// The menu and footer come from the front page. Its #links need the front page in front of them.
const part = tag => home.match(new RegExp(`<${tag}[ >].*?</${tag}>`, 's'))[0].replaceAll('href="#top"', 'href="/"').replaceAll('href="#', 'href="/#')
const plain = s => s.replace(/<[^>]+>/g, '').replaceAll('"', '&quot;')
const addresses = ['/']

// What search engines read. Words only, and nothing that could close the script tag.
const words = s => s.replace(/<kbd>⌥<\/kbd>/g, 'Option').replace(/<kbd>⌘<\/kbd>/g, 'Command').replace(/<[^>]+>/g, '')
const facts = graph => `<script type="application/ld+json">${JSON.stringify({ '@context': 'https://schema.org', '@graph': graph }).replaceAll('<', '\\u003c')}</script>\n`

function page(path, { title, about, fruit = 'image', graph }, body) {
  const html = `<!doctype html>
<html lang="en" data-fruit="${fruit}">
<head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>${plain(title)} | Navring</title>
<meta name="description" content="${plain(about)}">
<meta property="og:title" content="${plain(title)}"><meta property="og:description" content="${plain(about)}"><meta property="og:url" content="${site}${path}"><meta property="og:image" content="${site}/icon.png">
<meta name="twitter:card" content="summary"><meta name="twitter:creator" content="@barnav"><meta name="author" content="@barnav">
<link rel="canonical" href="${site}${path}"><link rel="icon" href="/icon.png"><link rel="stylesheet" href="/desk.css"><link rel="stylesheet" href="/site.css"><link rel="stylesheet" href="/guide.css">
<link rel="modulepreload" href="/common.js"><link rel="modulepreload" href="/desk.js"><link rel="modulepreload" href="/ring.js"><link rel="modulepreload" href="/fruit.js"><link rel="modulepreload" href="/icons.js">
<script type="module" src="/guide.js"></script>
${graph ? facts(graph) : ''}</head>
<body>
<a class="skip" href="#main">Skip to the page</a>
${part('header')}

<main id="main">
${body}
</main>
${part('footer')}
</body></html>
`
  const dir = new URL(`.${path}`, out)
  mkdirSync(dir, { recursive: true }); writeFileSync(new URL('index.html', dir), html); addresses.push(path)
}

const get = `<div class="actions"><a class="btn dark" href="/download" data-icon="download">Download for Mac</a><button class="btn soft" data-brew data-icon="copy">Copy Homebrew command</button></div>`
const steps = (list, name) => `<ol class="steps" data-name="${plain(name)}">${list.map(s => `<li><label><input type="checkbox"><span class="n"></span><span>${s}</span></label></li>`).join('')}</ol>`
const links = list => `<ul class="links">${list.map(g => `<li><a href="/guides/${g.slug}/">${g.short}</a></li>`).join('')}</ul>`
const art = file => /pdf/i.test(file) ? pdf : /\.mov/.test(file) ? video : /Orange/.test(file) ? others.orange : /Screenshot/.test(file) ? others.shot : /\.app/.test(file) ? others.app : photo

rmSync(new URL('guides', out), { recursive: true, force: true })
for (const { name, kind: usual, guides } of groups) guides.forEach((g, i) => {
  const kind = g.kind ?? usual, fruit = kind === 'app' ? 'quick' : kind, others = [1, 2, 3].map(n => guides[(i + n) % guides.length]).filter(o => o !== g)
  const way = `${g.file ? `Drag it onto the ring` : `Point at the ring`}. ${g.path.length > 1 ? `Open <b>${g.path.slice(0, -1).join('</b>, then <b>')}</b> and choose <b>${g.path.at(-1)}</b>.` : `Let go on <b>${g.path[0]}</b>.`}`
  const url = `${site}/guides/${g.slug}/`, about = `${words(g.answer)} See how with Navring, free for Mac, or Apple's own apps.`
  const graph = [
    ...(g.slug === 'what-is-a-radial-menu' ? [] : [{ '@type': 'HowTo', name: g.title, description: words(g.answer), url, tool: { '@type': 'HowToTool', name: 'Navring' }, step: g.app.map((s, n) => ({ '@type': 'HowToStep', position: n + 1, text: words(s) })) }]),
    { '@type': 'FAQPage', mainEntity: g.asks.map(([q, a]) => ({ '@type': 'Question', name: words(q), acceptedAnswer: { '@type': 'Answer', text: words(a) } })) },
    { '@type': 'BreadcrumbList', itemListElement: [['Navring', `${site}/`], ['Guides', `${site}/guides/`], [g.short, url]].map(([name, item], n) => ({ '@type': 'ListItem', position: n + 1, name, item })) },
  ]
  const quick = `${g.file ? `Drag the file, press <kbd>⌥</kbd>` : `Hold <kbd>⌥</kbd> <kbd>⌘</kbd>`} and pick <b>${g.path.join('</b>, then <b>')}</b>.`
  page(`/guides/${g.slug}/`, { title: g.title, about, fruit, graph }, `<section class="ask"><div><h1>${g.title}</h1><p class="lead">${g.answer}</p>
    <div class="quick"><img src="/icon.png" alt="" width="48" height="48"><p><b>The easy way is Navring.</b> ${quick} It's free, and your files stay on your Mac.</p></div>${get}</div>
  <figure><div class="wall try" data-fruit="${fruit}" data-kind="${kind}" data-path="${plain(g.path.join('|'))}" data-done="${plain(g.done.join('|'))}"><canvas aria-hidden="true"></canvas><div class="desk">${g.file ? `<button class="file${g.pile ? ' pile' : ''}" data-kind="${kind}" aria-label="${g.file}. Drag it, or press Return to open its ring."><span class="thumb">${art(g.file)}</span><span class="name">${g.file}</span></button>` : ''}</div></div>
  <figcaption>Try it here. ${way}</figcaption></figure></section>

<section class="ways"><div><h2>${g.two?.[1] ?? `${g.short} with Navring`}</h2>${steps(g.app, g.short)}<p class="catch">${g.note}</p></div>
  <div><h2>${g.two?.[0] ?? `${g.short} with Apple's own apps`}</h2>${steps(g.mac, g.short)}<p class="catch"><b>The catch.</b> ${g.limit}</p></div></section>

<section class="faq"><h2>Good to know.</h2><div>${g.asks.map(([q, a]) => `<details name="faq"><summary>${q}</summary><p>${a}</p></details>`).join('')}</div></section>

<section class="more"><div><h2>${name}, continued.</h2>${links(others)}<p><a class="all" href="/guides/">All guides</a></p></div>
  <div><h2>Get Navring.</h2><p class="lead">Free and open source, for macOS 14 or later.</p>${get}</div></section>`)
})

page('/guides/', { title: 'Mac guides for PDFs, photos and video', about: 'How to compress, convert, merge, sign and resize files on a Mac. Short guides, with Navring or the apps you already have.' }, `<section class="index"><h1>What do you need done?</h1>
  <p class="lead">Short guides for everyday jobs on a Mac. Each one has the easy way, and the way with only Apple's apps.</p>
  <label class="find"><span data-icon="search"></span><input type="search" placeholder="Try “compress” or “heic”" aria-label="Search the guides" autocomplete="off" spellcheck="false"><kbd>/</kbd></label>
  <p class="none" role="status" hidden>Nothing for that yet. <a href="https://github.com/JosTheDude/navring/issues">Ask for a guide on GitHub</a>.</p>
  ${groups.map(g => `<div class="group" data-fruit="${g.kind}"><h2>${g.name}</h2>${links(g.guides).replace(/<li><a href="\/guides\/(.*?)\/"/g, (_, slug) => { const it = g.guides.find(x => x.slug === slug); return `<li data-find="${plain(`${it.title} ${it.short} ${it.also} ${it.answer} ${it.path.join(' ')} ${slug}`).toLowerCase()}"><a href="/guides/${slug}/"` })}</div>`).join('\n  ')}</section>`)

for (const p of [privacy, terms]) page(`/${p.slug}/`, p, `<article class="legal"><h1>${p.title}</h1><p class="lead">${p.lead}</p><p class="date">Last changed ${updated}</p>
${p.parts.map(([h, html]) => `<h2>${h}</h2>${html}`).join('\n')}</article>`)

writeFileSync(new URL('robots.txt', out), `User-agent: *\nAllow: /\n\nSitemap: ${site}/sitemap.xml\n`)
writeFileSync(new URL('sitemap.xml', out), `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${addresses.map(a => `<url><loc>${site}${a}</loc></url>`).join('\n')}
</urlset>
`)
console.log(`${addresses.length - 1} pages`)
