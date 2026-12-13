// 在无头浏览器里打开网页端（monopoly-deal.html）的对局页：接口、WebSocket、卡图全部在本机模拟，不连网。
// 局面用 App 里的演示局面（ios/MonopolyDeal/Resources/Demo/demo-<页面>.json），和 App 的截图测试同一份。
// 安全区用 --safe-t / --safe-b 模拟（iPhone 17 Pro Max 竖屏是 62 / 34）。
'use strict';
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const REPO = path.resolve(__dirname, '../../..');
const DEMO = path.join(REPO, 'ios/MonopolyDeal/Resources/Demo');
const CARDS = path.join(REPO, 'ios/MonopolyDeal/Resources/Cards');
const META = fs.readFileSync(path.join(__dirname, 'mock/meta-web.json'), 'utf8');
const LIST = JSON.parse(fs.readFileSync(path.join(__dirname, 'mock/list.json'), 'utf8'));

// 网页端按卡图文件名取图（list.json 里 牌面 → 文件名）；App 里带的卡图按牌面命名
const byFile = {};
for (const [face, file] of Object.entries(LIST.cards)) byFile[file] = path.join(CARDS, face + '.webp');

/** 命令行：<页面> <宽> <高> [安全区上] [安全区下] */
function args() {
  const a = process.argv.slice(2);
  return { state: a[0] || 'game', W: +(a[1] || 440), H: +(a[2] || 956), safeT: +(a[3] || 0), safeB: +(a[4] || 0) };
}

/** 打开对局页，等 3 秒（卡图解码、排版迭代收敛）。debug：挂上 window.__md（V、O、layoutArcs……） */
async function openWeb({ state, W, H, safeT = 0, safeB = 0, debug = true }) {
  let html = fs.readFileSync(path.join(REPO, 'monopoly-deal.html'), 'utf8');
  if (debug) html = html.replace('if (DEBUG) window.__md = {', 'window.__md = { V, O, layoutArcs, layoutMid,');
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ viewport: { width: W, height: H }, deviceScaleFactor: 2, isMobile: true, hasTouch: true });
  await ctx.addInitScript(() => {
    localStorage.setItem('md.seats', JSON.stringify({ K7PX2M: { seat: 0, token: 'tok', at: Date.now() } }));
    localStorage.setItem('md.cf', JSON.stringify({ ok: false, at: Date.now() }));
  });
  const page = await ctx.newPage();
  if (safeT || safeB) {
    await page.addInitScript(([t, b]) => {
      document.addEventListener('DOMContentLoaded', () => {
        const st = document.createElement('style');
        st.textContent = `:root{--safe-t:${t}px !important;--safe-b:${b}px !important}`;
        document.head.appendChild(st);
      });
    }, [safeT, safeB]);
  }
  await page.route('http://web.local/**', (r) => r.fulfill({ contentType: 'text/html; charset=utf-8', body: html }));
  await page.route('http://mock.api/**', (r) => {
    const u = new URL(r.request().url());
    if (u.pathname === '/api/meta') return r.fulfill({ contentType: 'application/json', body: META });
    return r.fulfill({ status: 404, contentType: 'application/json', body: '{"ok":false,"error":{"code":"X","message":"mock"}}' });
  });
  await page.route('https://quantum.cuven.us/**', (r) => {
    const f = byFile[decodeURIComponent(new URL(r.request().url()).pathname.split('/').pop())];
    return f && fs.existsSync(f) ? r.fulfill({ contentType: 'image/webp', body: fs.readFileSync(f) }) : r.fulfill({ status: 404, body: '' });
  });
  const demo = fs.readFileSync(path.join(DEMO, `demo-${state}.json`), 'utf8');
  await page.routeWebSocket(/mock\.api/, (ws) => {
    ws.onMessage((m) => { if (m === 'ping') ws.send('pong'); });
    setTimeout(() => ws.send(demo), 50);
  });
  await page.goto('http://web.local/monopoly-deal.html?api=http://mock.api&debug#K7PX2M');
  await page.waitForTimeout(3000);
  return { browser, page, reload: async () => { await page.goto('http://web.local/monopoly-deal.html?api=http://mock.api&debug#K7PX2M'); await page.waitForTimeout(2500); } };
}

/** 输出目录（不进仓库） */
function outDir() {
  const d = path.join(__dirname, 'out');
  fs.mkdirSync(d, { recursive: true });
  return d;
}

const tag = ({ state, W, H, safeT }) => `${state}-${W}x${H}${safeT ? '-s' + safeT : ''}`;

module.exports = { REPO, DEMO, args, openWeb, outDir, tag };
