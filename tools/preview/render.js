#!/usr/bin/env node
// Render a wowmock.lua JSON UI tree to PNG.
//   node render.js tree.json out.png [--scale 2] [--crop frame|screen] [--debug]
const fs = require('fs');
const { chromium } = require('playwright');

const argv = process.argv.slice(2);
const pos = [];
const opt = { scale: 2, crop: 'frame', debug: false };
for (let i = 0; i < argv.length; i++) {
  const a = argv[i];
  if (a === '--scale') opt.scale = parseFloat(argv[++i]);
  else if (a === '--crop') opt.crop = argv[++i];
  else if (a === '--debug') opt.debug = true;
  else pos.push(a);
}
if (pos.length < 2) { console.error('usage: node render.js tree.json out.png [--scale 2] [--crop frame|screen] [--debug]'); process.exit(2); }
const tree = JSON.parse(fs.readFileSync(pos[0], 'utf8'));

// ---- fonts (approximations of the game's faces, see README "Fonts")
//   enUS: Marcellus (OFL, bundled in fonts/) stands in for Friz Quadrata.
//   zhCN: Latin glyphs from Marcellus, CJK from AR PL UKai (apt: fonts-arphic-ukai), a Kai face like ARKai.
const path = require('path');
const FONT_DIR = path.join(__dirname, 'fonts');
const b64 = (f) => fs.readFileSync(path.join(FONT_DIR, f)).toString('base64');
const FONT_CSS = [
  ['marcellus-latin-400-normal.woff2', 'U+0000-00FF,U+0131,U+0152-0153,U+02BB-02BC,U+02C6,U+02DA,U+02DC,U+2000-206F,U+2074,U+20AC,U+2122,U+2191,U+2193,U+2212,U+2215,U+FEFF,U+FFFD'],
  ['marcellus-latin-ext-400-normal.woff2', 'U+0100-02AF,U+1E00-1EFF,U+2020,U+20A0-20AB,U+20AD-20CF,U+2113,U+2C60-2C7F,U+A720-A7FF'],
].map(([f, ur]) => `@font-face{font-family:'TL Latin';src:url(data:font/woff2;base64,${b64(f)}) format('woff2');unicode-range:${ur};}`).join('\n');

