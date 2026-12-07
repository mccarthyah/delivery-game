#!/usr/bin/env node
/**
 * Offline preview renderer for "Sometime Between 11 and 3".
 *
 * The sandbox has no GPU, so this script draws the *actual generated scene*
 * (geometry exported from Godot via tests/export_scene_data.gd) with the same
 * orthographic camera projection the game uses, including the foreground
 * silhouette behaviour. It is a documentation aid, not the game.
 *
 *   node tools/preview/render.js
 */
const fs = require('fs');
const path = require('path');
const { createCanvas } = require(process.env.NAPI_CANVAS || '/tmp/napi/node_modules/@napi-rs/canvas');

const DATA = JSON.parse(fs.readFileSync(process.env.SCENE_JSON || '/tmp/scene_data.json', 'utf8'));
const W = 1600;
const H = 900;

// --- tiny vector math -------------------------------------------------------
const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const add = (a, b) => [a[0] + b[0], a[1] + b[1], a[2] + b[2]];
const mul = (a, s) => [a[0] * s, a[1] * s, a[2] * s];
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const norm = (a) => { const l = Math.hypot(...a) || 1; return [a[0] / l, a[1] / l, a[2] / l]; };
const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
const mix = (a, b, t) => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];
const hex = (h) => [parseInt(h.slice(0, 2), 16) / 255, parseInt(h.slice(2, 4), 16) / 255, parseInt(h.slice(4, 6), 16) / 255];
const css = (c, a = 1) => `rgba(${Math.round(clamp(c[0], 0, 1) * 255)},${Math.round(clamp(c[1], 0, 1) * 255)},${Math.round(clamp(c[2], 0, 1) * 255)},${a})`;

function camera(focus, sizeMul = 1) {
  const eye = add(focus, DATA.cam_offset);
  const fwd = norm(sub(focus, eye));
  const right = norm(cross(fwd, [0, 1, 0]));
  const up = cross(right, fwd);
  return { eye, fwd, right, up, half: (DATA.cam_size * sizeMul) / 2 };
}

function project(cam, p) {
  const d = sub(p, cam.eye);
  const z = dot(d, cam.fwd);
  const x = dot(d, cam.right);
  const y = dot(d, cam.up);
  const aspect = W / H;
  return [W / 2 + (x / (cam.half * aspect)) * (W / 2), H / 2 - (y / cam.half) * (H / 2), z];
}

// --- shading ----------------------------------------------------------------
const SUN = norm([0.55, 0.78, 0.32]); // roughly the -55deg / -40deg sun
const SKY = hex('a9bdd7');
const HORIZON = hex('f2d9ae');
const GROUND = hex('cdbb9e');
const PAPER = hex('f5edda');
const INK = hex('24202b');
const ROAD = hex('565762');
const DASH = hex('f2e6bd');
const SIDEWALK = hex('e6e0d0');
const GRASS = hex('8fae83');

function faceShade(base, normal, isGround) {
  const l = clamp(dot(normal, SUN), 0, 1);
  const ambient = isGround ? 0.62 : 0.55;
  return mul(base, ambient + 0.42 * l);
}

// --- primitives -------------------------------------------------------------
const polys = [];

function clipNear(pts, cam, near = 3.0) {
  // Sutherland-Hodgman clip of a 3D polygon against dot(P-eye, fwd) >= near.
  const out = [];
  const n = pts.length;
  const dist = (q) => dot(sub(q, cam.eye), cam.fwd) - near;
  for (let i = 0; i < n; i++) {
    const a = pts[i];
    const b = pts[(i + 1) % n];
    const da = dist(a);
    const db = dist(b);
    if (da >= 0) out.push(a);
    if ((da >= 0) !== (db >= 0)) {
      const t = da / (da - db);
      out.push([a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t]);
    }
  }
  return out;
}

function quad(p, colour, depth, group = 0) {
  polys.push({ p, colour, depth, group });
}

