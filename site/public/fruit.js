import { still } from './ring.js'

// Half a citrus, drawn on the graphics card. Shadows and highlights are dithered: small squares in a few flat
// colours, never a soft gradient. The outlines stay smooth.
const vertex = `#version 300 es
in vec2 at; void main() { gl_Position = vec4(at, 0, 1); }`
const fragment = `#version 300 es
precision highp float;
uniform vec2 middle, lean; uniform float high, radius, turn, cell, lit, shade;
uniform vec3 wall, rind, flesh; uniform float slice;
out vec4 color;
const float PI = 3.14159265, EYE = 4.2, DEEP = .74;
const vec3 PITH = vec3(1., .945, .84), PLUM = vec3(.2, .07, .16);

float bayer2(vec2 a) { a = floor(a); return fract(a.x / 2. + a.y * a.y * .75); }
float bayer4(vec2 a) { return bayer2(.5 * a) * .25 + bayer2(a); }
float bayer(vec2 a) { return bayer4(.5 * a) * .25 + bayer2(a) + 1. / 128.; }
float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + 1.), f.x), f.y); }

void main() {
  vec2 screen = vec2(gl_FragCoord.x, high - gl_FragCoord.y);
  float grid = bayer(screen / cell);
  vec2 p = (screen - middle) / radius; p.y = -p.y;
  float px = 1.2 / radius;

  // The fruit's own axes: its cut face points at N
  float cx = cos(lean.x), sx = sin(lean.x), cy = cos(lean.y), sy = sin(lean.y);
  vec3 U = vec3(cy, 0, -sy), V = vec3(-sx * sy, cx, -sx * cy), N = vec3(cx * sy, sx, cx * cy);
  vec3 eye = vec3(0, 0, EYE), ray = normalize(vec3(p, 0) - eye), light = normalize(vec3(-.5, .85, .75));
  vec3 o = vec3(dot(eye, U), dot(eye, V), dot(eye, N)), d = vec3(dot(ray, U), dot(ray, V), dot(ray, N)), sun = vec3(dot(light, U), dot(light, V), dot(light, N));

  vec3 c = wall;

  // The peel underneath: half an egg
  vec3 k = vec3(1, 1, 1. / DEEP), oo = o * k, dd = d * k;
  float a = dot(dd, dd), b = dot(oo, dd), disc = b * b - a * (dot(oo, oo) - 1.);
  float t = (-b - sqrt(max(disc, 0.))) / a; vec3 h = o + d * t;
  if (disc > 0. && h.z < 0.) {
    vec3 n = normalize(h * k * k);
    float pores = noise(vec2(atan(h.y, h.x) * 34., h.z * 44.));
    float bright = .5 + .62 * dot(n, sun) - .16 * step(.74, pores) + .5 * pow(max(dot(reflect(d, n), sun), 0.), 14.);
    vec3 dark = mix(rind, PLUM, .42), up = mix(rind, flesh, .62);
    c = bright < .34 ? mix(dark, rind, step(grid, bright / .34)) : mix(rind, up, step(grid, (bright - .42) / .7));
    float edge = clamp(disc / fwidth(disc), 0., 1.); c = mix(wall, c, edge);
  }

  // The cut face
  vec2 q = o.xy - d.xy * o.z / d.z; float r = length(q);
  if (r < 1. + px) {
    float ang = atan(q.y, q.x) + turn, part = PI / 4., m = mod(ang + PI * .5 + part * .5, part) - part * .5;
    float which = mod(floor((PI * .5 - atan(q.y, q.x)) / part + .5), 8.);
    vec2 w = r * vec2(cos(m), sin(m));
    float side = sin(PI / 8.) * w.x - cos(PI / 8.) * abs(w.y) - .021, rim = .885 - r, ROUND = .05;
    vec2 v = max(ROUND - vec2(side, rim), 0.); float in_ = min(min(side, rim), ROUND) ;
    in_ = ROUND - length(v) < in_ ? ROUND - length(v) : in_; in_ = min(in_, r - .17);
    float soft = fwidth(in_) * .7 + 1e-5;

    // Juice sacs run outward from the middle
    float sac = noise(vec2(ang * 30., r * 4.2 + floor(ang * 8.) * 1.7)) * .62 + noise(vec2(ang * 64., r * 7.)) * .38;
    float glow = .5 + .30 * dot(normalize(q + 1e-4), normalize(sun.xy)) * r + (sac - .5) * 1.05;
    // A lip around every segment catches the light on one side and falls into shadow on the other
    vec2 away = vec2(dFdx(in_), dFdy(in_)); float lip = 1. - smoothstep(.0, .034, in_);
    glow -= lip * dot(normalize(away + 1e-6), normalize(vec2(-.5, .85))) * .75;
    vec3 low = mix(flesh, rind, .58), top = mix(flesh, PITH, .42), juice = glow < .5 ? mix(low, flesh, step(grid, glow * 2.)) : mix(flesh, top, step(grid, (glow - .5) * 1.5));
    if (which == slice) juice = mix(juice, mix(flesh, PITH, .78), step(grid, lit * .74));

    vec3 pith = mix(PITH, mix(PITH, flesh, .42), step(grid, (.42 - .5 * dot(normalize(q + 1e-4), normalize(sun.xy))) * smoothstep(.86, .97, r)));
    vec3 face = mix(pith, juice, smoothstep(-soft, soft, in_));
    float fr = fwidth(r); face = mix(face, rind, smoothstep(.952 - fr, .952 + fr, r));

    // The ring floats above, so its shadow lands a little lower
    float under = length((screen - middle) / radius - vec2(.05, .13)), dim = 1. - smoothstep(shade * .82, shade * 1.32, under);
    face = mix(face, mix(face, PLUM, .48), step(grid, dim * .86) * step(.001, shade));
    c = mix(c, face, clamp((1. - r) / fr + .5, 0., 1.));
  }
  color = vec4(c, 1);
}`

