// 网页端几个交互状态的截图（和 App 截图测试同一组）：点收租卡弹出倍率弧、点多功能地产看牌面板、点顶栏拉下面板。
// 用法：node interact.js <页面> <宽> <高> [安全区上] [安全区下]   输出：out/web-pick-rent-…png、web-sheet-wild-…png、web-drawer-…png
'use strict';
const path = require('path');
const { args, openWeb, outDir } = require('./harness');

(async () => {
  const a = args();
  const { browser, page, reload } = await openWeb(a);
  const shot = async (name) => { await page.waitForTimeout(900); await page.screenshot({ path: path.join(outDir(), `web-${name}-${a.W}x${a.H}.png`) }); };
  // 按读屏名字找手牌，直接触发 click（扇形里的牌互相压着，坐标点击会点到邻居）
  const clickCard = async (prefix) => {
    const idx = await page.evaluate((p) => [...document.querySelectorAll('#screen .hand .card')].findIndex((el) => (el.getAttribute('aria-label') || '').startsWith(p)), prefix);
    if (idx < 0) return false;
    await page.evaluate((i) => document.querySelectorAll('#screen .hand .card')[i].click(), idx);
    return true;
  };
  if (await clickCard('租金')) await shot('pick-rent');
  await reload();
  if (await clickCard('多功能地产')) await shot('sheet-wild');
  await reload();
  await page.click('#screen .tbi-main');
  await shot('drawer');
  await browser.close();
})();