// Project a 3D polygon, clipping it to the camera's near plane first.
function groundPoly(cam, pts3, colour, depth) {
  const clipped = clipNear(pts3, cam);
  if (clipped.length < 3) return;
  const pts = clipped.map((q) => project(cam, q));
  quad(pts, colour, depth, 0);
}

function box(cam, centre, size, colour, opts = {}) {
  const group = opts.group || 0;
  const [cx, cy, cz] = centre;
  const [sx, sy, sz] = size;
  const x0 = cx - sx / 2, x1 = cx + sx / 2;
  const y0 = cy - sy / 2, y1 = cy + sy / 2;
  const z0 = cz - sz / 2, z1 = cz + sz / 2;
  // +Z (south, camera side), -X (west), top.
  const faces = [
    { n: [0, 0, 1], q: [[x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1]], shade: 1.0 },
    { n: [0, 0, -1], q: [[x1, y0, z0], [x0, y0, z0], [x0, y1, z0], [x1, y1, z0]], shade: 0.72 },
    { n: [-1, 0, 0], q: [[x0, y0, z0], [x0, y0, z1], [x0, y1, z1], [x0, y1, z0]], shade: 0.86 },
    { n: [1, 0, 0], q: [[x1, y0, z1], [x1, y0, z0], [x1, y1, z0], [x1, y1, z1]], shade: 0.78 },
    { n: [0, 1, 0], q: [[x0, y1, z1], [x1, y1, z1], [x1, y1, z0], [x0, y1, z0]], shade: 0.98 },
  ];
  for (const f of faces) {
    if (opts.cull && f.n[0] === 1) continue;
    if (dot(f.n, norm(sub(cam.eye, centre))) <= 0) continue; // backface
    const pts = f.q.map((p) => project(cam, p));
    const depth = pts.reduce((s, p) => s + p[2], 0) / 4;
    const lit = mul(colour, f.shade);
    const shaded = faceShade(lit, f.n, f.n[1] === 1);
    // Group 0 = top/rear faces, group 1 = the camera-facing faces.
    const g = (f.n[1] === 1 || f.n[2] === -1) ? 0 : 1;
    if (opts.flat) {
      quad(pts, opts.flat, depth + (g === 1 ? 0 : 0.05), g);
    } else {
      quad(pts, shaded, depth, g);
    }
  }
}

function cyl(cam, centre, r, h, colour) {
  const seg = 14;
  const top = [];
  const bot = [];
  for (let i = 0; i < seg; i++) {
    const a = (i / seg) * Math.PI * 2;
    top.push([centre[0] + Math.cos(a) * r, centre[1] + h / 2, centre[2] + Math.sin(a) * r]);
    bot.push([centre[0] + Math.cos(a) * r, centre[1] - h / 2, centre[2] + Math.sin(a) * r]);
  }
  for (let i = 0; i < seg; i++) {
    const j = (i + 1) % seg;
    const mid = [(top[i][0] + top[j][0]) / 2, centre[1], (top[i][2] + top[j][2]) / 2];
    const n = norm([mid[0] - centre[0], 0, mid[2] - centre[2]]);
    if (dot(n, norm(sub(cam.eye, mid))) <= 0) continue;
    const pts = [top[i], top[j], bot[j], bot[i]].map((p) => project(cam, p));
    const depth = pts.reduce((s, p) => s + p[2], 0) / 4;
    quad(pts, mul(colour, 0.7 + 0.5 * clamp(dot(n, SUN), 0, 1)), depth);
  }
  const capPts = top.map((p) => project(cam, p));
  quad(capPts, mul(colour, 1.05), capPts.reduce((s, p) => s + p[2], 0) / seg);
}