const rgb = c => [1, 3, 5].map(i => parseInt(c.slice(i, i + 2), 16) / 255)
const mix = (a, b, t) => a.map((v, i) => v + (b[i] - v) * t)
export const dark = () => document.documentElement.dataset.theme === 'dark'
// Wall, rind, flesh, and the wall when it is dark
export const fruits = Object.fromEntries(Object.entries({
  image: ['#ffb42e', '#f2600c', '#ff8c1f', '#421322'], video: ['#ffbe93', '#f0784a', '#ff6f61', '#4a182b'], audio: ['#ff9d86', '#c9301f', '#f26450', '#430d1a'],
  pdf: ['#ffec8a', '#f2b600', '#ffd52e', '#3b2510'], quick: ['#d9f08a', '#4f9a22', '#9fd43a', '#1c3018'],
}).map(([k, v]) => [k, v.map(rgb)]))

const base = 0.86 // How far the face leans back, in radians
export class Fruit {
  /** `look` is what to draw. Change it and call `draw`. Lean and light move on springs. */
  constructor(canvas, look) {
    this.canvas = canvas
    this.look = { x: 0, y: 0, radius: 300, turn: 0, shade: 0, tilt: base, colors: fruits.image, ...look }
    this.lean = [0, 0]; this.speed = [0, 0]; this.want = [0, 0]; this.lit = 0; this.slice = null; this.shown = 0
    const gl = this.gl = canvas.getContext('webgl2', { alpha: false, antialias: false, powerPreference: 'low-power' })
    if (!gl) return canvas.classList.add('flat')
    this.start()
    canvas.addEventListener('webglcontextlost', e => e.preventDefault())
    canvas.addEventListener('webglcontextrestored', () => { this.start(); this.draw() })
    new ResizeObserver(() => this.draw()).observe(canvas)
    addEventListener('theme', () => this.paint(performance.now()))
  }

