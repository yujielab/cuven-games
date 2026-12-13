// 网页端牌桌几何的纯函数版（不碰 DOM）：照 monopoly-deal.html 的 layoutArcs / layoutMid / layoutHand / drawHandArc /
// oppLift / oppFit / 竖向 flex 一行行搬过来，DOM 量的尺寸换成按 CSS 算的。先在这里对着浏览器核对，再一行行翻成 Swift。
'use strict';
const ARC = { rise: 0.25, bend: 0.12, top: 9, cap: 18, out: 0.2 };
const ARC_FIT = { gap: 4, gapMax: 24, wcap: 160 };
const ZC = 4, ZMAX = 6, WARP = 0.45;
const FAN = { max: 22, per: 5.5, min: 6, step: 34, out: 0.2 };
const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));

function arcGeom(W, H, ext = 0, drop = Infinity) {
  const m = 2;
  const s = Math.max(6, Math.min(W * ARC.bend, H * Math.max(0.12, Math.min(ARC.rise, 0.14 + (H - 130) / 800))));
  const R1 = ((W / 2) ** 2 + s * s) / (2 * s);
  const phi = Math.asin(Math.min(0.9, (W / 2 + ext) / R1));
  const c = 1 - Math.cos(phi);
  const X = W / 2 + Math.max(0, ext - 16);
  const byDrop = Number.isFinite(drop) ? R1 - Math.hypot(X, Math.max(0, R1 + 2 * m - H - drop)) : Infinity;
  const Hb = Math.max(40, Math.min((H - 2 * m - R1 * c) / (1 - c), byDrop, R1 - W / 2 - ext - 60));
  return { phi, R1, R2: R1 - Hb, Hb, cx: W / 2, cy: m + R1, W, H };
}

function fanFor(n, hw, hh, cw, pad, hardL, hardR) {
  const rad = Math.PI / 180;
  const swing = (A) => hh * Math.sin(A * rad) - hw / 2 * (1 - Math.cos(A * rad));
  for (let A = Math.min(FAN.max, Math.max(FAN.min, FAN.per * (n - 1))); A >= FAN.min; A -= 1) {
    const room = cw + ((hardL ? 0 : 1) + (hardR ? 0 : 1)) * FAN.out * hw - 2 * swing(A) - (hardL ? 4 : 0) - (hardR ? 4 : 0);
    const step = Math.min(hw + 8, (room - hw) / (n - 1));
    const corner = hw / 2 * Math.sin(A * rad);
    if (step < FAN.step || corner > pad - 6) continue;
    const th = 2 * A / (n - 1);
    const R = step / (th * rad);
    const dip = R * (1 - Math.cos(A * rad));
    return { step, th, R, k: Math.min(1, (pad - 2 - corner) / dip), lean: swing(A) };
  }
  return null;
}

// 输入：W/H 视口，safe {t,r,b,l}，ratio，me/opp：{ items:[{kind,n,capW,capWT}], zc:[w,h] }，handN，stake
function layoutTable(inp) {
  const { W: VW, H: VH, safe, ratio } = inp;
  const short720 = VH <= 720, short620 = VH <= 620, short480 = VH <= 480;
  const css = {
    mh: short620 ? 56 : short720 ? 64 : clamp(VH * 0.09, 60, 88),
    oppx: (short720 ? clamp(VH * 0.09, 54, 80) : clamp(VH * 0.10, 60, 112)) + 10,
    hw: short620 ? clamp(Math.min(VW * 0.18, VH * 0.13), 52, 76) : short720 ? clamp(Math.min(VW * 0.16, VH * 0.09), 48, 72) : clamp(Math.min(VW * 0.205, VH * 0.105), 56, 100),
    minOpp: short480 ? 146 : short720 ? 129 : 150,
    minMe: short480 ? 142 : short720 ? 125 : 150,
    btn: short720 ? 48 : 52,
    gap: 6,
    gpl: Math.max(10, safe.l), gpr: Math.max(10, safe.r),
  };
  const st = { oup: 0, zcut: 0, mfl: 0, zoneTh: {}, arcScroll: {}, oppFitN: 0, oppFitDone: false, midFloorN: 0, oppLiftDone: false };
  let out = null;
  for (let pass = 0; pass < 12; pass++) {
    out = onePass(inp, css, st);
    const grew = out.grew;
    if (grew) continue;
    if (oppLift(out, st)) continue;
    if (oppFit(out, st, css)) continue;
    break;
  }
  return out;
}

