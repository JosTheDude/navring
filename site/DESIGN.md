# Navring site design

The look: half a citrus sits on a calm, flat colour like a turntable. It is a real 3D shape with dithered shading, like a two-colour print. The app's own ring floats above it and really works. A black island at the top is the menu. It grows downward like jelly to say what is happening, in one solid shape with the menu on top.

## Fruit and dither

- Drawn in WebGL (`fruit.js`). Without WebGL it is a flat disc.
- Dither: an 8 by 8 Bayer pattern in 2px squares, 1.5px on a phone. Only flat colours from the fruit's own row below, plus Pith `#fff1d6` and shadow `#331229`. Outlines are always smooth.
- Leans back 0.86 radians in the opening, 0.8 at the end, 0.42 behind the styles.
- The ring leans back 10 degrees, has a 5px black edge, and drops a dithered shadow on the fruit.
- Coloured walls have the same dither rising 300px from the bottom, from flesh to wall.
- Text never sits on the fruit.

## Colour

| Name | Value | Used for |
| --- | --- | --- |
| Plum | `#2a0f33` | Text, dark buttons |
| Plum, soft | `#6b5670` | Body text on white |
| Cream | `#fff1dc` | Pith, text on plum |
| White | `#ffffff` | Page after the opening |
| Island | `#000000` | The island only |
| Ring | `#161616`, edge `#3a3a3a` | The ring, and app windows |
| App window | `#1e1e1e`, title bar and tray the same, edge `#3a3a3a` | The app pieces you can play with |
| Controls | `#48484b`, `#4a4a4e` chosen, `#333336` keys, `#101010` wells, `#29292b` to `#2f2f2f` hover and lines | Inside app windows |
| Window text | `#e6e6e6`, quiet `#a9a5ac`, `#c9c9c9` | Inside app windows |
| Main button in a window | `#e8e8e8` with `#161616` text | One per window |
| Message blue | `#2f6fed` | Chat bubble, ink |
| Button hover | `#46204f` | Dark buttons |
| Lines on white | `#e3dfe5` | Questions |
| Link | `#c23a0a` | Links on white |
| Focus | `#2f6fed`, 3px. Plum on fruit and coloured walls | Keyboard focus |

Each ring has a fruit. The accent (`--zest`) follows it everywhere.

| Ring | Fruit | Wall | Rind | Flesh | Accent |
| --- | --- | --- | --- | --- | --- |
| Images | Orange | `#ffb42e` | `#f2600c` | `#ff8c1f` | `#ffab40` |
| Video | Grapefruit | `#ffbe93` | `#f0784a` | `#ff6f61` | `#ff8f7d` |
| Audio | Blood orange | `#ff9d86` | `#c9301f` | `#f26450` | `#ff8a6b` |
| PDF | Lemon | `#ffec8a` | `#f2b600` | `#ffd52e` | `#ffdc4a` |
| Quick | Lime | `#d9f08a` | `#4f9a22` | `#9fd43a` | `#b6e34f` |

### Dark

The lights go down and the fruit stays lit. A deep plum page, wine-dark walls, fruit at full brightness. Never grey, never plain black, never an inverted page.

| Name | Light | Dark |
| --- | --- | --- |
| Page | `#ffffff` | `#1d0c24` |
| Text | Plum | Cream |
| Body text | `#6b5670` | `#bfaac4` |
| Lines | `#e3dfe5` | `#412a4b` |
| Quiet surface, hover | `#f4f1f5`, `#e9e4eb` | `#2e1838`, `#3e244a` |
| Link | `#c23a0a` | `#ff9d5c` |
| Main button | Plum with cream text | The ring's accent with plum text |
| Second button on a wall, hover | `rgb(255 250 240 / .72)`, `#fffaf0` | `rgb(255 241 220 / .14)`, `/ .24` |
| Edge round black pieces | none | 1px `rgb(255 241 220 / .16)` |
| Focus | `#2f6fed` | `#7ba7ff` on the page, cream on walls |
| Wall: images, video, audio, PDF, quick | as above | `#421322`, `#4a182b`, `#430d1a`, `#3b2510`, `#1c3018` |
| Dither rising up a wall | Flesh | 55% rind, 45% wall |

- Light is the default, whatever the Mac uses. The sun and moon button in the menu switches it, and the last row of the phone menu does the same. The choice stays in the browser.
- Every page has `<meta name="darkreader-lock">`, so the Dark Reader extension doesn't recolour a site that has its own dark look.
- The new look spreads out in a circle from the button, 560ms. With reduced motion it changes at once.
- It is set in the head of each page, before anything shows, so there is never a white flash.
- App windows, the ring, the island and drawings are the same in both. Paper stays white with plum text.
- File names that lie on the fruit get a plum backing, `rgb(29 12 36 / .8)`.