// --- scene painting ---------------------------------------------------------
function paintGround(ctx, cam, focus) {
  // Sky gradient down to a soft "distance" band.
  const g = ctx.createLinearGradient(0, 0, 0, H);
  g.addColorStop(0, css(SKY));
  g.addColorStop(0.55, css(mix(SKY, HORIZON, 0.8)));
  g.addColorStop(1, css(HORIZON));
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, W, H);

  // Ground: a flat warm plane. The horizon is handled by the sky band above.
  const gg = ctx.createLinearGradient(0, 240, 0, H);
  gg.addColorStop(0, css(mix(GROUND, HORIZON, 0.35)));
  gg.addColorStop(1, css(mul(GROUND, 0.97)));
  ctx.fillStyle = gg;
  ctx.fillRect(0, 240, W, H - 240);

  // Distant skyline blocks (silhouettes near the horizon).
  const rng = seededRng(42);
  for (let i = 0; i < 34; i++) {
    const side = rng() < 0.75 ? -1 : 1;
    const x = -240 + rng() * 480;
    const z = -175 - rng() * 45;
    const h = 14 + rng() * 46;
    const w = 12 + rng() * 24;
    const col = mix(hex('c3c8d2'), PAPER, 0.25);
    box(cam, [x, h / 2, z], [w, h, w * 0.9], col, { flat: css(mix(col, HORIZON, 0.35), 0.9) });
  }
  flush(ctx);

  // Sidewalk plazas (cells that have no building) get a paving slab.
  const C = DATA.city.cell;
  const S = DATA.city.street;
  // The single park the generator places at cell (4, 4).
  {
    const cx = -C * (4 + 0.5);
    const cz = -C * (4 + 0.5);
    box(cam, [cx, 0.08, cz], [C - S, 0.16, C - S], hex('8fae83'));
    flush(ctx);
  }
  // Street ribbons on top of the paving.
  const roads = [];
  for (let i = -2; i < DATA.city.ew_roads + 2; i++) roads.push({ axis: 'x', at: -C * i });
  for (let i = -2; i < DATA.city.ns_roads + 2; i++) roads.push({ axis: 'z', at: -C * i });
  for (const r of roads) {
    const len = 260;
    const q = r.axis === 'x'
      ? [[-len, 0.03, r.at - S / 2], [len, 0.03, r.at - S / 2], [len, 0.03, r.at + S / 2], [-len, 0.03, r.at + S / 2]]
      : [[r.at - S / 2, 0.03, -len], [r.at + S / 2, 0.03, -len], [r.at + S / 2, 0.03, len], [r.at - S / 2, 0.03, len]];
    groundPoly(cam, q, mul(ROAD, 1.02), 900);
  }
  flush(ctx);

  // Centre dashes (only on the main streets).
  for (const r of roads) {
    if (Math.abs(r.at) > 0.01) continue;
    for (let d = -200; d < 200; d += 10) {
      const dq = r.axis === 'x'
        ? [[d, 0.05, r.at - 0.12], [d + 2.2, 0.05, r.at - 0.12], [d + 2.2, 0.05, r.at + 0.12], [d, 0.05, r.at + 0.12]]
        : [[r.at - 0.12, 0.05, d], [r.at - 0.12, 0.05, d + 2.2], [r.at + 0.12, 0.05, d + 2.2], [r.at + 0.12, 0.05, d]];
      groundPoly(cam, dq, DASH, 880);
    }
  }
  flush(ctx);

  // Job markers: pickup / dropoff rings and a floating tag.
  for (const m of [DATA.city.pickup, DATA.city.dropoff]) {
    const isPickup = m === DATA.city.pickup;
    const ring = [];
    for (let i = 0; i < 28; i++) {
      const a = (i / 28) * Math.PI * 2;
      ring.push([m[0] + Math.cos(a) * 2.6, 0.08, m[1] + Math.sin(a) * 2.6]);
    }
    const rp = ring.map((p2) => project(cam, p2));
    ctx.fillStyle = css(hex(isPickup ? '2e7d74' : 'd06a4b'), 0.85);
    ctx.beginPath();
    ctx.moveTo(rp[0][0], rp[0][1]);
    for (let i = 1; i < rp.length; i++) ctx.lineTo(rp[i][0], rp[i][1]);
    ctx.closePath();
    ctx.fill();
    // Label billboard above the ring.
    const lp = project(cam, [m[0], 5.2, m[1]]);
    ctx.font = 'bold 46px sans-serif';
    ctx.textAlign = 'center';
    ctx.lineWidth = 8;
    ctx.strokeStyle = css(PAPER, 0.9);
    ctx.strokeText(isPickup ? 'P' : 'D', lp[0], lp[1]);
    ctx.fillStyle = css(mul(hex(isPickup ? '2e7d74' : 'd06a4b'), 0.85));
    ctx.fillText(isPickup ? 'P' : 'D', lp[0], lp[1]);
    ctx.textAlign = 'left';
  }
}

