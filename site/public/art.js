// Pictures for the files on the desk, drawn from the shapes of the app's icon.
export const photo = `<svg viewBox="0 0 96 72"><rect width="96" height="72" fill="#8fb7e8"/><circle cx="70" cy="20" r="9" fill="#fff1dc"/><path d="M0 52 26 26l20 20 14-12 36 30v8H0z" fill="#3f6b57"/><path d="M0 62 30 44l34 20 32-10v18H0z" fill="#274a3d"/></svg>`
export const video = `<svg viewBox="0 0 96 72"><rect width="96" height="72" fill="#2a0f33"/><path d="M0 72C20 40 40 30 58 34s26 18 38 8v30z" fill="#f4622a"/><circle cx="48" cy="36" r="13" fill="#fff1dc"/><path d="m44 29 12 7-12 7z" fill="#2a0f33"/></svg>`
export const pdf = `<svg viewBox="0 0 60 76"><rect width="60" height="76" rx="2" fill="#fff"/><g fill="#c9c9ce"><rect x="9" y="22" width="42" height="3"/><rect x="9" y="30" width="38" height="3"/><rect x="9" y="38" width="42" height="3"/><rect x="9" y="46" width="24" height="3"/></g><rect x="9" y="10" width="26" height="6" fill="#2b2b2e"/><path d="M30 64c4-9 6-9 6-3s3 4 5 0 3 2 9 1" fill="none" stroke="#2f5fd0" stroke-width="1.8"/></svg>`
const audio = `<svg viewBox="0 0 72 72"><rect width="72" height="72" rx="4" fill="#e0452f"/><g stroke="#fff1dc" stroke-width="4" stroke-linecap="round"><path d="M12 32v8M20 26v20M28 18v36M36 29v14M44 14v44M52 25v22M60 32v8"/></g></svg>`
const files = [
  ['image', photo, 'Mountains.heic', { to: 'Mountains.jpg', size: '8.4 MB', small: '2.1 MB' }],
  ['video', video, 'Launch.mov', { to: 'Launch.mp4', size: '312 MB', small: '48 MB' }],
  ['audio', audio, 'Memo.m4a', { to: 'Memo.wav', size: '9.6 MB', small: '2.4 MB' }],
  ['pdf', pdf, 'Lease.pdf', { to: 'Lease.docx', size: '14 MB', small: '3.2 MB' }],
]
export const fileButtons = files.map(([kind, art, name, d]) =>
  `<button class="file ${kind}" data-kind="${kind}" data-name="${name}" data-to="${d.to}" data-size="${d.size}" data-small="${d.small}" aria-label="${name}. Drag it, or press Return to open its ring."><span class="thumb">${art}</span><span class="name">${name}</span></button>`).join('')
export const others = {
  audio,
  orange: `<svg viewBox="0 0 96 72"><rect width="96" height="72" fill="#8fb7e8"/><path d="M0 54h96v18H0z" fill="#fff1dc"/><circle cx="48" cy="40" r="22" fill="#f4622a"/><circle cx="41" cy="33" r="6" fill="#ff9a4d"/><path d="M48 19c2-9 11-12 17-10-1 7-8 12-17 10z" fill="#3f6b57"/></svg>`,
  shot: `<svg viewBox="0 0 96 72"><rect width="96" height="72" fill="#f4f1f5"/><rect x="8" y="10" width="48" height="13" rx="6.5" fill="#d9d3dd"/><rect x="40" y="29" width="48" height="13" rx="6.5" fill="#2f6fed"/><rect x="8" y="48" width="56" height="13" rx="6.5" fill="#d9d3dd"/></svg>`,
  app: `<svg viewBox="0 0 72 72"><rect width="72" height="72" rx="17" fill="#4f7fa8"/><path d="M20 48V26l16 14 16-14v22" fill="none" stroke="#fff1dc" stroke-width="6" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
}
/** The picture each kind of file starts with. */
export const arts = { image: photo, video, audio, pdf }