Drawings (the photo, film, orange, album covers, paper) use their own flat colours. They never appear on text or controls.

## Type

The Mac's own font (`-apple-system`), so the page and the app match. No web font.

| Use | Size | Weight | Line height | Letter spacing |
| --- | --- | --- | --- | --- |
| Page headline | `clamp(44px, 6.7vw, 112px)` | 700 | 1 | -0.042em |
| Opening headlines | `clamp(54px, 8vw, 132px)` | 700 | 1 | -0.042em |
| Section headline | `clamp(34px, 4.4vw, 60px)` | 700 | 1.03 | -0.042em |
| Opening and closing text | 23px, phone 18px. Facts line 16px, phone 14px | 500 | 1.4 | -0.012em |
| Lead text | 20px, phone 17 to 18px | 500 on fruit, 400 on white | 1.4 to 1.5 | -0.012em |
| Small heading | 34px beside a picture (30px on a phone), 26px under one | 700 | 1.2 | -0.02em |
| Lists, questions | 17 to 19px | 400 to 600 | 1.5 | -0.012em |
| App windows | 15px, quiet 13 to 14px | 400 to 600 | 1.4 | -0.01em |
| Ring labels (hidden when the ring is under 300px, with bigger icons instead) | 12px and up | 600 | 1 | 0 |
| Ring middle | 14px and up | 600 | 1 | 0 |
| Button | 17px | 600 | 1 | -0.01em |
| Island | 14px, result title 15px | 500 to 600 | 1.35 | -0.01em |

## Space and shape

- Steps: 4, 8, 12, 18, 24, 40, 64, 100, 160px. Page width 1160px, 24px at the sides.
- Inside app windows: 2 to 16px in small steps, like the app.
- Coloured walls: 460px tall, 440px in the grids, 740px for the styles, 860px for the last one. Padding 36px, 16px on a phone.
- Corners: island 22px, buttons 24px (a full pill), walls 32px and 22px on a phone, app windows 16px, rows and pictures 10px, controls 7px, keycaps 6px.
- Shadows, tinted plum: island `0 8px 24px / .24`, app windows `0 18px 40px / .28`.

## Motion

Springs copy SwiftUI's `spring(response, damping)`.

| What | Value |
| --- | --- |
| Island changes shape | spring 0.42, 0.78 |
| The island grows down for a message, and goes back | height spring 0.5, 0.58, width the island's spring / the island's spring |
| Fruit turns | tied to the scroll, one eighth of a turn per stop, resting for half of the way |
| Fruit colour | blends with the same scroll |
| The page steps back into an iMac | tied to the scroll, over 70% of a screen after the last stop, eased at both ends |
| Headlines change | 20px up and a fade, 360ms in, 200ms out |
| Fruit leans toward the chosen slice, rocks on a drop | spring, at most about 6 degrees |
| Ring opens / closes | spring 0.32, 0.76 / 130ms ease-out |
| A picked slice jumps out | 260ms `cubic-bezier(.2,.74,.26,1)` |
| Hover and press | 140 to 160ms, press shrinks to 0.96 |
| App pieces snap (chosen button, music tab, windows) | spring 0.3, 0.82 |
| The stack | one riffle when it comes into view, each card up 14px, 70ms apart. Folds with spring 0.62, 0.84. The open card leans up to 2.5 degrees to the pointer |
| A file in a card | turns over for Convert, squashes for Compress, dashes for Speed, hops for the rest. Spring 0.42, 0.62 |
| Share Safely scan | 1100ms, once when it comes into view |
| Signature draws | 1700ms with the hand, 1200ms for Sign for me |
| Background wipes away | 1100ms with the hand, 700ms for a new colour |
| The hand | comes in from below right in 260ms, moves for 420 to 900ms, presses to 0.84 with a white ring, gone in 200ms. Starts 280ms after the last scroll |
| Laptop lid | 620ms `cubic-bezier(.5,0,.12,1)` |
| Rows, pages and questions move | 280 to 340ms |
| Ring's middle ticks | 400ms round, 220ms tick, gone after 2000ms |
| Result flies to the island | 640ms after the press, for 620ms |
| Island progress ring | 500ms, then a 220ms tick |
| A stop drops its file | 900ms after the ring is ready, once per stop |
| Juice drops | 420ms and up, on a drop or a press |
| Button to tick | the icon springs from 0.7 and becomes a drawn tick, 260ms, then back after 1160ms. The button keeps its size and its words |
| Fruit spun by hand | keeps going, slows over about 420ms |
| Keycaps | go down 2px while the real key is held |
| Going to another page | the old one fades in 110ms, the new one fades in and rises 14px in 300ms. The island stays where it is |
| Menu folds | the island's spring, the words gone in 120ms |
| Footer juice | rises with the scroll, pushed by the pointer, settles by itself. Still with reduced motion |
| Step number to tick | spring 0.3, 0.82 |
| Padlock | falls shut 420ms after it comes into view, rattles 340ms when something is refused |
| A thing you pull | follows the hand with growing resistance, springs back when let go |
| A request on the wire | 900ms there, 900ms back, only when pressed |
| Permission switch | the app's snap spring, and the row's icon tile fills with colour |
| Lemon | spins 1700ms and slows down, or goes as far as your hand sends it |