function seededRng(seed) {
  let s = seed >>> 0;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 4294967296;
  };
}

function paintBuildings(ctx, cam, lift, focus) {
  const focusDepth = dot(sub([focus[0], 1.1, focus[2]], cam.eye), cam.fwd);
  const liftSet = lift instanceof Set ? lift : null;
  const list = [];
  for (const b of DATA.buildings) {
    // Occlusion: building centre between camera and the courier, and the
    // courier's ground cell touches the building footprint.
    const c = [b.x, 0.9, b.z];
    const d = dot(sub(c, cam.eye), cam.fwd);
    const shift = (DATA.cam_offset[2] / DATA.cam_offset[1]) * b.h;
    const overX = focus[0] > b.x - b.w / 2 - 0.5 && focus[0] < b.x + b.w / 2 + 0.5;
    const overZ = focus[2] > b.z - b.d / 2 - shift - 0.4 && focus[2] < b.z + b.d / 2 + 0.4;
    const occludes = (liftSet ? liftSet.has(b) : lift && overX && overZ);
    list.push({ b, depth: d, occludes });
  }
  list.sort((a, b) => b.depth - a.depth);
  for (const item of list) {
    if (item.occludes) continue; // drawn later as ink
    const b = item.b;
    const wall = hex(b.wall);
    const roof = hex(b.roof);
    const centre = [b.x, b.h / 2, b.z];
    // Body (only south + west faces are visible from this angle).
    box(cam, centre, [b.w, b.h, b.d], wall);
    // Window bands on the south face.
    const floors = Math.max(0, Math.floor((b.h - 2.2) / 2.6));
    for (let f = 0; f < floors; f++) {
      const y = 2.0 + f * 2.6;
      if (y + 0.5 > b.h - 0.3) break;
      const bandZ = b.z + b.d / 2 + 0.03;
      const bw = b.w * 0.8;
      const q = [
        [b.x - bw / 2, y - 0.25, bandZ], [b.x + bw / 2, y - 0.25, bandZ],
        [b.x + bw / 2, y + 0.25, bandZ], [b.x - bw / 2, y + 0.25, bandZ],
      ].map((p) => project(cam, p));
      const depth = q.reduce((s, p) => s + p[2], 0) / 4;
      quad(q, mul(roof, 0.82), depth - 0.1);
    }
    // Roof cap + water tank.
    box(cam, [b.x, b.h + 0.2, b.z], [b.w + 0.2, 0.45, b.d + 0.2], roof);
    if (b.h > 10) {
      cyl(cam, [b.x + b.w * 0.2, b.h + 1.4, b.z - b.d * 0.15], 1.2, 2.2, mix(roof, [1, 1, 1], 0.12));
    }
  }
  // Buildings in the courier's way become frosted paper: pale and flat,
  // with faint floor lines so the shape still reads as a building.
  for (const item of list) {
    if (!item.occludes) continue;
    const b = item.b;
    const ghost = mix(hex(b.wall), PAPER, 0.72);
    box(cam, [b.x, b.h / 2, b.z], [b.w, b.h, b.d], ghost, { flat: css(ghost, 0.88) });
    const floors = Math.max(0, Math.floor((b.h - 1.8) / 2.4));
    for (let f = 0; f < floors; f++) {
      const y = 1.6 + f * 2.4;
      if (y + 0.5 > b.h - 0.3) break;
      const bandZ = b.z + b.d / 2 + 0.03;
      const q = [
        [b.x - b.w * 0.4, y - 0.18, bandZ], [b.x + b.w * 0.4, y - 0.18, bandZ],
        [b.x + b.w * 0.4, y + 0.18, bandZ], [b.x - b.w * 0.4, y + 0.18, bandZ],
      ];
      groundPoly(cam, q, mix(ghost, INK, 0.16), 1);
    }
  }
}

