// 量网页端在某个屏幕大小下的真实几何（各块位置、CSS 变量、弧形排布的内部数据），给 compare.js 对 table-engine.js。
// 用法：node probe.js <页面> <宽> <高> [安全区上] [安全区下]   例：node probe.js game 440 956 62 34
// 输出：out/probe-<页面>-<宽>x<高>[-s<上>].json 和同名截图 out/web-….png
'use strict';
const fs = require('fs');
const path = require('path');
const { args, openWeb, outDir, tag } = require('./harness');

(async () => {
  const a = args();
  const { browser, page } = await openWeb(a);
  const out = await page.evaluate(() => {
    const r = (el) => { if (!el) return null; const b = el.getBoundingClientRect(); return [b.left, b.top, b.width, b.height].map((v) => +v.toFixed(1)); };
    const root = getComputedStyle(document.documentElement);
    const q = (s) => document.querySelector(s);
    const zone = (k) => {
      const z = q(`#screen .zone.${k}`);
      if (!z) return null;
      const c = z._arc || {};
      return {
        rect: r(z), tw: z.style.getPropertyValue('--tw'), zstep: z.style.getPropertyValue('--zstep'),
        petal: z._petal ? Object.fromEntries(Object.entries(z._petal).map(([a, b]) => [a, +(+b).toFixed(3)])) : null,
        arc: c.g ? { g: Object.fromEntries(Object.entries(c.g).map(([a, b]) => [a, +(+b).toFixed(3)])), Ra: +(+c.Ra).toFixed(2), a0: c.a0, rel: (c.rel || []).map((x) => +x.toFixed(4)), ws: c.ws, hs: c.hs, range: c.range } : null,
        items: [...z.querySelectorAll(':scope > .arow > .set, :scope > .arow > .bank')].map((el) => ({ cls: el.className, translate: el.style.translate, ar: el.style.getPropertyValue('--ar'), w: el.offsetWidth, h: el.offsetHeight, cap: (el.querySelector('.cap') || {}).textContent, capW: (el.querySelector('.cap') || {}).offsetWidth, stack: (el.querySelector('.stack,.pile') || {}).style ? el.querySelector('.stack,.pile').style.transform : '' })),
        zcountWH: (() => { const e = z.querySelector(':scope > .zcount'); return e ? [e.offsetWidth, e.offsetHeight] : null; })(),
        capInfo: [...z.querySelectorAll(':scope > .arow > .set, :scope > .arow > .bank')].map((el) => { const cap = el.querySelector('.cap'); const was = el.classList.contains('tight'); el.classList.remove('tight'); const full = cap ? cap.offsetWidth : 0; el.classList.add('tight'); const tight = cap ? cap.offsetWidth : 0; el.classList.toggle('tight', was); return [full, tight, (el.style.getPropertyValue('--n') || '1')]; }),
        zcount: r(z.querySelector(':scope > .zcount')), zcountStyle: (z.querySelector(':scope > .zcount') || {}).style ? z.querySelector(':scope > .zcount').getAttribute('style') : null,
        grip: r(z.querySelector(':scope > .zgrip')),
        arcPath: (z.querySelector(':scope > .arc path') || { getAttribute: () => null }).getAttribute('d'),
      };
    };
    const hand = [...document.querySelectorAll('#screen .hand .card')].map((el) => ({ r: el.style.getPropertyValue('--r'), y: el.style.getPropertyValue('--y'), left: el.offsetLeft, w: el.offsetWidth, h: el.offsetHeight }));
    const side = (k) => { const g = q(`#screen .side.${k} .sgrid`); return g ? { rect: r(g), style: g.getAttribute('style') } : null; };
    return {
      vars: ['--oup', '--zcut', '--mfl', '--mh', '--hw', '--tw', '--oppx'].map((k) => [k, root.getPropertyValue(k)]),
      topbar: r(q('#screen .topbar')), tbinfo: r(q('#screen .tb-info')),
      opp: zone('opp'), me: zone('me'),
      midrow: r(q('#screen .midrow')), stage: r(q('#screen .midrow .stage')), stageGd: (q('#screen .midrow .stage') || { style: { getPropertyValue: () => '' } }).style.getPropertyValue('--gd'),
      sideOpp: side('opp'), sideMe: side('me'),
      handbox: r(q('#screen .handbox')), handEl: r(q('#screen .hand')), handPad: (q('#screen .handbox') || {}).getAttribute ? q('#screen .handbox').getAttribute('style') : null, hand,
      handArc: (q('#screen .handbox > .arc path') || { getAttribute: () => null }).getAttribute('d'),
      dock: r(q('#screen .dock')), main: r(q('#screen .dock .main')), rpill: r(q('#screen .dock .rpill')),
      game: r(q('#screen .game')),
      cs: (() => { const g = (s, props) => { const el = q(s); if (!el) return null; const c = getComputedStyle(el); return Object.fromEntries(props.map((p) => [p, c.getPropertyValue(p)])); };
        return { game: g('#screen .game', ['gap', 'padding-top', 'padding-bottom']), topbar: g('#screen .topbar', ['margin-top', 'height', 'padding-top']),
          zoneOpp: g('#screen .zone.opp', ['flex-basis', 'min-height', 'margin-top', 'height']), zoneMe: g('#screen .zone.me', ['flex-basis', 'min-height', 'height']),
          midrow: g('#screen .midrow', ['height']), handbox: g('#screen .handbox', ['margin-top', 'height']), hand: g('#screen .hand', ['padding-top', 'padding-bottom', 'height']),
          dock: g('#screen .dock', ['padding-top', 'padding-bottom', 'height']), dpg: g('#screen .dpg', ['padding-top', 'padding-bottom']) }; })(),
    };
  });
  const name = tag(a);
  fs.writeFileSync(path.join(outDir(), `probe-${name}.json`), JSON.stringify(out, null, 1));
  await page.screenshot({ path: path.join(outDir(), `web-${name}.png`) });
  await browser.close();
  console.log(`probe-${name}.json`);
})();