function vertical(inp, css, st) {
  const { W: VW, H: VH, safe, ratio } = inp;
  const hpad = 24;
  const hw = css.hw;
  const hb = 8 + hw * 0.26;
  const handH = hw / ratio + hpad + hb;
  const top = { y: safe.t + 6, h: 50 };
  const midH = css.mh + st.oup + st.zcut + st.mfl;
  const dockH = css.btn + safe.b + 6;
  const fixed = top.y + top.h + midH + (handH - 14) + dockH + 5 * css.gap;
  const free = VH - fixed + st.oup; // 对方那块 margin-top: -oup
  const zh = Math.max(free / 2, 0);
  const zOpp = Math.max(css.minOpp, zh), zMe = Math.max(css.minMe, zh);
  const x = css.gpl, w = VW - css.gpl - css.gpr;
  let y = top.y + top.h + css.gap - st.oup;
  const opp = { x, y, w, h: zOpp };
  y += zOpp + css.gap;
  const mid = { x, y, w, h: midH };
  y += midH + css.gap;
  const me = { x, y, w, h: zMe };
  y += zMe + css.gap - 14;
  const hand = { x: safe.l, y, w: VW - safe.l - safe.r, h: handH, hw, hb, hpad };
  const dock = { x: safe.l, y: Math.max(y + handH + css.gap, VH - dockH), w: VW - safe.l - safe.r, h: dockH };
  const bar = { x: css.gpl, y: top.y + 3, w: VW - css.gpl - css.gpr, h: 44 }; // .tb-info：顶栏里上下居中，最宽 460
  if (bar.w > 460) { bar.x = css.gpl + (bar.w - 460) / 2; bar.w = 460; }
  return { top, bar, opp, mid, me, hand, dock };
}

function layoutHand(inp, V) {
  const n = inp.handN;
  const hw = Math.round(V.hand.hw);           // offsetWidth
  const hh = Math.round(V.hand.hw / inp.ratio);
  const cw = V.hand.w;
  const hardL = inp.safe.l > 0.5, hardR = inp.safe.r > 0.5;
  const fan = n > 1 ? fanFor(n, hw, hh, cw, V.hand.hb, hardL, hardR) : null;
  const step = fan ? fan.step : n < 2 ? hw : 44;
  const wide = hw + (n - 1) * step;
  let left0 = (cw - wide) / 2;
  if (!fan && n > 1) left0 = 10;
  if (fan && n > 1 && (hardL || hardR)) {
    const lean = Math.ceil(fan.lean) + 4;
    const lo = hardL ? lean : lean - FAN.out * hw;
    const hi = cw - wide - (hardR ? lean : lean - FAN.out * hw);
    left0 = lo <= hi ? Math.max(lo, Math.min(hi, (cw - wide) / 2)) : (lo + hi) / 2;
  }
  const mid = (n - 1) / 2;
  const cards = [];
  for (let k = 0; k < n; k++) {
    const a = fan ? (k - mid) * fan.th : 0;
    const y = fan ? fan.R * (1 - Math.cos(a * Math.PI / 180)) * fan.k : 0;
    cards.push({ left: left0 + k * step, top: V.hand.hpad, w: hw, h: hh, r: a, y });
  }
  return { cards, step, fan: !!fan, tight: n > 1 && step < 62 };
}