function paintCourier(ctx, cam, focus, tier, facing = 0, ink = false) {
  const parts = DATA.courier_tiers[tier].parts;
  for (const p of parts) {
    const c = [focus[0] + p.pos[0], p.pos[1], focus[2] + p.pos[2]];
    const col = ink ? INK : hex(p.colour);
    if (p.type === 'box') {
      box(cam, c, p.size, col, ink ? { flat: css(INK) } : {});
    } else {
      if (ink) {
        // Flat disc for ink mode.
        const ring = [];
        const top = c[1] + p.h / 2;
        for (let i = 0; i < 16; i++) {
          const a = (i / 16) * Math.PI * 2;
          ring.push([c[0] + Math.cos(a) * p.r, top, c[2] + Math.sin(a) * p.r]);
        }
        groundPoly(cam, ring, INK, 1);
      } else {
        cyl(cam, c, p.r, p.h, col);
      }
    }
  }
}

function flush(ctx) {
  // Ground first, then group 0, then group 1 — each depth-sorted.
  const order = (a, b) => a.depth - b.depth;
  const layers = [
    polys.filter((p) => p.depth >= 800).sort(order),
    polys.filter((p) => p.depth < 800 && p.group === 0).sort(order),
    polys.filter((p) => p.depth < 800 && p.group === 1).sort(order),
  ];
  const ordered = [].concat(...layers);
  polys.length = 0;
  for (const poly of ordered) {
    const c = typeof poly.colour === 'string' ? poly.colour : css(poly.colour);
    ctx.fillStyle = c;
    ctx.beginPath();
    ctx.moveTo(poly.p[0][0], poly.p[0][1]);
    for (let i = 1; i < poly.p.length; i++) ctx.lineTo(poly.p[i][0], poly.p[i][1]);
    ctx.closePath();
    ctx.fill();
    // Hairline overlap kills anti-aliasing seams between coplanar faces.
    ctx.strokeStyle = c;
    ctx.lineWidth = 0.5;
    ctx.stroke();
  }
  polys.length = 0;
}

// --- frames -----------------------------------------------------------------
function frame(opts) {
  const canvas = createCanvas(W, H);
  const ctx = canvas.getContext('2d');
  const focus = opts.focus;
  const cam = camera(focus, opts.sizeMul || 1);
  paintGround(ctx, cam, focus);
  paintBuildings(ctx, cam, opts.lift, focus);
  paintCourier(ctx, cam, focus, opts.tier, 0);
  flush(ctx);
  if (opts.caption) {
    ctx.fillStyle = 'rgba(245,237,218,0.94)';
    ctx.fillRect(0, H - 56, W, 56);
    ctx.fillStyle = css(INK);
    ctx.font = '21px sans-serif';
    ctx.fillText(opts.caption, 26, H - 22);
  }
  return canvas;
}

const outDir = process.argv[2] || path.join(__dirname, '../../docs/preview');
fs.mkdirSync(outDir, { recursive: true });


