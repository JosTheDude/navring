// The privacy policy and terms. `bun pages.js` turns them into pages.
const repo = 'https://github.com/JosTheDude/navring'
const ask = `<a href="${repo}/issues">open an issue on GitHub</a>, or message <a href="https://x.com/barnav">@barnav</a>. Issues are public, so leave private details out of them`
export const updated = 'December 31, 2026'

export const privacy = { slug: 'privacy', title: 'Privacy policy', about: 'What Navring keeps on your Mac, every time it touches the internet, and what this website sees.',
  lead: 'Navring runs its tools entirely on your Mac. We don\'t collect anything about you, and we don\'t even have a Navring server to send it to.',
  parts: [
    ['lock', 'Nothing you drop on the ring leaves your Mac, unless you set up Upload and pick it.', 'Your files', `<p>Every tool opens, changes and saves files on your Mac. Nothing you drop on the ring is sent to us, ever. The one tool that sends files anywhere is Upload. It's off until you choose a host, and it only sends the files you pick it for. Everything else stays here. Yup, that includes the clever stuff, like reading text in a scan or finding faces in a screenshot.</p>`],
    ['globe', 'Four times: song lyrics if you say yes, a website slice\'s icon, version checking, and files you choose to upload.', 'Every time Navring touches the internet', `<p>There are only four, and only Upload involves your files.</p>
      <dl><dt>Song lyrics</dt><dd>Only if you say yes. We send the song's title, artist, album and length to <a href="https://lrclib.net">LRCLIB</a> to find the words.</dd>
      <dt>A website slice's icon</dt><dd>When you add a website to the ring, we ask that site for its icon, just once.</dd>
      <dt>Upload</dt><dd>Off until you set it up. When you pick Upload, the files and their names go straight to the host you chose: Hack Club CDN, Litterbox or your own. We ask first, unless you turn that off. Anyone with the link can open the file, and hidden details, like where a photo was taken, stay in it. To take a file down, go to that host.</dd>
      <dt>Version checking</dt><dd>We ask GitHub once a day whether there's a new version. You can turn that off in Settings, and it only downloads one when you choose to.</dd></dl>
      <p>Whoever answers can see your IP address, as with any website you visit. Their own privacy policies cover what they do with it.</p>`],
    ['hard-drive', 'Settings, your ring, a signature if you made one, and 30 days of clipboard history. That history isn\'t encrypted, and you can turn it off.', 'What we keep on your Mac', `<p>Your settings, your ring layout, a signature if you made one, and your clipboard history. If you add a key for Upload, it goes in your Keychain.</p>
      <p><b>Clipboard history is on from the start.</b> We keep what you copy for 30 days, or as long as you choose, in a folder only your account can read. It isn't encrypted. We skip anything a password manager marks as private, and you can leave out certain apps, clear it, or turn it off under Settings, Clipboard.</p>`],
    ['key-round', 'All optional. Take them back whenever you like.', 'Permissions information', `<p>All permissions are fully optional, and you can take them back in System Settings.</p>
      <dl><dt>Accessibility</dt><dd>To paste from clipboard history, lock the keyboard for cleaning, and lock the screen.</dd>
      <dt>Screen Recording</dt><dd>To take screenshots.</dd>
      <dt>Automation</dt><dd>To control Music and Spotify, flip Dark Mode, lock the screen, and see what you have open or selected in Finder.</dd></dl>
      <p>If you let Keep Awake run with the lid closed, we ask for your password once and add a rule that allows two power commands, nothing else. Settings, Awake removes it again.</p>`],
    ['monitor', 'No cookies, no analytics, no ads.', 'This website', `<p>No cookies, no analytics, no ads. If you switch between light and dark, your browser remembers it, and it is never sent anywhere. The site is hosted by Cloudflare, which handles ordinary request details, such as your IP address, to deliver the page and keep it safe. See <a href="https://www.cloudflare.com/privacypolicy/">Cloudflare's policy</a>.</p>
      <p>Downloads come from GitHub, so GitHub sees that request. The same is true if you install with Homebrew.</p>`],
    ['trash-2', 'One Homebrew command removes the lot, or move Navring to the Trash and clear your Library.', 'Removing everything', `<p>With Homebrew, <code>brew uninstall --cask --zap navring</code> removes the app, its settings and its clipboard history. If you downloaded it here, move Navring to the Trash, then clear what it left in your Library. A key for Upload stays in your Keychain until you save an empty one in Settings, Upload, so do that first.</p>`],
    ['message-circle', 'We\'ll put changes here with a new date. Questions? Just ask.', 'Changes and questions', `<p>If this changes, we'll put the new version here with a new date. Older versions are in our <a href="${repo}">public code</a>. If something is unclear, ${ask}.</p>`],
  ] }

export const terms = { slug: 'terms', title: 'Terms', about: 'Navring is free and open source. What you can do with it, and what we can and can\'t promise.',
  lead: 'Navring is free, and you can do almost anything you like with it. The one catch is that it comes as it is.',
  parts: [
    ['heart', 'Use it anywhere, on as many Macs as you want. It\'s free.', 'Using it', `<p>Feel free to use Navring at home, at work or at school, on as many Macs as you want. It costs nothing, and there's no account to make.</p>`],
    ['code', 'It\'s MIT. Feel free to steal it, just keep the copyright notice.', 'The code', `<p>The app and its code are under the <a href="${repo}/blob/main/LICENSE">MIT license</a>. Feel free to read it, change it, share it or sell it, as long as the copyright notice stays with it. If anything on this page disagrees with that license, the license wins for the app and its code.</p>`],
    ['folder', 'They\'re yours. Keep a backup of anything you can\'t replace.', 'Your files', `<p>They're yours, and so is whatever you make from them. Just use Navring on files you have the right to open and change.</p>
      <p>We save copies and leave your originals alone, and deleting goes to the Trash. No app is perfect though, so keep a backup of anything you can't replace.</p>`],
    ['eye', 'We can miss things, so give it a look before you send it.', 'Check the result', `<p>Some of our tools make a best guess. Share Safely can miss a face or a number. Reading a scan can get a letter wrong. A PDF turned into Word won't match exactly. So give it a look before you send it or rely on it.</p>
      <p>A signature you draw is a picture. Whether it counts for a certain document depends on the document and where you live.</p>`],
    ['scale', 'It comes as is, without a warranty.', 'No promises', `<p>Navring is provided as is, without a warranty of any kind. As far as the law allows, we're not responsible for lost files, lost time or anything else that comes from using it, or from not being able to. Nothing here takes away rights the law gives you.</p>
      <p>We haven't had it notarized by Apple, so macOS will ask you to confirm the first time you open it.</p>`],
    ['refresh-cw', 'Nothing installs without you.', 'Updates', `<p>New versions come out when they're ready, and they might change or drop a feature. Updates always run by you first, and you're free to stay on the version you have.</p>`],
    ['info', 'We\'re not connected to Apple or anyone else we mention.', 'Other names', `<p>We're not connected to Apple, Spotify, Microsoft, GitHub, Homebrew, LRCLIB or Cloudflare. Their names belong to them, and their own terms apply when you use their services.</p>`],
    ['message-circle', 'We\'ll put changes here with a new date. Questions? Just ask.', 'Changes and questions', `<p>If these terms change, we'll put the new version here with a new date. If something is unclear, ${ask}.</p>`],
  ] }