With reduced motion on, things fade or change at once. Nothing turns.

## Rules for the pieces

- Every picture is a real control from the app. It works with a mouse, a finger and the keyboard.
- The island confirms what a piece did, in its own lower half, under the menu: 60px tall, 44px while a file is held, corners 26px. One black shape, never two pieces with a gap or a neck. It swells 20px past the menu on each side, or as far as the message or a phone's screen needs. The menu never gives up its place and works the whole time. Presses go through the message to the page. It hides while the phone menu is open, and the opening's headline moves down a little to make room.
- A ring under 300px wide lies flat, with a soft shadow. The thick edge and the tilt are only for big rings, because they would fill the gaps between small slices.
- A ring answers first, in its own middle where you are looking: a line round it, then a tick. Then the result flies up to the island, which lets a message out to catch it. Never only a message somewhere else on the screen.
- Every slice on every ring does something when pressed. Never only a highlight, and never only "in the app". The build stops if one has nothing to say.
- On the stage a slice with a ring inside opens it, by a press or by resting a file on it. The middle goes back, or on to the next ring. The file on the desk becomes the result until the ring starts over.
- A tool that has a window in the app opens a small one on the stage: a 440px app window that grows out of the ring's middle (spring 0.42, 0.8) and shrinks back into it. It starts with something sensible already done, so saving always works. What you make in it is what lands on the desk. The red button, Escape, scrolling on or picking up a file closes it.
- The middle always names the slice under the pointer. A result makes way as soon as you point at another one. The gaps belong to the nearest slice.
- Under the opening, a stack of four playing cards sums up images, video, audio and PDF, in the opening's own words. A citrus pip in the corner, the fruit's wall, and a 6px cut in the page's colour round each card, so every one reads as its own card on top of the last. No shadows between them. CSS does the whole layout, so it is right before the script arrives. One is open and the others are folded to a 150px edge, or 62px one under the other up to 1000px wide. The headline is small (up to 42px) and the whole stack is about 300px tall, because it is only a reminder. Press a card, use the arrow keys, or throw the open one to a side. On the open one, pointing at a tool shows what the file would become. Pressing it, or dropping the file on it, does it. Pressing the file starts it over.
- The styles ring is a whole ring too, in all five styles: sub-rings, tool windows, a middle that goes back or on to the next ring, and four files to drop on it. Its wall and fruit follow the kind. The accent stays the one you chose. Arrows, Return and Escape work on it. On a phone, rings with fewer than eight slices show their names.
- On the Quick ring, Dark Mode, Focus, Mission Control, Lock and Screenshot do it to the page.
- The row of stops under the ring says where you are and jumps there.
- Every button that works turns its icon into a tick, in the same place and size, even when the island says so too. A button with no icon swaps its words for the tick. A button never changes size or shape for it.
- The menu is About, Tools, Security, FAQ, Guides, each its own page. The page you are on sits on `#2b2b2e`. Then the light switch, a 32px circle. Then GitHub as its own button (`#2b2b2e`, hover `#434347`), then Download. Scrolling folds the links and the switch away and GitHub down to its icon, and a small two-line menu button appears left of GitHub, so it is clear there is more. Pointing at the island opens it again, and so does pressing the button. For 600ms after that a click on a link does nothing, because the links slide in under the pointer. Up to 380px wide, GitHub is always only the icon.
- On a phone, two lines at the end of the menu open the island downward into the list of pages: 18px, 44px rows. The lines turn into a cross. Scrolling, or a press anywhere else, closes it.
- A small white hand plays with each toy once, so it is clear that you can too. It comes in when you stop at a toy, uses it the way you would, puts back what it can and leaves. It sends real pointer events, so the toy itself answers.
- You always win over the hand. It lets go the moment you press, type or move the mouse over that toy, and a toy you have used is never shown. It never takes the keyboard's focus, and the menu says nothing about what it did. One toy at a time, never in a loop, and not at all with reduced motion.
- A new toy gets its own few steps with `hand()` from `hand.js`.
- A phone or tablet can't run Navring, so there every download says "Send to your Mac" and opens the share sheet. The link it sends starts the download when a Mac opens it. A round "…" beside it (46px, 44px in the footer) opens a small menu that does it right there: Download here, Copy or Send Homebrew command. A command in the text opens the same menu. The test is a finger with no hover, never the width.
- That menu is black like the island: 296px, 48px rows, 24px corners, icons in the accent. It springs out of its button (0.5, 0.58), stays clear of the island, ticks the row you pressed, then goes. Scrolling or a press elsewhere closes it.
- In the opening, the ring opens in the middle of the fruit, below the words, never over them.