function handCovers(V, H, x, y) {
  const hr = V.hand;
  return H.cards.some((c) => {
    const a = c.r * Math.PI / 180;
    const dx = x - (hr.x + c.left + c.w / 2);
    const dy = y - (hr.y + c.top + c.h + c.y);
    const lx = dx * Math.cos(a) + dy * Math.sin(a);
    const ly = -dx * Math.sin(a) + dy * Math.cos(a);
    return Math.abs(lx) <= c.w / 2 && ly <= 0 && ly >= -c.h;
  });
}

function itemSize(it, tw, ratio, zstep) {
  const th = tw / ratio;
  const R = Math.round;
  if (it.kind === 'bank') {
    const pileW = tw + (it.n - 1) * 4;
    return { w: R(Math.max(44, pileW, it.capW)), h: R(18 + 4 + th), stW: R(pileW), stH: R(th) };
  }
  const stH = th + (it.n - 1) * zstep;
  return { w: R(tw), h: R(18 + 4 + stH), stW: R(tw), stH: R(stH) };
}

function zoneLayout(inp, V, H, st, key) {
  const inv = key === 'opp';
  const R = V[key];
  const side = inp[key];
  const W = Math.round(R.w), Hh = Math.round(R.h); // clientWidth / clientHeight
  const ratio = inp.ratio;
  // bleedOf：手机一栏，两边到屏幕边 gpl / gpr；有安全区的那边是硬边。对方那块左右对调
  const s = inp.safe;
  const l0 = Math.max(0, R.x - s.l), r0 = Math.max(0, (inp.W - s.r) - (R.x + R.w));
  let bl = { l: l0, r: r0, vl: R.x, vr: inp.W - R.x - R.w, hl: s.l > 0.5, hr: s.r > 0.5 };
  if (inv) bl = { l: bl.r, r: bl.l, vl: bl.vr, vr: bl.vl, hl: bl.hr, hr: bl.hl };
  let g = arcGeom(W, Hh, Math.max(bl.vl, bl.vr) + 16, inv ? 40 : Infinity);
  let U = null;
  if (inv) {
    const zt = R.y;
    const br = V.bar;
    const yb = Hh - (br.y + br.h + Math.max(20, Math.min(40, inp.H * 0.04)) - zt);
    U = { yb, yt: Hh - (br.y - zt), ybar: Hh - (br.y + br.h - zt), hw: Math.max(64, br.w / 2 - 4), top0: Hh + zt - 4 };
    if (U.yt - U.yb > 8) g.Hb = Math.max(40, Math.min(g.Hb, yb - 2)); else U = null;
  }
  let petal = null;
  if (inv && U) petal = mkPetal(U, W, bl, ratio);
  const items = side.items.slice();
  if (inv) items.reverse();
  const n = items.length;
  const maxN = items.reduce((m, it) => Math.max(m, it.kind === 'bank' ? 1 : it.n), 1);
  const xl = -(W / 2 + bl.l), xr = W / 2 + bl.r;
  const measure = (th, P) => {
    const tw = th * ratio;
    const sizes = items.map((it) => itemSize(it, tw, ratio, ZC));
    if (!n) return null;
    const m = { th, P, ws: sizes.map((z) => z.w), hs: sizes.map((z) => z.h), sizes };
    m.he = m.hs.slice();
    if (petal) {
      m.Rb = petal.Rin; m.Ra = petal.Ra;
      m.ar = 2 * petal.pitch + (th * ratio) / 2 / m.Ra + 1e-3; m.al = -m.ar;
    } else {
      m.Ra = g.R1 - ARC.top;
      m.Rb = Math.max(m.Ra * 0.4, m.Ra - Math.max(...m.he));
      m.al = Math.asin(clamp(xl / m.Ra, -1, 1)) + 4 / m.Ra;
      m.ar = Math.asin(clamp(xr / m.Ra, -1, 1)) - 4 / m.Ra;
    }
    m.pinL = false; m.pinR = false; m.hardL = bl.hl; m.hardR = bl.hr;
    m.half = m.ws.map((w) => w / 2 / m.Rb);
    m.ra = m.hs.map(() => m.Ra);
    m.outer = m.ws.map((w) => w / 2 / m.Ra);
    m.rel = (gapA) => { const r = [0]; for (let k = 1; k < n; k++) r.push(r[k - 1] + m.half[k - 1] + gapA + m.half[k]); return r; };
    m.spanOf = (r) => r[n - 1] + m.outer[0] + m.outer[n - 1];
    m.span = m.spanOf(m.rel(P.gap / m.Rb));
    return m;
  };
  const fit = (P) => {
    const per = 5;
    const lim = petal ? petal.len : g.Hb - 2 * ARC.top;
    let th = st.zoneTh[key] || P.wcap / ratio;
    let m = measure(th, P);
    if (!m) return m;
    if (petal) {
      const capH = Math.max(...m.he) - th - (ZMAX - 1) * ZC;
      th = Math.max(42, Math.min(petal.th, petal.len - capH - (ZMAX - 1) * ZC));
      const gp = petal.pitch * petal.Rin - th * ratio;
      m = measure(th, Object.assign({}, P, { gap: gp, gapMax: gp }));
      st.zoneTh[key] = th;
      return m;
    }
    const bankIdx = items.findIndex((it) => it.kind === 'bank');
    const extra = () => (bankIdx >= 0 ? Math.max(0, m.ws[bankIdx] - th * ratio) : 0);
    for (let k = 0; k < 16; k++) {
      let t2 = Math.min(P.wcap / ratio, (th * lim) / Math.max(1, Math.max(...m.he)));
      t2 = Math.min(t2, ((m.ar - m.al) * m.Rb - (per - 1) * P.gap - extra()) / (per - ((m.hardL ? 0 : 1) + (m.hardR ? 0 : 1)) * ARC.out * m.Rb / m.Ra) / ratio);
      t2 = Math.max(42, t2);
      if (Math.abs(t2 - th) < 0.5) break;
      th = t2;
      m = measure(th, P);
    }
    st.zoneTh[key] = th;
    if (inv && !petal) {
      const g3 = Math.max(P.gap, ((m.ar - m.al) * m.Rb - per * th * ratio - extra()) / (per - 1));
      m = measure(th, Object.assign({}, P, { gap: g3, gapMax: g3 }));
    }
    return m;
  };
  const m = fit(ARC_FIT);
  // finish：圆环贴着牌；张数的位置
  if (m) g.R2 = Math.max(g.R2, m.Ra - Math.max(...m.he) - ARC.top);
  const zoneOut = { key, rect: R, g, petal, U, items: [], inv, bl, W, H: Hh };
  // 张数
  const [zw, zh] = side.zc;
  if (petal) {
    zoneOut.zcount = { left: g.cx - zw / 2, top: (U.yb + U.ybar) / 2 - zh / 2, rot: 0, w: zw, h: zh };
  } else {
    const Rc = g.R2 - 6 - zh / 2;
    const x = xr - zw / 2 - 8;
    const a = Math.asin(clamp(x / Rc, -1, 1));
    const yc = g.cy - Rc * Math.cos(a);
    const zc = { left: g.cx + Rc * Math.sin(a) - zw / 2, top: yc - zh / 2, rot: a, w: zw, h: zh };
    if (!inv) {
      for (let k = 0; k < 16; k++) {
        const ca = Math.abs(Math.cos(a)), sa = Math.abs(Math.sin(a));
        const bw = zw * ca + zh * sa, bh = zw * sa + zh * ca;
        const cxs = R.x + zc.left + zw / 2, cys = R.y + zc.top + zh / 2;
        const b = { left: cxs - bw / 2, right: cxs + bw / 2, top: cys - bh / 2, bottom: cys + bh / 2 };
        const pts = [[b.left, b.bottom], [(b.left + b.right) / 2, b.bottom], [b.right, b.bottom], [b.left, b.top + bh / 2], [b.right, b.top + bh / 2]];
        if (!pts.some(([px, py]) => handCovers(V, H, px, py + 3))) break;
        zc.top -= 4;
      }
    }
    zoneOut.zcount = zc;
  }
  zoneOut.grip = { left: g.cx - 20, top: -5 - 6, w: 40, h: 5, idle: maxN < 2 };
  zoneOut.ext = Math.max(bl.vl, bl.vr) + 48;
  zoneOut.arcPath = drawArc(g, zoneOut.ext, U, petal);
  if (!m) { zoneOut.empty = true; return zoneOut; }
  const { gap: gap0, gapMax } = m.P;
  const { ws, hs, Ra, Rb, al, ar, outer, rel, spanOf } = m;
  const c = { g: petal ? Object.assign({}, g, { cy: petal.cy }) : g, Ra, ws, hs, range: null, a0: 0, rel: rel(gap0 / Rb) };
  const span = spanOf(c.rel);
  const arcMid = (r) => (outer[0] - r[n - 1] - outer[n - 1]) / 2;
  if (n < 2 || span <= ar - al) {
    const extra = n > 1 ? Math.min((gapMax - gap0) / Rb, (ar - al - span) / (n - 1)) : 0;
    c.rel = rel(gap0 / Rb + extra);
    c.a0 = Math.max(al + outer[0], Math.min(ar - outer[n - 1] - c.rel[n - 1], arcMid(c.rel)));
  } else if (span <= ar - al + ARC.out * ((m.hardL ? 0 : ws[0]) + (m.hardR ? 0 : ws[n - 1])) / Ra) {
    let a0 = arcMid(c.rel);
    if (m.hardL) a0 = Math.max(a0, al + outer[0]);
    c.a0 = a0;
  } else {
    c.range = { lo: ar - outer[n - 1] - c.rel[n - 1], hi: al + outer[0] };
    const nearest = (a) => { let best = a, bd = Infinity; c.rel.forEach((r) => { const v = clamp(-r, c.range.lo, c.range.hi); if (Math.abs(v - a) < bd) { bd = Math.abs(v - a); best = v; } }); return best; };
    const a0 = st.arcScroll[key] != null ? st.arcScroll[key] : nearest(arcMid(c.rel));
    st.arcScroll[key] = clamp(a0, c.range.lo, c.range.hi);
    c.a0 = st.arcScroll[key];
    if (inp.forceA0 && inp.forceA0[key] != null) c.a0 = inp.forceA0[key];
  }
  // 说明收短
  const tight = items.map((it, k) => {
    if (n < 2) return false;
    const pitch = Math.min(k > 0 ? c.rel[k] - c.rel[k - 1] : Infinity, k < n - 1 ? c.rel[k + 1] - c.rel[k] : Infinity) * (Ra - 9);
    return it.capW > pitch - 6;
  });
  // warpRow + placeRow
  const rIn = petal ? petal.Rin : c.Ra - Math.max(...m.he);
  items.forEach((it, k) => {
    const sz = m.sizes[k];
    let pt = Math.min(k > 0 ? c.rel[k] - c.rel[k - 1] : Infinity, k < n - 1 ? c.rel[k + 1] - c.rel[k] : Infinity);
    if (!Number.isFinite(pt)) pt = (sz.stW + 12) / rIn;
    const w = sz.w;
    const Rk = Ra;
    const rI = Math.max(rIn, Rk - sz.h);
    const a = Math.max(0.02, pt / 2 - 3 / rI);
    const stTop = 22, stLeft = (w - sz.stW) / 2;
    const r0 = Rk - stTop;
    const rm = (r0 + rI) / 2;
    const half = (r) => sz.stW / 2 + (r - rm) * Math.sin(a) * WARP;
    const at = (r, sgn) => [w / 2 + sgn * half(r) - stLeft, Rk - r * Math.cos(a) - stTop];
    const q = inv ? [at(rI, 1), at(rI, -1), at(r0, -1), at(r0, 1)] : [at(r0, -1), at(r0, 1), at(rI, 1), at(rI, -1)];
    const ang = c.a0 + c.rel[k];
    const yt = c.g.cy - Rk * Math.cos(ang);
    const x = c.g.cx + Rk * Math.sin(ang) - ws[k] / 2;
    zoneOut.items.push({ kind: it.kind, x, y: yt, ar: ang, w, h: sz.h, stW: sz.stW, stH: sz.stH, quad: q, tight: tight[k], idx: inv ? n - 1 - k : k });
  });
  if (c.range && petal) {
    const T = 4 * Hh + 2000;
    const ray = (a) => [g.cx + T * Math.sin(a), petal.cy - T * Math.cos(a)];
    const ca = 2.5 * petal.pitch;
    zoneOut.clip = [[g.cx, petal.cy], ray(-ca), [g.cx - T, petal.cy - T], [g.cx + T, petal.cy - T], ray(ca)];
  }
  zoneOut.tw = m.th * ratio;
  zoneOut.th = m.th;
  zoneOut.range = c.range;
  zoneOut.a0 = c.a0;
  zoneOut.rel = c.rel;
  zoneOut.Ra = Ra;
  zoneOut.mm = m;
  return zoneOut;
}