// --- touch controls overlay -------------------------------------------------
// A faithful sketch of scripts/ui/touch_controls.gd: same radii, margins and
// button geometry, scaled to the 1600x900 render.
function paintTouchControls(ctx, opts = {}) {
  const ink = INK;
  const paper = PAPER;
  const RADIUS = 132;
  const PAD = RADIUS * 2 + 20;
  const clampL = 26;
  const cx = clampL + PAD / 2;
  const cy = H - 26 - PAD / 2;

  // D-pad: four arrow cells in a ring, up held (matches the in-game default).
  const held = opts.held || ['move_up'];
  const cell = PAD / 2;
  const gap = cell * 0.06;
  const arrows = [
    ['move_up', 0, -1], ['move_down', 0, 1],
    ['move_left', -1, 0], ['move_right', 1, 0],
  ];
  for (const [name, dx, dy] of arrows) {
    const on = held.includes(name);
    const ccx = cx + dx * cell * 0.5;
    const ccy = cy + dy * cell * 0.5;
    const r = cell * 0.5 - gap;
    ctx.fillStyle = css(paper, on ? 0.95 : 0.5);
    ctx.fillRect(ccx - r, ccy - r, r * 2, r * 2);
    ctx.strokeStyle = css(ink); ctx.lineWidth = 3;
    ctx.strokeRect(ccx - r, ccy - r, r * 2, r * 2);
    // Arrow, pointing outward.
    const a = cell * 0.26;
    const tip = [ccx + dx * a, ccy + dy * a];
    const back = [ccx - dx * a * 0.7, ccy - dy * a * 0.7];
    const sx = -dy * a * 0.85, sy = dx * a * 0.85;
    ctx.fillStyle = css(ink);
    ctx.beginPath();
    ctx.moveTo(tip[0], tip[1]);
    ctx.lineTo(back[0] + sx, back[1] + sy);
    ctx.lineTo(back[0] - sx, back[1] - sy);
    ctx.closePath(); ctx.fill();
  }
  ctx.strokeStyle = css([1, 1, 1], 0.28); ctx.lineWidth = 3;
  ctx.beginPath(); ctx.arc(cx, cy, cell * 0.34, 0, Math.PI * 2); ctx.stroke();

  // Right cluster: ride + pause above a wide turbo.
  const AB = 88;
  const TB = 104;
  const CW = AB * 2 + 20;
  const CH = TB + AB + 34;
  const ax = W - 26 - CW;
  // Leave room for the 900px frame's caption strip so nothing is clipped.
  const ay = H - 60 - CH;
  const circle = (x, y, r, fill) => {
    ctx.fillStyle = css(paper, fill);
    ctx.beginPath(); ctx.arc(x, y, r, 0, Math.PI * 2); ctx.fill();
    ctx.strokeStyle = css(ink); ctx.lineWidth = 3;
    ctx.beginPath(); ctx.arc(x, y, r, 0, Math.PI * 2); ctx.stroke();
  };

  // Ride.
  const rx = ax + AB / 2, ry = ay + AB / 2;
  circle(rx, ry, AB / 2 - 2, 0.78);
  {
    const whe = AB * 0.5 * 0.27;
    const lw = [rx - whe * 1.5, ry + whe * 0.7];
    const rw = [rx + whe * 1.5, ry + whe * 0.7];
    ctx.strokeStyle = css(ink); ctx.lineWidth = 2.4;
    ctx.beginPath(); ctx.arc(lw[0], lw[1], whe, 0, Math.PI * 2); ctx.stroke();
    ctx.beginPath(); ctx.arc(rw[0], rw[1], whe, 0, Math.PI * 2); ctx.stroke();
    const seat = [rx - whe * 0.5, ry - whe * 1.25];
    const bars = [rx + whe * 0.85, ry - whe * 1.35];
    ctx.beginPath();
    ctx.moveTo(lw[0], lw[1]); ctx.lineTo(seat[0], seat[1]);
    ctx.lineTo(rw[0], rw[1]); ctx.lineTo(bars[0], bars[1]);
    ctx.stroke();
    ctx.beginPath(); ctx.moveTo(bars[0], bars[1]); ctx.lineTo(lw[0], lw[1]); ctx.stroke();
  }

  // Pause.
  const px = ax + AB + 20 + AB / 2, py = ay + AB / 2;
  circle(px, py, AB / 2 - 2, 0.78);
  {
    const w = AB * 0.5 * 0.17, h = AB * 0.5 * 0.72;
    ctx.fillStyle = css(ink);
    ctx.fillRect(px - w * 3.4, py - h / 2, w, h);
    ctx.fillRect(px + w * 2.4, py - h / 2, w, h);
  }

  // Turbo.
  const tx = ax + CW / 2, ty = ay + AB + 34 + TB / 2;
  ctx.fillStyle = opts.turbo ? css([0.91, 0.64, 0.24], 0.95) : css(paper, 0.72);
  ctx.beginPath(); ctx.arc(tx, ty, TB / 2 - 2, 0, Math.PI * 2); ctx.fill();
  ctx.strokeStyle = css(ink); ctx.lineWidth = 3;
  ctx.beginPath(); ctx.arc(tx, ty, TB / 2 - 2, 0, Math.PI * 2); ctx.stroke();
  {
    const pts = [[6, -24], [-12, 3], [1, 3], [-5, 24], [14, -4], [2, -4]]
      .map(([x, y]) => [tx + x, ty + y]);
    ctx.fillStyle = css(ink);
    ctx.beginPath();
    pts.forEach(([x, y], i) => (i ? ctx.lineTo(x, y) : ctx.moveTo(x, y)));
    ctx.closePath(); ctx.fill();
  }
}