- After the last stop the opening shrinks into an iMac on white: near-black bezel, chin and stand in the fruit colour, no logo. In a tall window it is only the bezel.

## Footer and credit

- Text links in plain columns. Underlines grow from the left on hover. The copyable command sits on `#f4f1f5`, hover `#e9e4eb`.
- Credit: round picture (52px, 44px in the opening), "Made by" at 14px, `@barnav` at 20px bold, linked to X. A 21px black X badge sits on the picture, and "Made by" rolls to "Follow on X" on hover. Never wide-spaced capitals.
- The page ends in "Navring", as wide as the window, half sunk in dithered juice made of 3px squares in the fruit's colours. A press changes the fruit and splashes. The letters themselves never move.

## About, Tools, Security and FAQ

- The words are in `about.js`, built by `pages.js`. Each page has one headline, one plain paragraph and one big thing to play with. Smaller things to press sit in the text, each showing the fact beside it.
- Facts sit in rows: 22px term, 19px answer, a `#e3dfe5` line between them. Each starts with an icon tile: 44px, 13px corners, in the page's wall colour. The icon shows what the row is about, and it keeps still.
- Section headlines have no full stop. Page headlines do.
- About: three moves on three walls (files to pull, a big Option key that also answers the real one, a ring to drop on), and control rows that light up when their real key is pressed.
- FAQ: a lemon to spin. It picks a question and answers it.
- Pressing a tool on Tools does its job on the ring beside it, or in the island when the ring is out of sight.
- Commands inside an answer copy themselves when pressed. On a phone they ask: send or copy.
- On Tools the ring stays beside the list and follows it. Pointing at a tool lights its slice. Pressing a slice colours its row in the wall colour for 2200ms. Up to 1000px wide the ring sits above the list.
- Security is about locks. The photo's window is a padlock. A sketchy cloud follows the pointer with its eyes, asks for the photo and never gets it. It sleeps when Wi-Fi is off. Under it, the real requests travel along a wire, permissions flip like switches, and a piece of the real code is there to steal. The cloud is a joke about converters in general, never a named one.
- Security is short: when Navring touches the internet, permissions, and the open code. The weak spots are said elsewhere: no notarization in the FAQ and terms, clipboard history not encrypted in the privacy policy.

## Voice

- Written by barnav, talking to one person. "We" is Navring, "you" is the reader. Never "I".
- Casual and warm: "Yup", "Nope!", "Feel free to", "if you're curious". Not in every line, and at most one exclamation mark in an answer.
- Say the good part plainly, then invite people to check it: "Feel free to check our codebase to back it up."
- Privacy and terms are friendly too, but the exact facts come first.

## Guides, privacy and terms

- Written in `guides.js` and `legal.js`, built by `pages.js`. The menu and footer come from `index.html`.
- Page headline `clamp(44px, 5.6vw, 84px)`, on a guide `clamp(42px, 4.6vw, 66px)`. Column headings 34px, steps 18px, links 20 to 22px.
- A guide opens with a ring that takes the real path through the app, on a 540px wall (470px on a phone). The next slice has an accent outline.
- Titles and links use the words people search for: "How to compress a PDF on a Mac", `/guides/compress-a-pdf/`.
- Navring comes first, in a line with the download under the headline and then its steps. Apple's own apps come second, with real steps and an honest catch.
- Steps are numbered in the fruit's wall colour and tick to plum.
- Each list of steps has a small citrus that fills one segment per ticked step.
- The list of guides can be narrowed by kind, or by dropping a real file on the page. Only its name is read, and the page says so.
- Privacy and terms open in full. A short version is one press away, and the page says the full one counts.
- Privacy and terms are one 720px column. Every claim must match the app's README.

## Never

- A turning pattern that fills the view. It made scrolling disorienting. Only the fruit itself may turn, with the scroll or under your hand.
- Headlines that rotate, or a ring that disappears between stops.
- `backdrop-filter` cut with `clip-path`. Some browsers show the uncut square. Blur a copy instead.
- Two feels side by side: the citrus one won.
- Anything that moves by itself in a loop.
- A rectangular focus outline round a ring. Keyboard focus shows on the ring's middle.
- The island growing from nothing when a page loads.
- Messages that take the menu's place, so you can't use it.
- Only a bright page. It was blinding at night.
- Going dark by itself because the Mac is dark.
- Icons that tilt or draw themselves again on hover, or the same icon on every row.
- A footer wordmark whose letters lift or change colour one by one.
- Apple's SF Symbols or SF Pro files on the web. Icons are Lucide.
- Another product's name, words or pictures.