const F1 = (v) => v.toFixed(1);
const PT = (x, y) => `${F1(x)},${F1(y)}`;
function drawArc(g, ext, U, petal) {
  const X = Math.min(g.W / 2 + ext, g.R2 * 0.98);
  const y = (R) => g.cy - Math.sqrt(R * R - X * X);
  if (U && petal) {
    const A = Math.asin(Math.min(1, (g.W / 2 + ext) / petal.Rout));
    const Q = (a) => PT(g.cx + petal.Rout * Math.sin(a), petal.cy - petal.Rout * Math.cos(a));
    const far = g.H + 120;
    const sg = U.yt - U.yb;
    const r = (U.hw * U.hw + sg * sg) / (2 * sg);
    const ex = g.cx + petal.Rout * Math.sin(A);
    return `M${Q(-A)} A${F1(petal.Rout)},${F1(petal.Rout)} 0 0 1 ${Q(A)} L${PT(ex, far)} L${PT(g.cx + U.hw, far)} L${PT(g.cx + U.hw, U.yt)} A${F1(r)},${F1(r)} 0 ${sg > U.hw ? 1 : 0} 0 ${PT(g.cx - U.hw, U.yt)} L${PT(g.cx - U.hw, far)} L${PT(2 * g.cx - ex, far)} Z`;
  }
  if (U) {
    const sg = U.yt - U.yb;
    const r = (U.hw * U.hw + sg * sg) / (2 * sg);
    const far = g.H + 120;
    return `M${PT(g.cx - X, y(g.R1))} A${F1(g.R1)},${F1(g.R1)} 0 0 1 ${PT(g.cx + X, y(g.R1))} L${PT(g.cx + X, far)} L${PT(g.cx + U.hw, far)} L${PT(g.cx + U.hw, U.yt)} A${F1(r)},${F1(r)} 0 ${sg > U.hw ? 1 : 0} 0 ${PT(g.cx - U.hw, U.yt)} L${PT(g.cx - U.hw, far)} L${PT(g.cx - X, far)} Z`;
  }
  return `M${PT(g.cx - X, y(g.R1))} A${F1(g.R1)},${F1(g.R1)} 0 0 1 ${PT(g.cx + X, y(g.R1))} L${PT(g.cx + X, y(g.R2))} A${F1(g.R2)},${F1(g.R2)} 0 0 0 ${PT(g.cx - X, y(g.R2))} Z`;
}
function drawHandArc(inp, V, me) {
  const W = Math.round(V.hand.w), H = Math.round(V.hand.h);
  const g = arcGeom(W, H);
  const mg = me.g;
  const ox = mg.cx + V.me.x - V.hand.x, oy = mg.cy + V.me.y - V.hand.y, Ro = mg.R2 - 10;
  const E = 48;
  const y = (cx, cy, R, x) => cy - Math.sqrt(Math.max(0, R * R - (x - cx) ** 2));
  const xl = -E - inp.safe.l, xr = W + E + inp.safe.r;
  return `M${PT(xl, y(ox, oy, Ro, xl))} A${F1(Ro)},${F1(Ro)} 0 0 1 ${PT(xr, y(ox, oy, Ro, xr))} L${PT(xr, y(g.cx, g.cy, g.R2, xr))} A${F1(g.R2)},${F1(g.R2)} 0 0 0 ${PT(xl, y(g.cx, g.cy, g.R2, xl))} Z`;
}