// Everything below runs inside the browser page (real canvas text measurement).
async function pageMain([tree, opt]) {
  const FAMILY = "'TL Latin', 'AR PL UKai CN', 'AR PL UKai TW', 'WenQuanYi Zen Hei', serif";
  // Measure with the real faces: load them before the first measureText.
  await Promise.all([document.fonts.load("14px 'TL Latin'", 'Ag1'), document.fonts.load("14px 'AR PL UKai CN'", '中文')].map((p) => p.catch(() => null)));
  await document.fonts.ready;
  const mctx = document.createElement('canvas').getContext('2d');
  const wcache = new Map();
  function measure(text, size) {
    const k = size + '|' + text;
    let w = wcache.get(k);
    if (w === undefined) { mctx.font = `${size}px ${FAMILY}`; w = mctx.measureText(text).width; wcache.set(k, w); }
    return w;
  }
  const isCJK = (c) => /[⺀-鿿가-힯豈-﫿︰-﹏＀-￯　-〿]/.test(c);
  function ellipsize(str, width, size) {
    while (str.length > 0 && measure(str + '...', size) > width) str = Array.from(str).slice(0, -1).join('');
    return str + '...';
  }
  function tokens(para) {
    const out = []; let cur = '', sp = false;
    for (const ch of Array.from(para)) {
      if (ch === ' ') { if (cur) { out.push({ t: cur, sp }); cur = ''; sp = false; } sp = true; }
      else if (isCJK(ch)) { if (cur) { out.push({ t: cur, sp }); cur = ''; sp = false; } out.push({ t: ch, sp }); sp = false; }
      else cur += ch;
    }
    if (cur) out.push({ t: cur, sp });
    return out;
  }
  function wrapText(text, width, size) {
    const lines = []; let overflow = false;
    for (const para of text.split('\n')) {
      let line = '';
      for (const tk of tokens(para)) {
        const cand = line ? line + (tk.sp ? ' ' : '') + tk.t : tk.t;
        if (line && measure(cand, size) > width) { lines.push(line); line = tk.t; } else line = cand;
        if (measure(line, size) > width + 0.01 && !/\s/.test(line)) overflow = true;
      }
      lines.push(line);
    }
    return { lines, overflow };
  }

  const nodes = tree.nodes;
  const SCREEN = tree.screen;
  const rectCache = new Map();
  const textInfo = new Map();
  const warnings = [];

  function pointOf(r, p) {
    let x = r.l + r.w / 2, y = r.t + r.h / 2;
    if (p.includes('LEFT')) x = r.l; else if (p.includes('RIGHT')) x = r.l + r.w;
    if (p.startsWith('TOP')) y = r.t; else if (p.startsWith('BOTTOM')) y = r.t + r.h;
    return [x, y];
  }
  const UIPARENT = Object.values(nodes).find((n) => n.name === 'UIParent');

  function rectOf(id, stack = []) {
    if (rectCache.has(id)) return rectCache.get(id);
    const n = nodes[id];
    if (n === UIPARENT) return { l: 0, t: 0, w: SCREEN.w, h: SCREEN.h };
    if (stack.includes(id)) { rectCache.set(id, null); return null; }
    stack = stack.concat(id);
    let hl, hr, hc, vt, vb, vc;
    for (const a of n.anchors) {
      const rr = rectOf(a.rel == null ? n.parent : a.rel, stack);
      if (!rr) continue;
      const [px, py0] = pointOf(rr, a.relPoint || a.point);
      const x = px + (a.x || 0), y = py0 - (a.y || 0);
      if (a.point.includes('LEFT')) hl = x; else if (a.point.includes('RIGHT')) hr = x; else hc = x;
      if (a.point.startsWith('TOP')) vt = y; else if (a.point.startsWith('BOTTOM')) vb = y; else vc = y;
    }
    let r = null;
    const noH = hl === undefined && hr === undefined && hc === undefined;
    const noV = vt === undefined && vb === undefined && vc === undefined;
    if (!noH && !noV) {
      let w, h;
      const isText = n.kind === 'FontString';
      let ti = null;
      if (hl !== undefined && hr !== undefined) w = hr - hl;
      else if (n.w != null) w = n.w;
      else if (isText) w = null; // natural
      else w = 0;
      if (isText) {
        const size = n.size, text = n.text || '';
        let lines, overflow = false, truncated = false;
        if (w == null) {
          lines = text.split('\n');
          w = Math.max(0, ...lines.map((l) => measure(l, size)));
        } else if (n.wordWrap === false) {
          lines = text.split('\n').slice(0, 1);
          if (measure(lines[0], size) > w + 0.01) { lines = [ellipsize(lines[0], w, size)]; truncated = true; }
        } else {
          const res = wrapText(text, w, size);
          lines = res.lines; overflow = res.overflow;
        }
        if (n.maxLines && lines.length > n.maxLines) {
          const rest = lines.slice(n.maxLines - 1).join(' ');
          lines = lines.slice(0, n.maxLines - 1).concat([ellipsize(rest, w, size)]);
          truncated = true;
        }
        const lineH = Math.round(size * 1.15 * 10) / 10;
        ti = { lines, lineH, truncated, overflow, natural: n.w == null && !(hl !== undefined && hr !== undefined) };
        textInfo.set(id, ti);
        if (vt !== undefined && vb !== undefined) h = vb - vt; else h = n.h != null ? n.h : lines.length * lineH;
      } else {
        if (vt !== undefined && vb !== undefined) h = vb - vt; else h = n.h != null ? n.h : 0;
      }
      const l = hl !== undefined ? hl : hr !== undefined ? hr - w : hc - w / 2;
      const t = vt !== undefined ? vt : vb !== undefined ? vb - h : vc - h / 2;
      r = { l, t, w, h };
    } else if ((n.kind !== 'Frame' && n.kind !== 'Line') || n.anchors.length) {
      warnings.push(`unresolved anchors for node ${id} ${n.kind}`);
    }
    rectCache.set(id, r);
    return r;
  }

  // ---- tooltip layout (before canvas sizing so the crop can include it)
  const tip = tree.tooltip;
  let tipBox = null;
  if (tip && tip.lines.length) {
    const owner = rectOf(tip.owner);
    const zh = tree.locale === 'zhCN';
    const TS = zh ? [16, 14] : [14, 12];
    const pad = 10, gap = 20;
    const rowsT = tip.lines.map((ln, i) => ({ ln, size: i === 0 ? TS[0] : TS[1] }));
    let wmax = 0, hsum = 0;
    for (const rw of rowsT) {
      rw.h = rw.size + 3;
      const lw = measure(rw.ln.l || '', rw.size);
      const rwid = rw.ln.r != null ? measure(String(rw.ln.r), rw.size) + gap : 0;
      wmax = Math.max(wmax, lw + rwid); hsum += rw.h;
    }
    const tw = wmax + pad * 2, th = hsum + pad * 2;
    let tx, ty;
    const a = tip.anchor || 'ANCHOR_RIGHT';
    if (a === 'ANCHOR_LEFT') { tx = owner.l - tw; ty = owner.t - th; }
    else if (a === 'ANCHOR_TOP') { tx = owner.l + owner.w / 2 - tw / 2; ty = owner.t - th; }
    else if (a === 'ANCHOR_BOTTOM') { tx = owner.l + owner.w / 2 - tw / 2; ty = owner.t + owner.h; }
    else { tx = owner.l + owner.w; ty = owner.t - th; }
    tx = Math.max(0, Math.min(tx, SCREEN.w - tw)); ty = Math.max(0, Math.min(ty, SCREEN.h - th));
    tipBox = { tx: Math.round(tx), ty: Math.round(ty), tw, th, rowsT, pad };
  }

  // ---- canvas geometry
  const main = tree.mainFrame != null ? rectOf(tree.mainFrame) : null;
  let ox = 0, oy = 0, cw = SCREEN.w, ch = SCREEN.h;
  if (opt.crop === 'frame' && main) {
    let x0 = main.l - 40, y0 = main.t - 40, x1 = main.l + main.w + 40, y1 = main.t + main.h + 40;
    if (tipBox) { x0 = Math.min(x0, tipBox.tx - 10); y0 = Math.min(y0, tipBox.ty - 10); x1 = Math.max(x1, tipBox.tx + tipBox.tw + 10); y1 = Math.max(y1, tipBox.ty + tipBox.th + 10); }
    ox = Math.floor(x0); oy = Math.floor(y0); cw = Math.ceil(x1 - ox); ch = Math.ceil(y1 - oy);
  }
  const canvas = document.getElementById('c');
  canvas.width = Math.round(cw * opt.scale); canvas.height = Math.round(ch * opt.scale);
  canvas.style.width = cw + 'px'; canvas.style.height = ch + 'px';
  const ctx = canvas.getContext('2d');
  ctx.scale(opt.scale, opt.scale);
  const g = ctx.createRadialGradient(cw / 2, ch / 2, 0, cw / 2, ch / 2, Math.hypot(cw, ch) / 2);
  g.addColorStop(0, '#2a2f38'); g.addColorStop(1, '#111418');
  ctx.fillStyle = g; ctx.fillRect(0, 0, cw, ch);
  ctx.translate(-ox, -oy);

  const rgba = (c) => `rgba(${Math.round(c[0] * 255)},${Math.round(c[1] * 255)},${Math.round(c[2] * 255)},${c[3] == null ? 1 : c[3]})`;
  const snap = (r) => {
    const l = Math.round(r.l), t = Math.round(r.t);
    let rr = Math.round(r.l + r.w), bb = Math.round(r.t + r.h);
    if (r.w > 0 && rr === l) rr = l + 1;
    if (r.h > 0 && bb === t) bb = t + 1;
    return { l, t, w: rr - l, h: bb - t };
  };

  // Intersection of the rects of all clipsChildren ancestors of node n (null = unclipped).
  function clipOf(n) {
    let box = null;
    for (let pid = n.parent; pid != null; pid = nodes[pid].parent) {
      const p = nodes[pid];
      if (!p.clips) continue;
      const pr = rectOf(pid);
      if (!pr) continue;
      if (!box) box = { l: pr.l, t: pr.t, r: pr.l + pr.w, b: pr.t + pr.h };
      else box = { l: Math.max(box.l, pr.l), t: Math.max(box.t, pr.t), r: Math.min(box.r, pr.l + pr.w), b: Math.min(box.b, pr.t + pr.h) };
    }
    return box;
  }
  function pointOfAnchor(a, n) {
    const rr = rectOf(a.rel == null ? n.parent : a.rel);
    if (!rr) return null;
    const [px, py] = pointOf(rr, a.relPoint || a.point);
    return [px + (a.x || 0), py - (a.y || 0)];
  }

  // ---- procedural parchment (seeded, deterministic) approximating Interface\QuestFrame\QuestBG
  function mulberry(seed) { let a = seed >>> 0; return () => { a = (a + 0x6D2B79F5) >>> 0; let t = a; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; }; }
  function valueNoise(w, h, cell, rnd) { // smooth value noise in [0,1], bilinear with smoothstep
    const gw = Math.ceil(w / cell) + 2, gh = Math.ceil(h / cell) + 2, grid = new Float32Array(gw * gh);
    for (let i = 0; i < grid.length; i++) grid[i] = rnd();
    const out = new Float32Array(w * h);
    for (let y = 0; y < h; y++) {
      const gy = y / cell, y0 = Math.floor(gy); let fy = gy - y0; fy = fy * fy * (3 - 2 * fy);
      for (let x = 0; x < w; x++) {
        const gx = x / cell, x0 = Math.floor(gx); let fx = gx - x0; fx = fx * fx * (3 - 2 * fx);
        const a = grid[y0 * gw + x0], b = grid[y0 * gw + x0 + 1], c = grid[(y0 + 1) * gw + x0], e = grid[(y0 + 1) * gw + x0 + 1];
        out[y * w + x] = (a + (b - a) * fx) * (1 - fy) + (c + (e - c) * fx) * fy;
      }
    }
    return out;
  }
  const parchCache = new Map();
  function parchmentCanvas(w, h) {
    const key = w + 'x' + h;
    if (parchCache.has(key)) return parchCache.get(key);
    const S = opt.scale, W = Math.max(1, Math.round(w * S)), H = Math.max(1, Math.round(h * S));
    const rnd = mulberry(0x51ED + W * 31 + H);
    const big = valueNoise(W, H, 90 * S, rnd), mid = valueNoise(W, H, 28 * S, rnd), fine = valueNoise(W, H, 5 * S, rnd);
    const cv = document.createElement('canvas'); cv.width = W; cv.height = H;
    const c = cv.getContext('2d'), img = c.createImageData(W, H), px = img.data;
    const base = [0xe3, 0xd3, 0xa8], dark = [0xd0, 0xb8, 0x82];
    for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
      const i = y * W + x;
      // blotchy tone: large stains + mid mottling + fine grain
      const t = Math.min(1, Math.max(0, (big[i] - 0.5) * 1.3 + (mid[i] - 0.5) * 0.7 + (fine[i] - 0.5) * 0.25 + 0.5));
      // vignette: darker toward the edges (distance in screen px)
      const ex = Math.min(x, W - 1 - x) / S, ey = Math.min(y, H - 1 - y) / S, ed = Math.min(ex, ey);
      const v = Math.max(0, 1 - ed / 40), vig = v * v;
      const grain = (rnd() - 0.5) * 7;
      for (let k = 0; k < 3; k++) {
        let val = base[k] + (dark[k] - base[k]) * t * 0.85 + grain;
        val -= vig * (k === 0 ? 46 : k === 1 ? 62 : 74);
        px[i * 4 + k] = val < 0 ? 0 : val > 255 ? 255 : val;
      }
      px[i * 4 + 3] = 255;
    }
    c.putImageData(img, 0, 0);
    // fibres: many short, faint, mostly horizontal strokes
    c.lineCap = 'round';
    const nf = Math.round(w * h / 18);
    for (let i = 0; i < nf; i++) {
      const x = rnd() * W, y = rnd() * H, len = (3 + rnd() * 10) * S, ang = (rnd() - 0.5) * 1.1 + (rnd() < 0.3 ? Math.PI / 2 : 0);
      const lightf = rnd() < 0.45;
      c.strokeStyle = lightf ? `rgba(255,248,215,${0.03 + rnd() * 0.04})` : `rgba(105,78,38,${0.025 + rnd() * 0.045})`;
      c.lineWidth = Math.max(0.5, 0.6 * S * (0.6 + rnd()));
      c.beginPath(); c.moveTo(x, y); c.lineTo(x + Math.cos(ang) * len, y + Math.sin(ang) * len); c.stroke();
    }
    // a few darker age spots
    for (let i = 0; i < Math.round(w * h / 9000); i++) {
      const x = rnd() * W, y = rnd() * H, rr = (2 + rnd() * 7) * S;
      const gr = c.createRadialGradient(x, y, 0, x, y, rr);
      gr.addColorStop(0, `rgba(120,85,40,${0.10 + rnd() * 0.10})`); gr.addColorStop(1, 'rgba(120,85,40,0)');
      c.fillStyle = gr; c.fillRect(x - rr, y - rr, rr * 2, rr * 2);
    }
    parchCache.set(key, cv);
    return cv;
  }
  function drawParchment(s, alpha) {
    if (s.w <= 0 || s.h <= 0) return;
    ctx.save(); ctx.globalAlpha = alpha == null ? 1 : alpha;
    ctx.drawImage(parchmentCanvas(s.w, s.h), s.l, s.t, s.w, s.h);
    ctx.restore();
  }

  // ---- classic dialog border (UI-DialogBox-Border): dark bevelled grey-gold metal frame with corner plates
  function drawDialogBorder(s, d) {
    const S = opt.scale, W = Math.round(s.w * S), H = Math.round(s.h * S);
    const cv = document.createElement('canvas'); cv.width = W; cv.height = H;
    const c = cv.getContext('2d'); c.scale(S, S);
    const rnd = mulberry(0xD1A106);
    const B = 16, C = 26, w = s.w, h = s.h;
    const bandStops = [[0, '#0f0a05'], [0.09, '#2b2216'], [0.22, '#6f6652'], [0.42, '#bdb08a'], [0.5, '#d4c797'], [0.62, '#948a6c'], [0.8, '#463e2e'], [0.93, '#2a2116'], [1, '#0f0a05']];
    function band(x, y, bw, bh, dir) { // dir: 'top','bottom','left','right' = which side of the frame this band is on
      const g = dir === 'top' ? c.createLinearGradient(0, y, 0, y + bh) : dir === 'bottom' ? c.createLinearGradient(0, y + bh, 0, y)
        : dir === 'left' ? c.createLinearGradient(x, 0, x + bw, 0) : c.createLinearGradient(x + bw, 0, x, 0);
      for (const [o, col] of bandStops) g.addColorStop(o, col);
      c.fillStyle = g; c.fillRect(x, y, bw, bh);
    }
    // soft drop shadow onto the parchment, inside the frame
    c.save(); c.shadowColor = 'rgba(0,0,0,0.55)'; c.shadowBlur = 5; c.fillStyle = '#000';
    c.beginPath(); c.rect(0, 0, w, h); c.rect(B, B, w - 2 * B, h - 2 * B); c.fill('evenodd'); c.restore();
    band(C, 0, w - 2 * C, B, 'top'); band(C, h - B, w - 2 * C, B, 'bottom');
    band(0, C, B, h - 2 * C, 'left'); band(w - B, C, B, h - 2 * C, 'right');
    // inner highlight line + fine scratches along the metal
    c.fillStyle = 'rgba(235,222,170,0.55)';
    c.fillRect(C, B - 1, w - 2 * C, 1); c.fillRect(C, h - B, w - 2 * C, 1); c.fillRect(B - 1, C, 1, h - 2 * C); c.fillRect(w - B, C, 1, h - 2 * C);
    c.fillStyle = 'rgba(0,0,0,0.5)';
    c.fillRect(C, B, w - 2 * C, 1); c.fillRect(C, h - B - 1, w - 2 * C, 1); c.fillRect(B, C, 1, h - 2 * C); c.fillRect(w - B - 1, C, 1, h - 2 * C);
    for (let i = 0; i < 90; i++) {
      c.fillStyle = rnd() < 0.5 ? 'rgba(255,245,200,0.10)' : 'rgba(0,0,0,0.14)';
      const side = Math.floor(rnd() * 4), t = rnd(), o = 3 + rnd() * (B - 6), l = 2 + rnd() * 8;
      if (side === 0) c.fillRect(C + t * (w - 2 * C), o, l, 1); else if (side === 1) c.fillRect(C + t * (w - 2 * C), h - o, l, 1);
      else if (side === 2) c.fillRect(o, C + t * (h - 2 * C), 1, l); else c.fillRect(w - o, C + t * (h - 2 * C), 1, l);
    }
    // corner plates: raised square with an inset panel, a gold rivet and a diamond
    function corner(x0, y0) {
      const g = c.createLinearGradient(x0, y0, x0 + C, y0 + C);
      g.addColorStop(0, '#8d8468'); g.addColorStop(0.5, '#4a4231'); g.addColorStop(1, '#2a2217');
      c.fillStyle = g; c.fillRect(x0, y0, C, C);
      c.strokeStyle = '#0f0a05'; c.lineWidth = 1; c.strokeRect(x0 + 0.5, y0 + 0.5, C - 1, C - 1);
      c.strokeStyle = 'rgba(230,215,160,0.65)'; c.beginPath(); c.moveTo(x0 + 1.5, y0 + C - 1.5); c.lineTo(x0 + 1.5, y0 + 1.5); c.lineTo(x0 + C - 1.5, y0 + 1.5); c.stroke();
      c.strokeStyle = 'rgba(0,0,0,0.6)'; c.beginPath(); c.moveTo(x0 + C - 1.5, y0 + 2.5); c.lineTo(x0 + C - 1.5, y0 + C - 1.5); c.lineTo(x0 + 2.5, y0 + C - 1.5); c.stroke();
      const cx = x0 + C / 2, cy = y0 + C / 2;
      c.fillStyle = '#17110a'; c.beginPath(); c.moveTo(cx, cy - 8); c.lineTo(cx + 8, cy); c.lineTo(cx, cy + 8); c.lineTo(cx - 8, cy); c.closePath(); c.fill();
      c.strokeStyle = '#b9a65f'; c.lineWidth = 1; c.beginPath(); c.moveTo(cx, cy - 7); c.lineTo(cx + 7, cy); c.lineTo(cx, cy + 7); c.lineTo(cx - 7, cy); c.closePath(); c.stroke();
      const rg = c.createRadialGradient(cx - 1.2, cy - 1.2, 0.3, cx, cy, 4);
      rg.addColorStop(0, '#fff2b8'); rg.addColorStop(0.5, '#c4a64c'); rg.addColorStop(1, '#5c4616');
      c.fillStyle = rg; c.beginPath(); c.arc(cx, cy, 3.4, 0, Math.PI * 2); c.fill();
    }
    corner(0, 0); corner(w - C, 0); corner(0, h - C); corner(w - C, h - C);
    // tint by SetBackdropBorderColor (white = unchanged) and its alpha
    const col = d.border || [1, 1, 1, 1];
    let out = cv;
    if (col[0] < 0.999 || col[1] < 0.999 || col[2] < 0.999) {
      out = document.createElement('canvas'); out.width = W; out.height = H;
      const t = out.getContext('2d');
      t.drawImage(cv, 0, 0);
      t.globalCompositeOperation = 'multiply'; t.fillStyle = rgba([col[0], col[1], col[2], 1]); t.fillRect(0, 0, W, H);
      t.globalCompositeOperation = 'destination-in'; t.drawImage(cv, 0, 0); // keep the original alpha shape
    }
    ctx.save(); ctx.globalAlpha = col[3] == null ? 1 : col[3];
    ctx.drawImage(out, s.l, s.t, s.w, s.h);
    ctx.restore();
  }

  const inks = []; // text ink rects for debug
  function inkOf(n, r, ti) {
    const lw = Math.max(0, ...ti.lines.map((l) => measure(l, n.size)));
    const th = ti.lines.length * ti.lineH;
    let x = r.l;
    if (n.justifyH === 'RIGHT') x = r.l + r.w - lw; else if (n.justifyH === 'CENTER') x = r.l + (r.w - lw) / 2;
    let y = r.t + (r.h - th) / 2;
    if (n.justifyV === 'TOP') y = r.t; else if (n.justifyV === 'BOTTOM') y = r.t + r.h - th;
    return { x, y, w: lw, h: th };
  }

  const deferred = []; // dialog borders: drawn last so they sit above the parchment inset
  for (const d of tree.draw) {
    const n = nodes[d.id];
    const clip = clipOf(n);
    ctx.save();
    if (clip) { ctx.beginPath(); ctx.rect(clip.l, clip.t, Math.max(0, clip.r - clip.l), Math.max(0, clip.b - clip.t)); ctx.clip(); }
    drawOne(d, n);
    ctx.restore();
  }
  function drawOne(d, n) {
    if (d.kind === 'line') {
      const a = n.start && pointOfAnchor(n.start, n), b = n['end'] && pointOfAnchor(n['end'], n);
      if (!a || !b) return;
      ctx.strokeStyle = rgba(d.color); ctx.lineWidth = d.thickness || 1; ctx.lineCap = 'butt';
      ctx.beginPath(); ctx.moveTo(a[0], a[1]); ctx.lineTo(b[0], b[1]); ctx.stroke();
      return;
    }
    const r = rectOf(d.id);
    if (!r) return;
    if (d.kind === 'backdrop') {
      const s = snap(r);
      if (/UI-DialogBox-Border/i.test(d.edgeFile || '')) {
        if (d.bg) { ctx.fillStyle = rgba(d.bg); ctx.fillRect(s.l, s.t, s.w, s.h); }
        deferred.push({ s, d });
        return;
      }
      if (d.bg) { ctx.fillStyle = rgba(d.bg); ctx.fillRect(s.l, s.t, s.w, s.h); }
      if (d.border) { ctx.strokeStyle = rgba(d.border); ctx.lineWidth = d.edge || 1; ctx.strokeRect(s.l + 0.5, s.t + 0.5, s.w - 1, s.h - 1); }
    } else if (d.kind === 'texture') {
      const s = snap(r);
      if (d.path || d.atlas) {
        // Textured region: only the quest parchment is approximated, everything else draws nothing.
        if (/QuestBG|Parchment/i.test((d.path || '') + '|' + (d.atlas || ''))) drawParchment(s, d.color[3]);
        return;
      }
      ctx.fillStyle = rgba(d.color); ctx.fillRect(s.l, s.t, s.w, s.h);
    } else if (d.kind === 'close') {
      const s = snap({ l: r.l + 4, t: r.t + 4, w: r.w - 8, h: r.h - 8 });
      ctx.fillStyle = 'rgba(70,20,20,0.9)'; ctx.fillRect(s.l, s.t, s.w, s.h);
      ctx.strokeStyle = '#c9a227'; ctx.lineWidth = 1; ctx.strokeRect(s.l + 0.5, s.t + 0.5, s.w - 1, s.h - 1);
      ctx.strokeStyle = '#e8d9a0'; ctx.lineWidth = 2; ctx.beginPath();
      const m = 6; ctx.moveTo(s.l + m, s.t + m); ctx.lineTo(s.l + s.w - m, s.t + s.h - m);
      ctx.moveTo(s.l + s.w - m, s.t + m); ctx.lineTo(s.l + m, s.t + s.h - m); ctx.stroke();
    } else if (d.kind === 'text') {
      const ti = textInfo.get(d.id);
      if (!ti) return;
      ctx.font = `${n.size}px ${FAMILY}`;
      ctx.textBaseline = 'middle';
      const ink = inkOf(n, r, ti);
      ti.lines.forEach((line, i) => {
        const lw = measure(line, n.size);
        let x = r.l;
        if (n.justifyH === 'RIGHT') x = r.l + r.w - lw; else if (n.justifyH === 'CENTER') x = r.l + (r.w - lw) / 2;
        const y = ink.y + (i + 0.5) * ti.lineH + 0.5;
        const sh = n.shadow, sa = sh && sh.color ? sh.color[3] * d.color[3] : 0;
        if (sh && (sh.x !== 0 || sh.y !== 0) && sa > 0) {
          ctx.fillStyle = rgba([sh.color[0], sh.color[1], sh.color[2], sa]); ctx.fillText(line, x + sh.x, y - sh.y);
        }
        ctx.fillStyle = rgba(d.color); ctx.fillText(line, x, y);
      });
      inks.push({ id: d.id, text: n.text, ink, rect: r, ti, n, clip: clipOf(n) });
    }
  }

  for (const { s, d } of deferred) drawDialogBorder(s, d);

  // ---- debug analysis
  const issues = [];
  const flagged = new Set();
  const rnd = (v) => Math.round(v * 10) / 10;
  const rs = (r) => `[${rnd(r.l != null ? r.l - (main ? main.l : 0) : r.x - (main ? main.l : 0))},${rnd((r.t != null ? r.t : r.y) - (main ? main.t : 0))},${rnd(r.w)}x${rnd(r.h)}]`;
  for (const it of inks) {
    const { n, ti, rect, ink } = it;
    const boxed = !ti.natural;
    if (ti.truncated) { issues.push({ type: 'truncated', text: n.text, shown: ti.lines.join(' / '), rect: rs(rect), measured: rnd(measure(n.text, n.size)), box: rnd(rect.w) }); flagged.add(it.id); }
    // Wrapping is allowed (the addon opts in per text); a wrapped text only becomes an issue
    // if it then overlaps something or leaves the frame, which the checks below catch.
    if (ti.overflow) { issues.push({ type: 'overflow', text: n.text, rect: rs(rect), measured: rnd(ink.w), box: rnd(rect.w) }); flagged.add(it.id); }
    if (main && (ink.x < main.l - 0.5 || ink.y < main.t - 0.5 || ink.x + ink.w > main.l + main.w + 0.5 || ink.y + ink.h > main.t + main.h + 0.5)) {
      issues.push({ type: 'outside-frame', text: n.text, rect: rs(ink), measured: rnd(ink.w), box: rnd(rect.w) }); flagged.add(it.id);
    }
  }
  // Text that sticks out of its parent frame's visible bounds (parent rect, narrowed by clipping ancestors).
  for (const it of inks) {
    const { n, ink } = it;
    if (n.parent == null || n.parent === tree.mainFrame) continue;
    const pr = rectOf(n.parent);
    if (!pr || pr.w <= 0 || pr.h <= 0 || nodes[n.parent] === UIPARENT) continue;
    let b = { l: pr.l, t: pr.t, r: pr.l + pr.w, b: pr.t + pr.h };
    if (it.clip) b = { l: Math.max(b.l, it.clip.l), t: Math.max(b.t, it.clip.t), r: Math.min(b.r, it.clip.r), b: Math.min(b.b, it.clip.b) };
    if (ink.x < b.l - 0.5 || ink.y < b.t - 0.5 || ink.x + ink.w > b.r + 0.5 || ink.y + ink.h > b.b + 0.5) {
      issues.push({ type: 'outside-parent', text: n.text, rect: rs(ink), measured: rnd(ink.w), box: rnd(b.r - b.l) }); flagged.add(it.id);
    }
  }
  for (let i = 0; i < inks.length; i++) for (let j = i + 1; j < inks.length; j++) {
    const a = inks[i].ink, b = inks[j].ink;
    const ix = Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x);
    const iy = Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y);
    if (ix > 1 && iy > 2) {
      issues.push({ type: 'overlap', text: inks[i].text, other: inks[j].text, rect: rs(a), otherRect: rs(b), measured: rnd(a.w), box: rnd(b.w) });
      flagged.add(inks[i].id); flagged.add(inks[j].id);
    }
  }
  if (opt.debug) {
    ctx.strokeStyle = 'rgba(255,40,40,1)'; ctx.lineWidth = 1;
    for (const it of inks) if (flagged.has(it.id)) {
      const e = it.ink; ctx.strokeRect(Math.round(e.x) - 0.5, Math.round(e.y) - 0.5, Math.ceil(e.w) + 1, Math.ceil(e.h) + 1);
    }
  }

  drawTip();
  function drawTip() {
    if (!tipBox) return;
    const { tx, ty, tw, th, rowsT, pad } = tipBox;
    ctx.fillStyle = 'rgba(8,10,26,0.94)'; ctx.fillRect(tx, ty, tw, th);
    ctx.strokeStyle = 'rgba(110,120,150,1)'; ctx.lineWidth = 1; ctx.strokeRect(tx + 0.5, ty + 0.5, tw - 1, th - 1);
    ctx.textBaseline = 'middle';
    let y = ty + pad;
    for (const rw of rowsT) {
      ctx.font = `${rw.size}px ${FAMILY}`;
      const cy = y + rw.h / 2 + 0.5;
      ctx.fillStyle = 'rgba(0,0,0,1)'; ctx.fillText(rw.ln.l || '', tx + pad + 1, cy + 1);
      ctx.fillStyle = rgba([rw.ln.lr, rw.ln.lg, rw.ln.lb, 1]); ctx.fillText(rw.ln.l || '', tx + pad, cy);
      if (rw.ln.r != null) {
        const rwid = measure(String(rw.ln.r), rw.size), rx = tx + tw - pad - rwid;
        ctx.fillStyle = 'rgba(0,0,0,1)'; ctx.fillText(String(rw.ln.r), rx + 1, cy + 1);
        ctx.fillStyle = rgba([rw.ln.rr, rw.ln.rg, rw.ln.rb, 1]); ctx.fillText(String(rw.ln.r), rx, cy);
      }
      y += rw.h;
    }
  }
  return { cw, ch, issues, warnings };
}

(async () => {
  const browser = await chromium.launch();
  try {
    const page = await browser.newPage({ deviceScaleFactor: opt.scale, viewport: { width: 1700, height: 1100 } });
    await page.setContent(`<html><head><style>${FONT_CSS}</style></head><body style="margin:0;background:#111"><canvas id="c" style="display:block"></canvas></body></html>`);
    const res = await page.evaluate(pageMain, [tree, opt]);
    await page.setViewportSize({ width: res.cw, height: res.ch });
    await page.locator('#c').screenshot({ path: pos[1] });
    for (const w of res.warnings) console.error('[render] ' + w);
    if (opt.debug) {
      console.log(`== ${pos[0]} (${tree.locale}) -> ${res.issues.length} issue(s)`);
      for (const i of res.issues) console.log(`  ${i.type}: "${i.text}"${i.other ? ` vs "${i.other}"` : ''} rect=${i.rect}${i.otherRect ? ' other=' + i.otherRect : ''} measured=${i.measured} box=${i.box}${i.shown ? ' shown="' + i.shown + '"' : ''}${i.lines ? ' lines=' + i.lines : ''}`);
    }
  } finally { await browser.close(); }
})().catch((e) => { console.error(e); process.exit(1); });
