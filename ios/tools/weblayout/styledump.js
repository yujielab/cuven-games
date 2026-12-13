// 把网页端对局页上每一种元素（按类名去重）最后生效的样式（字号、颜色、圆角、阴影……）和位置抄下来：
// 照搬样式时以这份为准（CSS 里同一个选择器被后面的规则覆盖过好几次，看源码容易看错）。
// 用法：node styledump.js <页面> <宽> <高> [安全区上] [安全区下]   输出：out/style-<页面>-<宽>x<高>.json
'use strict';
const fs = require('fs');
const path = require('path');
const { args, openWeb, outDir } = require('./harness');

(async () => {
  const a = args();
  const { browser, page } = await openWeb(a);
  const out = await page.evaluate(() => {
    const PROPS = ['display','position','font-size','font-weight','font-family','line-height','letter-spacing','color','background-color','background-image','border-radius','box-shadow','border-top','border-bottom','padding','margin','opacity','transform','rotate','translate','text-align','gap','width','height','min-width','justify-content','align-items','filter','mask-image','-webkit-mask-image','z-index','overflow','white-space','text-overflow','transform-origin','outline','backdrop-filter','text-shadow','object-fit','clip-path','inset','left','top','right','bottom'];
    const SVGP = ['fill','stroke','stroke-width','stroke-dasharray','stroke-linecap','stroke-dashoffset','opacity','filter'];
    const DEF = { display:'', 'font-family':'' };
    const seen = new Set();
    const rows = [];
    const sig = (el) => { const parts=[]; let e=el; for (let i=0;i<4&&e&&e.id!=='screen';i++){ parts.unshift(e.tagName.toLowerCase()+(e.classList.length?'.'+[...e.classList].filter(c=>!/^(c-|fresh|sel)/.test(c)).sort().join('.'):'')); e=e.parentElement; } return parts.join('>'); };
    const r = (el) => { const b = el.getBoundingClientRect(); return [b.left, b.top, b.width, b.height].map((v) => +v.toFixed(1)); };
    const base = getComputedStyle(document.body);
    const walk = (el) => {
      const s = sig(el);
      if (!seen.has(s)) {
        seen.add(s);
        const cs = getComputedStyle(el);
        const isSvg = el instanceof SVGElement;
        const st = {};
        for (const p of (isSvg ? SVGP.concat(['transform','display']) : PROPS)) {
          const v = cs.getPropertyValue(p);
          if (!v || v==='none' || v==='normal' || v==='auto' || v==='0px' || v==='rgba(0, 0, 0, 0)' || v==='static' || v==='visible' || v==='nowrap' && p!=='white-space' || v==='start' || v==='1' && p==='opacity') continue;
          if (p==='font-family' && v===base.fontFamily) continue;
          if (p==='color' && v===base.color) continue;
          if (p==='margin' && v==='0px') continue;
          if (p==='padding' && v==='0px') continue;
          if ((p==='border-top'||p==='border-bottom') && /^0px/.test(v)) continue;
          if (p==='transform-origin') continue;
          if (p==='inset') continue;
          st[p]=v;
        }
        const pse = {};
        if (!isSvg) for (const ps of ['::before','::after']) { const c=getComputedStyle(el, ps); if (c.content && c.content!=='none' && c.content!=='normal') { const o={content:c.content}; for (const p of PROPS) { const v=c.getPropertyValue(p); if (!v||v==='none'||v==='normal'||v==='auto'||v==='0px'||v==='rgba(0, 0, 0, 0)'||v==='static') continue; if (p==='font-family'||p==='transform-origin'||p==='inset') continue; o[p]=v; } pse[ps]=o; } }
        const txt = [...el.childNodes].filter(n=>n.nodeType===3).map(n=>n.textContent.trim()).join(' ').trim();
        rows.push({ sig: s, rect: r(el), text: txt.slice(0,40) || undefined, d: isSvg && el.getAttribute('d') ? el.getAttribute('d').slice(0,120) : undefined, style: st, pse: Object.keys(pse).length?pse:undefined, attrStyle: el.getAttribute('style') ? el.getAttribute('style').slice(0,200) : undefined });
      }
      for (const c of el.children) walk(c);
    };
    walk(document.querySelector('#screen .game'));
    const rootVars = {}; const rcs = getComputedStyle(document.documentElement);
    for (const k of ['--onyx','--onyx-rgb','--ink','--ink-2','--ink-3','--mist','--mist-2','--wine','--wine-hi','--wine-down','--gold','--gold-hi','--gold-deep','--ivory','--wine-grad','--gold-grad','--gap','--hw','--mh','--fold','--safe-t','--safe-b','--card-r','--radius','--btn','--ring']) rootVars[k]=rcs.getPropertyValue(k);
    return { rows, rootVars, bodyFont: base.fontFamily, bodyColor: base.color, bodyBg: base.backgroundColor };
  });
  fs.writeFileSync(path.join(outDir(), `style-${a.state}-${a.W}x${a.H}.json`), JSON.stringify(out, null, 1));
  await browser.close();
  console.log(`style-${a.state}-${a.W}x${a.H}.json：${out.rows.length} 种元素`);
})();