// 1) City overview from the default game camera, courier mid-street.
const overview = frame({
  focus: [-9, 0, -10],
  lift: false, tier: 1, sizeMul: 1.0,
  caption: 'Downtown: the generated grid, a courier on a bicycle, the teal pickup ring ahead',
});
fs.writeFileSync(path.join(outDir, 'city_overview.png'), overview.toBuffer('image/png'));

// 1b) The same frame as a phone sees it: pads drawn over the city, with the
// HUD's bottom line and minimap lifted clear of them (as hud.gd now does).
const phone = createCanvas(W, H);
const pctx = phone.getContext('2d');
pctx.drawImage(overview, 0, 0);
// Minimap first: it sits above the pads, which are drawn over everything.
const mw = 196, mx = W - 224, my = H - 470;
pctx.fillStyle = css(PAPER, 1);
pctx.fillRect(mx, my, mw, mw);
pctx.strokeStyle = css(INK); pctx.lineWidth = 2;
pctx.strokeRect(mx, my, mw, mw);
pctx.fillStyle = css(INK, 0.55);
pctx.font = '14px Georgia, serif';
pctx.textAlign = 'center';
pctx.fillText('minimap', mx + mw / 2, my + mw / 2);
// Pads on top of the scene.
paintTouchControls(pctx, { knobY: -38, turbo: false });
// The lifted bottom line (above the pads, clear of the capture caption).
pctx.fillStyle = css(INK, 0.85);
pctx.font = '600 18px Georgia, serif';
pctx.textAlign = 'center';
pctx.fillText('D-pad to drive  \u00b7  TURBO holds a boost  \u00b7  Ride switches wheels', W / 2, H - 300);
fs.writeFileSync(path.join(outDir, 'touch_controls.png'), phone.toBuffer('image/png'));

// 2) Silhouette demo: one block lifts to ink, the courier's outline survives.
const C = DATA.city.cell;
const candidates = DATA.buildings
  .filter((b) => b.z > -75 && b.z < -30 && Math.abs(b.x) < 30 && b.w > 5)
  .sort((a, b) => b.h - a.h);
const block = candidates[0] || DATA.buildings[0];
const courierPos = [block.x, 0, block.z - block.d / 2 - 0.8];
const camFocus = [block.x, 0, courierPos[2] + C * 0.9];

// Render everything, but only this block is "lifted".
const liftSet = new Set([block]);
const silCanvas = createCanvas(W, H);
const sctx = silCanvas.getContext('2d');
const camSil = camera(camFocus);
paintGround(sctx, camSil, courierPos);
paintBuildings(sctx, camSil, liftSet, courierPos);
flush(sctx); // ghosts land now...
paintCourier(sctx, camSil, courierPos, 1, 0, true);
flush(sctx); // ...and the ink figure paints on top of them.
// Crop tight around the action for the docs.
const zoom = 2.4;
const crop = createCanvas(W, H);
const zctx = crop.getContext('2d');
const srcW = W / zoom;
const srcH = H / zoom;
// Centre the crop on the courier's projected screen position.
const cps = project(camSil, [courierPos[0], 1.2, courierPos[2]]);
const cx = clamp(cps[0] - srcW / 2, 0, W - srcW);
const cy = clamp(cps[1] - srcH * 0.55, 0, H - srcH - 60);
zctx.imageSmoothingEnabled = false;
zctx.drawImage(silCanvas, cx, cy, srcW, srcH, 0, 0, W, H);
zctx.fillStyle = 'rgba(245,237,218,0.94)';
zctx.fillRect(0, H - 56, W, 56);
zctx.fillStyle = css(INK);
zctx.font = '21px sans-serif';
zctx.fillText('Silhouette pass: the block in front frosts to paper, the courier keeps its ink outline', 26, H - 22);
fs.writeFileSync(path.join(outDir, 'silhouette.png'), crop.toBuffer('image/png'));