function mkPetal(U, W, bl, rt) {
  const sg = U.yt - U.yb;
  const rU = (U.hw * U.hw + sg * sg) / (2 * sg);
  const L = U.yb - 2 - 2 * ARC.top;
  const capH = 24;
  let best = null;
  const uY = (x) => { const ax = Math.abs(x); if (ax >= U.hw + 8) return U.top0; return Math.min(U.ybar - 2, ax < U.hw ? U.yb + rU - Math.sqrt(rU * rU - ax * ax) : Infinity); };
  for (let Ra = rU + L; Ra <= 4 * W; Ra *= 1.06) {
    const cy = 2 + ARC.top + Ra;
    let th = L - capH - (ZMAX - 1) * ZC;
    let pitch = 0;
    for (let k = 0; k < 10; k++) {
      pitch = Math.asin(Math.min(1, (W / 2 + Math.min(bl.l, bl.r) + (bl.hl || bl.hr ? 0 : ARC.out) * th * rt) / Ra)) / 2.5;
      const sa = Math.sin(pitch / 2);
      const hs = th + (ZMAX - 1) * ZC;
      const rI = Ra - capH - hs;
      th = Math.min(L - capH - (ZMAX - 1) * ZC, (2 * (rI * sa - 1.5 + (hs / 2) * sa * WARP)) / rt);
    }
    for (let k = 0; k < 30 && th > 42; k++) {
      const rI = Ra - capH - th - (ZMAX - 1) * ZC;
      const ok = [1.5, 2].every((kp) => [-1, 1].every((sg2) => { const t = kp * pitch + sg2 * (th * rt) / 2 / rI; return cy - rI * Math.cos(t) <= uY(rI * Math.sin(t)) - ARC.top; }));
      if (ok) break;
      th *= 0.97;
    }
    if (!best || th > best.th) best = { Ra, pitch, th };
  }
  return { cy: 2 + ARC.top + best.Ra, rU, Ra: best.Ra, Rout: best.Ra + ARC.top, Rin: best.Ra - L, pitch: best.pitch, th: best.th, len: L };
}

