// 拿 table-engine.js 的结果对 probe.js 量到的网页端几何：各块位置、每一项的位置 / 转角 / 大小、张数小牌子、回合台、手牌、圆环路径。
// 用法：node compare.js out/probe-*.json   （SEED=1：放不下滑着看的那几块按网页端实际滑到的角度比，排除滑动位置的差别）
// 注意网页端每次打开的排版迭代次数不完全一样（等卡图、按图校准牌的比例），同一个屏幕前后两次量的结果会差几像素
'use strict';
const fs = require('fs');
const path = require('path');
const { layoutTable } = require('./table-engine.js');
const DEMO = path.resolve(__dirname, '../../MonopolyDeal/Resources/Demo');
const files = process.argv.slice(2);
let worst = 0;
for (const f of files) {
  const m = f.match(/probe-(\w+)-(\d+)x(\d+)(?:-s(\d+))?\.json/);
  const [, state, W, H, ST] = m;
  const P = JSON.parse(fs.readFileSync(f, 'utf8'));
  const demo = JSON.parse(fs.readFileSync(path.join(DEMO, `demo-${state}.json`), 'utf8'));
  const sb = ST ? (ST === '62' ? 34 : ST === '47' ? 34 : 0) : 0;
  const side = (key, seat) => {
    const pl = demo.view.players[seat];
    const z = P[key];
    const items = z.items.map((it, k) => ({ it, k })).filter(({ it }) => it.w > 0).map(({ it, k }) => {
      const [capW, capWT, nStr] = z.capInfo[k];
      const kind = it.cls.split(' ')[0] === 'bank' ? 'bank' : 'set';
      return { kind, n: kind === 'bank' ? Math.min(5, pl.bank.length) : +nStr, capW, capWT };
    });
    return { items, zc: z.zcountWH };
  };
  const inp = { W: +W, H: +H, safe: { t: +(ST || 0), r: 0, b: sb, l: 0 }, ratio: 2 / 3, me: side('me', 0), opp: side('opp', 1), handN: P.hand.length, stake: demo.view.stake || 1 };
  if (process.env.SEED) {
    inp.forceA0 = {};
    for (const key of ['opp', 'me']) {
      const wz = P[key]; if (!wz.arc || !wz.arc.range) continue;
      const it = wz.items.filter((w) => w.w > 0); const k = key === 'opp' ? it.length - 1 : 0;
      inp.forceA0[key] = parseFloat(it[k].ar) * Math.PI / 180 - wz.arc.rel[0];
    }
  }
  const o = layoutTable(inp);
  const diffs = [];
  const near = (name, a, b, tol = 1.5) => { const d = Math.abs(a - b); if (!(d <= tol)) diffs.push(`${name}: engine ${(+a).toFixed(2)} vs web ${(+b).toFixed(2)}`); worst = Math.max(worst, d); };
  near('opp.y', o.V.opp.y, P.opp.rect[1]); near('opp.h', o.V.opp.h, P.opp.rect[3]);
  near('me.y', o.V.me.y, P.me.rect[1]); near('me.h', o.V.me.h, P.me.rect[3]);
  near('mid.y', o.V.mid.y, P.midrow[1]); near('mid.h', o.V.mid.h, P.midrow[3]);
  near('hand.y', o.V.hand.y, P.handbox[1]); near('dock.y', o.V.dock.y, P.dock[1]);
  for (const key of ['opp', 'me']) {
    const z = o[key], wz = P[key];
    near(`${key}.tw`, z.tw, parseFloat(wz.tw), 0.6);
    const byIdx = z.items.slice().sort((a, b) => a.idx - b.idx);
    const webItems = wz.items.filter((w) => w.w > 0);
    byIdx.forEach((it, k) => {
      const w = webItems[k];
      const [tx, ty] = w.translate.split(' ').map(parseFloat);
      near(`${key}[${k}].x`, it.x, tx); near(`${key}[${k}].y`, it.y, ty); near(`${key}[${k}].ar`, it.ar * 180 / Math.PI, parseFloat(w.ar), 0.15);
      near(`${key}[${k}].w`, it.w, w.w, 1); near(`${key}[${k}].h`, it.h, w.h, 1.2);
    });
    if (wz.zcountStyle) {
      const L = parseFloat(wz.zcountStyle.match(/left: ([-\d.]+)px/)[1]); const T = parseFloat(wz.zcountStyle.match(/top: ([-\d.]+)px/)[1]);
      near(`${key}.zcount.left`, z.zcount.left, L); near(`${key}.zcount.top`, z.zcount.top, T);
    }
  }
  near('stage.y', o.V.mid.y + o.mid.stage.top, P.stage[1]); near('stage.D', o.mid.stage.D, P.stage[2]);
  near('sideOpp.x', o.V.mid.x + o.mid.sides.opp.left, P.sideOpp.rect[0]); near('sideOpp.y', o.V.mid.y + o.mid.sides.opp.top, P.sideOpp.rect[1]);
  o.H.cards.forEach((c, k) => { const w = P.hand[k]; near(`hand[${k}].left`, c.left, w.left, 1); near(`hand[${k}].r`, c.r, parseFloat(w.r), 0.1); near(`hand[${k}].y`, c.y, parseFloat(w.y), 0.3); });
  const pathNear = (name, a, b) => {
    if (!a || !b) { diffs.push(`${name}: missing ${!!a} ${!!b}`); return; }
    const na = a.match(/-?[\d.]+/g).map(Number), nb = b.match(/-?[\d.]+/g).map(Number);
    const la = a.replace(/-?[\d.]+/g, '#'), lb = b.replace(/-?[\d.]+/g, '#');
    if (la !== lb) { diffs.push(`${name}: shape ${la} vs ${lb}`); return; }
    let w = 0; na.forEach((v, i) => { w = Math.max(w, Math.abs(v - nb[i])); });
    if (w > 2) diffs.push(`${name}: max num diff ${w.toFixed(2)}`);
  };
  pathNear('opp.arcPath', o.opp.arcPath, P.opp.arcPath);
  pathNear('me.arcPath', o.me.arcPath, P.me.arcPath);
  pathNear('handArc', o.handArc, P.handArc);
  console.log(`${f.split('/').pop()}: ${diffs.length ? diffs.length + ' diffs' : 'OK'}`);
  diffs.slice(0, 14).forEach((d) => console.log('   ' + d));
}
console.log('worst', worst.toFixed(2));
