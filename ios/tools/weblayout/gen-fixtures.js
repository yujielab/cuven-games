// 用 JS 版引擎给 Swift 版（DealCore 的 TableLayout）生成核对用例：几种 iPhone 尺寸 × 几种桌面。
// 用法：node gen-fixtures.js [输出文件]   默认写到 ios/Core/Tests/DealCoreTests/table-fixtures.json（swift test 逐项核对）
'use strict';
const fs = require('fs');
const path = require('path');
const { layoutTable } = require('./table-engine.js');
const OUT = process.argv[2] || path.resolve(__dirname, '../../Core/Tests/DealCoreTests/table-fixtures.json');
const sizes = [
  [320, 568, 20, 0], [375, 667, 20, 0], [375, 812, 44, 34], [390, 844, 47, 34], [393, 852, 59, 34],
  [402, 874, 62, 34], [430, 932, 59, 34], [440, 956, 62, 34], [466, 678, 32, 20],
];
const B = (n, capW = 66) => ({ kind: 'bank', n, capW, capWT: 34 });
const Sx = (n, capW = 60, capWT = 36) => ({ kind: 'set', n, capW, capWT });
const tables = {
  empty: { me: [], opp: [], hand: 5 },
  one: { me: [Sx(1)], opp: [B(1)], hand: 7 },
  mid: { me: [B(3), Sx(1), Sx(2), Sx(2, 72, 36)], opp: [B(5, 74), Sx(3), Sx(1)], hand: 8 },
  many: { me: [B(5, 74), Sx(1), Sx(1), Sx(2), Sx(1), Sx(3), Sx(2), Sx(1)], opp: [B(4), Sx(1), Sx(2), Sx(1), Sx(1), Sx(2), Sx(4)], hand: 10 },
  tall: { me: [Sx(5), Sx(6)], opp: [Sx(6), B(2)], hand: 3 },
  one_card: { me: [Sx(1)], opp: [], hand: 1 },
};
const zc = (n) => [Math.round(25 + (n >= 10 ? 21 : 14.2)), 24];
const cases = [];
for (const [W, H, t, b] of sizes) for (const [name, T] of Object.entries(tables)) for (const stake of name === 'mid' ? [1, 2] : [1]) {
  const inp = { W, H, safe: { t, r: 0, b, l: 0 }, ratio: 2 / 3, me: { items: T.me, zc: zc(T.hand) }, opp: { items: T.opp, zc: zc(4) }, handN: T.hand, stake };
  const o = layoutTable(inp);
  const r4 = (v) => +(+v).toFixed(4);
  const R = (q) => [q.x, q.y, q.w, q.h].map(r4);
  const zone = (z) => ({
    items: z.items.map((it) => ({ index: it.idx, x: r4(it.x), y: r4(it.y), ar: r4(it.ar), w: it.w, h: it.h, stW: it.stW, stH: it.stH, tight: it.tight, quad: it.quad.flat().map(r4) })),
    zcount: z.zcount ? [z.zcount.left, z.zcount.top, z.zcount.rot].map(r4) : null,
    tw: r4(z.tw || 0), arcPath: z.arcPath, a0: r4(z.a0 || 0), range: z.range ? [r4(z.range.lo), r4(z.range.hi)] : null,
  });
  cases.push({
    name: `${W}x${H}-${name}-x${stake}`, input: { W, H, safe: [t, 0, b, 0], ratio: 2 / 3, me: T.me, opp: T.opp, zcMe: zc(T.hand), zcOpp: zc(4), handN: T.hand, stake },
    out: {
      V: { bar: R(o.V.bar), opp: R(o.V.opp), mid: R(o.V.mid), me: R(o.V.me), hand: R(o.V.hand), dock: R(o.V.dock) },
      hand: o.H.cards.map((c) => [c.left, c.top, c.w, c.h, c.r, c.y].map(r4)),
      opp: zone(o.opp), me: zone(o.me),
      mid: { stage: [o.mid.stage.left, o.mid.stage.top, o.mid.stage.D].map(r4), sideOpp: [o.mid.sides.opp.left, o.mid.sides.opp.top, o.mid.sides.opp.scale].map(r4), sideMe: [o.mid.sides.me.left, o.mid.sides.me.top, o.mid.sides.me.scale].map(r4) },
      handArc: o.handArc,
    },
  });
}
fs.writeFileSync(OUT, JSON.stringify({ cases }));
console.log(cases.length, 'cases');