function onePass(inp, css, st) {
  const V = vertical(inp, css, st);
  const H = layoutHand(inp, V);
  const opp = zoneLayout(inp, V, H, st, 'opp');
  const me = zoneLayout(inp, V, H, st, 'me');
  const mid = layoutMid(inp, V, opp, me, st, css);
  return { V, H, opp, me, mid, grew: mid.grew, css, handArc: drawHandArc(inp, V, me) };
}

function layoutMid(inp, V, opp, me, st, css) {
  const mr = V.mid;
  const W = mr.w;
  const cx = W / 2;
  const tg = opp.petal ? Object.assign({}, opp.g, { cy: opp.petal.cy, R1: opp.petal.Rout }) : opp.g;
  const oa = { x: V.opp.x + V.opp.w - tg.cx - mr.x, y: V.opp.y + V.opp.h - tg.cy - mr.y, R: tg.R1 };
  const ma = { x: V.me.x + me.g.cx - mr.x, y: V.me.y + me.g.cy - mr.y, R: me.g.R1 };
  const yO = (x) => oa.y + Math.sqrt(Math.max(0, oa.R * oa.R - (x - oa.x) ** 2));
  const yM = (x) => ma.y - Math.sqrt(Math.max(0, ma.R * ma.R - (x - ma.x) ** 2));
  // 拉把：对方那块转了 180°，块里 (cx-20, -11) 在屏幕上是块下沿下面 6px
  const gO = { bottom: V.opp.y + V.opp.h + 6 + 5 };
  const gM = { top: V.me.y - 11 };
  const zbH = inp.stake > 1 ? 22 : 0;
  const top0 = Math.max(yO(cx), gO.bottom - mr.y + 4);
  let top = top0 + (zbH ? zbH + 10 : 0);
  const bot = Math.min(yM(cx), gM.top - mr.y - 4);
  const DMIN = 60;
  let grew = false;
  if (st.midFloorN < 3) {
    st.midFloorN++;
    const cur = st.mfl;
    const room = Math.max(0, V.opp.h - css.minOpp) + Math.max(0, V.me.h - css.minMe);
    const v = Math.round(Math.max(0, Math.min(80, cur + room, cur + DMIN - (bot - top - 4))));
    if (Math.abs(v - cur) >= 2) { st.mfl = v; grew = true; } else st.midFloorN = 3;
  }
  const cramp = !!zbH && !grew && bot - top - 4 < 44;
  if (cramp) top = top0;
  const D = Math.round(Math.max(44, Math.min(100, W * 0.24, bot - top - 4)));
  const stage = { left: cx - D / 2, top: (top + bot) / 2 - D / 2, D };
  const yc = (top + bot) / 2;
  const xl = 0 - mr.x + 6, xr = inp.W - mr.x - 6;
  const sides = {};
  [['opp', -1], ['me', 1]].forEach(([k, s]) => {
    const bw = 126, bh = 12;
    const inner = cx + s * (D / 2 + 12);
    const sc = Math.min(1, Math.abs((s < 0 ? xl : xr) - inner) / bw);
    const outer = inner + s * bw * sc;
    sides[k] = { left: s < 0 ? outer : outer - bw * sc, top: yc - (bh * sc) / 2, scale: sc, w: bw, h: bh };
  });
  return { stage, sides, top, bot, grew, cramp };
}