// 3) The five transport tiers, each rendered at 1600x900 and cropped.
const ROW = 300;
const tiers = createCanvas(W, 5 * ROW);
const tctx = tiers.getContext('2d');
for (let t = 0; t < 5; t++) {
  // Two passes: first measure the vehicle's projected height, then render at a
  // zoom that fits it comfortably inside a ROW-tall strip.
  const measureCam = camera([0, 0, 0], 1 / 2.6);
  let mMin = Infinity, mMax = -Infinity;
  for (const p of DATA.courier_tiers[t].parts) {
    const foot = project(measureCam, [p.pos[0], p.pos[1], p.pos[2]]);
    const head = project(measureCam, [p.pos[0], p.pos[1] + (p.type === 'box' ? p.size[1] / 2 : p.h / 2), p.pos[2]]);
    mMin = Math.min(mMin, foot[1], head[1]);
    mMax = Math.max(mMax, foot[1], head[1]);
  }
  const wantSpan = ROW * 0.62;
  const zoom = Math.max(0.5, Math.min(3.0, (wantSpan / Math.max(1, mMax - mMin)) * 2.6));

  const canvas = createCanvas(W, H);
  const c2 = canvas.getContext('2d');
  c2.fillStyle = css(mix(PAPER, GROUND, 0.4));
  c2.fillRect(0, 0, W, H);
  const cam = camera([0, 0, 0], 1 / zoom);
  groundPoly(cam, [[-40, 0, -40], [40, 0, -40], [40, 0, 40], [-40, 0, 40]], mul(ROAD, 1.0), 900);
  flush(c2);
  for (const p of DATA.courier_tiers[t].parts) {
    const c = [p.pos[0], p.pos[1], p.pos[2]];
    if (p.type === 'box') box(cam, c, p.size, hex(p.colour));
    else cyl(cam, c, p.r, p.h, hex(p.colour));
  }
  flush(c2);
  // Crop a row around the vehicle's projected bounding box.
  let minY = Infinity, maxY = -Infinity;
  for (const p of DATA.courier_tiers[t].parts) {
    const foot = project(cam, [p.pos[0], p.pos[1], p.pos[2]]);
    const head = project(cam, [p.pos[0], p.pos[1] + (p.type === 'box' ? p.size[1] / 2 : p.h / 2), p.pos[2]]);
    minY = Math.min(minY, foot[1], head[1]);
    maxY = Math.max(maxY, foot[1], head[1]);
  }
  const midY = (minY + maxY) / 2 + 10;
  const sy = clamp(midY - ROW / 2, 0, H - ROW);
  tctx.drawImage(canvas, 0, sy, W, ROW, 0, t * ROW, W, ROW);
  tctx.fillStyle = 'rgba(245,237,218,0.92)';
  tctx.fillRect(0, t * ROW, 300, 44);
  tctx.fillStyle = css(INK);
  tctx.font = 'bold 22px sans-serif';
  tctx.fillText(['ON FOOT', 'BICYCLE', 'CAR', 'DRONE', 'SEMI'][t], 22, t * ROW + 30);
  tctx.strokeStyle = css(INK, 0.15);
  tctx.beginPath();
  tctx.moveTo(0, (t + 1) * ROW - 1);
  tctx.lineTo(W, (t + 1) * ROW - 1);
  tctx.stroke();
}
fs.writeFileSync(path.join(outDir, 'transport_tiers.png'), tiers.toBuffer('image/png'));

console.log('wrote previews to', outDir);
