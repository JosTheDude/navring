const releases = 'https://github.com/JosTheDude/navring/releases'

/** The newest disk image has its version in its name, so ask GitHub which version is the latest. */
async function newest() {
  const page = await fetch(`${releases}/latest`, { redirect: 'manual', cf: { cacheTtl: 300, cacheEverything: true } })
  const tag = page.headers.get('location')?.match(/\/tag\/v(\d+\.\d+\.\d+)$/)?.[1]
  return tag ? `${releases}/download/v${tag}/Navring-${tag}.dmg` : `${releases}/latest`
}

// Static files are served before this runs. Only /download and unknown addresses get here.
export default {
  async fetch(request) {
    if (new URL(request.url).pathname !== '/download') return new Response('Not found', { status: 404 })
    return Response.redirect(await newest().catch(() => `${releases}/latest`), 302)
  },
}