function oppLift(out, st) {
  if (st.oppLiftDone) return false;
  st.oppLiftDone = true;
  const z = out.opp;
  if (!z.zcount) return false;
  // 对方那块转了 180°：块里的 (left, top) 在屏幕上是 (x + w - left - w', y + h - top - h')
  const R = out.V.opp;
  const scrTop = R.y + R.h - z.zcount.top - z.zcount.h;
  if (!(scrTop < R.y + R.h / 2)) return false;
  const cur = st.oup;
  const v = Math.round(Math.max(0, Math.min(64, cur + scrTop - (out.V.bar.y + out.V.bar.h) - 8)));
  if (Math.abs(v - cur) < 2) return false;
  st.oup = v;
  st.arcScroll = {};
  return true;
}

function oppFit(out, st, css) {
  const pt = out.opp.petal;
  if (!pt || st.oppFitN >= 3) return false;
  st.oppFitN++;
  const cur = st.zcut;
  let v = cur + pt.len - (pt.th + (ZMAX - 1) * ZC + 24) - 6;
  v = Math.min(v, cur + Math.max(0, out.V.opp.h - css.minOpp));
  v = Math.round(Math.max(0, Math.min(140, v)));
  if (Math.abs(v - cur) < 3) { st.oppFitN = 3; return false; }
  st.zcut = v;
  st.arcScroll = {};
  return true;
}

module.exports = { layoutTable, arcGeom, fanFor };