  start() {
    const { gl } = this, program = gl.createProgram()
    for (const [type, code] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) {
      const s = gl.createShader(type); gl.shaderSource(s, code); gl.compileShader(s); gl.attachShader(program, s)
      if (!gl.getShaderParameter(s, gl.COMPILE_STATUS) && !gl.isContextLost()) console.error(gl.getShaderInfoLog(s))
    }
    gl.linkProgram(program); gl.useProgram(program)
    gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer()); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW)
    const at = gl.getAttribLocation(program, 'at'); gl.enableVertexAttribArray(at); gl.vertexAttribPointer(at, 2, gl.FLOAT, false, 0, 0)
    this.at = new Proxy({}, { get: (seen, n) => seen[n] ??= gl.getUniformLocation(program, n) })
  }

  /** Leans toward a point on the fruit, each part from -1 to 1. */
  toward(x, y) { this.want = still() ? [0, 0] : [y, x]; this.draw() }
  /** A push that swings back, for a drop on slice `i` of `n`. */
  push(i, n = 8) { if (still()) return; const a = i * 2 * Math.PI / n; this.speed[0] -= Math.cos(a) * 1.5; this.speed[1] += Math.sin(a) * 1.5; this.draw() }
  light(i) { if (i !== null) this.slice = i; this.shown = i === null ? 0 : 1; this.draw() }

  draw() { this.next ??= requestAnimationFrame(now => { this.next = null; this.paint(now) }) }

  paint(now) {
    const { gl, canvas, look, at } = this
    if (!gl) return canvas.style.cssText = `--x: ${look.x}px; --y: ${look.y}px; --r: ${look.radius}px; --high: ${look.radius * Math.cos(look.tilt)}px`
    if (!canvas.clientWidth) return
    const step = Math.min(0.032, (now - (this.last ?? now - 16)) / 1000); this.last = now
    let moving = Math.abs(this.shown - this.lit) > 0.01
    this.lit = moving && !still() ? this.lit + (this.shown - this.lit) * (1 - Math.exp(-step * 16)) : this.shown
    for (const i of [0, 1]) {
      this.speed[i] += (170 * (this.want[i] * 0.1 - this.lean[i]) - 17 * this.speed[i]) * step
      this.lean[i] += this.speed[i] * step
      if (Math.abs(this.speed[i]) > 0.002 || Math.abs(this.want[i] * 0.1 - this.lean[i]) > 0.0005) moving = true
    }
    const scale = Math.min(2, devicePixelRatio), w = Math.round(canvas.clientWidth * scale), h = Math.round(canvas.clientHeight * scale)
    if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h }
    gl.viewport(0, 0, w, h)
    gl.uniform1f(at.high, h); gl.uniform2f(at.middle, look.x * scale, look.y * scale); gl.uniform1f(at.radius, look.radius * scale)
    gl.uniform2f(at.lean, look.tilt + this.lean[0], this.lean[1]); gl.uniform1f(at.turn, look.turn * Math.PI / 180)
    gl.uniform1f(at.cell, Math.max(1, Math.round((look.cell ?? 2) * scale))); gl.uniform1f(at.lit, this.lit); gl.uniform1f(at.slice, this.slice ?? -1); gl.uniform1f(at.shade, look.shade / look.radius)
    gl.uniform3fv(at.wall, look.colors[dark() ? 3 : 0]); gl.uniform3fv(at.rind, look.colors[1]); gl.uniform3fv(at.flesh, look.colors[2])
    gl.drawArrays(gl.TRIANGLES, 0, 3)
    this.after?.()
    if (moving) this.draw(); else this.last = null
  }
}

/** The same dither as a tile for CSS masks: 8 by 150 squares of 2px, solid at the bottom and gone at the top. */
export function tile() {
  const c = document.createElement('canvas'), g = c.getContext('2d'), two = (x, y) => (x / 2 + y * y * 0.75) % 1
  c.width = 32; c.height = 600
  for (let y = 0; y < 150; y++) for (let x = 0; x < 8; x++) {
    const level = two(x >> 2, y >> 2 & 1) / 16 + two(x >> 1 & 1, y >> 1 & 1) / 4 + two(x & 1, y & 1)
    if ((y / 150) ** 1.6 * 0.8 > level) g.fillRect(x * 4, y * 4, 4, 4)
  }
  return `url(${c.toDataURL()})`
}
export const blend = (a, b, t) => fruits[a].map((c, i) => mix(c, fruits[b][i], t))
