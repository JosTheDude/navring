// The privacy policy and terms. `bun pages.js` turns them into pages.
const repo = 'https://github.com/JosTheDude/navring'
const ask = `<a href="${repo}/issues">open an issue on GitHub</a>, or message <a href="https://x.com/barnav">@barnav</a>. Issues are public, so leave private details out of them`
export const updated = 'December 30, 2026'

export const privacy = { slug: 'privacy', title: 'Privacy policy', about: 'What Navring keeps on your Mac, the three times it goes online, and what this website sees.',
  lead: 'Navring works on your Mac. I don\'t collect anything about you, and there is no Navring server to send it to.',
  parts: [
    ['Your files', `<p>Every tool opens, changes and saves files on your Mac. Nothing you drop on the ring is sent to me or to anyone else. That includes the ones that look clever, like reading text in a scan or finding faces in a screenshot.</p>`],
    ['When the app goes online', `<p>There are three reasons, and none of them involve your files.</p>
      <dl><dt>Song lyrics</dt><dd>Only after you agree. The song's title, artist, album and length go to <a href="https://lrclib.net">LRCLIB</a> to find the words.</dd>
      <dt>A website slice's icon</dt><dd>When you add a website to the ring, Navring asks that site for its icon, once.</dd>
      <dt>Updates</dt><dd>Once a day it asks GitHub whether there is a new version. You can turn that off in Settings. It only downloads one when you choose to.</dd></dl>
      <p>Whoever answers can see your IP address, as with any website you visit. Their own privacy policies cover what they do with it.</p>`],
    ['What it keeps on your Mac', `<p>Your settings, your ring layout, a signature if you made one, and your clipboard history.</p>
      <p><b>Clipboard history is on from the start.</b> It keeps what you copy for 30 days, or as long as you choose, in a folder only your account can read. It is not encrypted. It skips anything a password manager marks as private. You can leave out certain apps, clear it, or turn it off under Settings, Clipboard.</p>`],
    ['What it asks permission for', `<p>All of these are optional, and you can take them back in System Settings.</p>
      <dl><dt>Accessibility</dt><dd>To paste from clipboard history, lock the keyboard for cleaning, and lock the screen.</dd>
      <dt>Screen Recording</dt><dd>To take screenshots.</dd>
      <dt>Automation</dt><dd>To control Music and Spotify, switch Dark Mode, and see which Finder folder is open.</dd></dl>
      <p>If you let Keep Awake run with the lid closed, it asks for your password once and adds a rule that allows two power commands. Settings, Awake removes it again.</p>`],
    ['This website', `<p>No cookies, no analytics, no ads. If you switch between light and dark, your browser remembers it, and it is never sent anywhere. The site is hosted by Cloudflare, which handles ordinary request details, such as your IP address, to deliver the page and keep it safe. See <a href="https://www.cloudflare.com/privacypolicy/">Cloudflare's policy</a>.</p>
      <p>Downloads come from GitHub, so GitHub sees that request. The same is true if you install with Homebrew.</p>`],
    ['Removing everything', `<p>With Homebrew, <code>brew uninstall --cask --zap navring</code> removes the app, its settings and its clipboard history. If you used the zip, move Navring to the Trash, then clear what it left in your Library.</p>`],
    ['Changes and questions', `<p>If this changes, the new version goes here with a new date. Older versions are in the <a href="${repo}">public code</a>. If something is unclear, ${ask}.</p>`],
  ] }

export const terms = { slug: 'terms', title: 'Terms', about: 'Navring is free and open source. What you can do with it, and what I can and can\'t promise.',
  lead: 'Navring is free, and you can do almost anything you like with it. In return, it comes as it is.',
  parts: [
    ['Using it', `<p>Use Navring at home, at work or at school, on as many Macs as you want. It costs nothing and needs no account.</p>`],
    ['The code', `<p>The app and its code are under the <a href="${repo}/blob/main/LICENSE">MIT license</a>. You can read it, change it, share it and sell it, as long as the copyright notice stays with it. If anything on this page disagrees with that license, the license wins for the app and its code.</p>`],
    ['Your files', `<p>They are yours, and so is what you make from them. Use Navring on files you have the right to open and change.</p>
      <p>It saves copies and leaves originals alone, and deleting goes to the Trash. Still, no app is perfect. Keep a backup of anything you can't replace.</p>`],
    ['Check the result', `<p>Some tools make a best guess. Share Safely can miss a face or a number. Reading a scan can get a letter wrong. A PDF turned into Word won't match exactly. Look it over before you send it or rely on it.</p>
      <p>A signature you draw is a picture. Whether it counts for a certain document depends on the document and where you live.</p>`],
    ['No promises', `<p>Navring is provided as is, without a warranty of any kind. As far as the law allows, I'm not responsible for lost files, lost time or anything else that comes from using it, or from not being able to. Nothing here takes away rights the law gives you.</p>
      <p>Apple hasn't notarized it, so macOS will ask you to confirm the first time you open it.</p>`],
    ['Updates', `<p>New versions come out when they are ready. They might change or drop a feature. Navring never installs one by itself, and you can stay on the version you have.</p>`],
    ['Other names', `<p>Navring isn't connected to Apple, Spotify, Microsoft, GitHub, Homebrew, LRCLIB or Cloudflare. Their names belong to them, and their own terms apply when you use their services.</p>`],
    ['Changes and questions', `<p>If these terms change, the new version goes here with a new date. If something is unclear, ${ask}.</p>`],
  ] }
