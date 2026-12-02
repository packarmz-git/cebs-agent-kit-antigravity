// flow: devstudio-search (kit starter, 1.1.11) - Dev Studio header search: click, clear, type, Enter, wait, result count.
// Replay: change only the args line. Returns { ok, ms, out: [..., 'count=N'], url, title }. Verify on your Dev Studio once; if the
// box is found under another label, save the fixed copy as local/browser-flows/devstudio-search.js.
const args = { search: 'Search', term: 'workbasket' };
const steps = [{ click: args.search }, { type: args.term }, { press: 'Enter' }, { wait: 'idle' }, { count: true }];
// Re-resolved on every call: never keep frame or element handles between calls.
const find = async (t) => {
  const fs = page.frames().sort((a, b) => /^PegaGadget/.test(b.name()) - /^PegaGadget/.test(a.name()));
  for (const f of fs) for (const l of [f.locator(`[data-test-id="${t}"], [data-testid="${t}"]`), f.getByRole('button', { name: t }), f.getByRole('link', { name: t }), f.getByLabel(t), f.getByPlaceholder(t), f.getByText(t)]) {
    const n = Math.min(await l.count().catch(() => 0), 5);
    for (let i = 0; i < n; i++) {
      const e = l.nth(i);
      if (!(await e.isVisible().catch(() => false))) continue;
      await e.scrollIntoViewIfNeeded({ timeout: 1000 }).catch(() => {});
      const b = await e.boundingBox().catch(() => null);
      if (b && b.width) return { f, e, x: b.x + b.width / 2, y: b.y + b.height / 2 };
    }
  }
  return null;
};
const focused = async () => {
  for (const f of page.frames()) {
    const v = await f.evaluate(() => { const a = document.activeElement; return a && a.tagName !== 'IFRAME' && 'value' in a ? a.value : null; }).catch(() => null);
    if (v !== null) return v;
  }
  return null;
};
const idle = (ms = 3000) => Promise.all(page.frames().map(async (f) => {
  const b = f.locator('[data-state-busy-status="busy"], .pega_ui_busy_indicator, [aria-busy="true"]').first();
  await b.waitFor({ state: 'visible', timeout: 250 }).catch(() => {});
  await b.waitFor({ state: 'hidden', timeout: ms }).catch(() => {});
}));
const settle = (f) => (f || page.mainFrame()).evaluate(() => new Promise((r) => { requestAnimationFrame(() => requestAnimationFrame(r)); setTimeout(r, 150); })).catch(() => {});
const t0 = Date.now(); const out = []; let last = null;
for (const [i, s] of steps.entries()) {
  const fail = (why) => ({ ok: false, step: i, why, ms: Date.now() - t0, out });
  try {
    const target = s.click ?? s.dblclick ?? s.field;
    if (target !== undefined) {
      const p = Array.isArray(target) ? { x: target[0], y: target[1] } : await find(target);
      if (!p) return fail('not found: ' + target);
      last = p.e || null;
      await page.mouse.click(p.x, p.y, { clickCount: s.dblclick ? 2 : 1 });
      await settle(p.f);
      out.push(`click ${target} @${Math.round(p.x)},${Math.round(p.y)}`);
    }
    if (s.type !== undefined) {
      const text = String(s.type);
      if (!s.append) { await page.keyboard.press('Control+A'); await page.keyboard.press('Backspace'); }
      await page.keyboard.type(text, { delay: 30 });
      const v = (last && await last.inputValue({ timeout: 500 }).catch(() => null)) ?? await focused();
      out.push('value=' + v);
      if (v !== null && !v.toLowerCase().includes(text.toLowerCase())) return fail('field shows ' + JSON.stringify(v));
    }
    if (s.press) { await page.keyboard.press(s.press); out.push('press ' + s.press); }
    if (s.wait === 'idle') { await idle(); out.push('idle'); }
    else if (s.wait) { const end = Date.now() + 3000; while (!(await find(s.wait))) { if (Date.now() > end) return fail('not seen in 3 s: ' + s.wait); await page.waitForTimeout(100); } out.push('saw ' + s.wait); }
    if (s.expect) { if (!(await find(s.expect))) return fail('not seen: ' + s.expect); out.push('saw ' + s.expect); }
    if (s.read) { const p = await find(s.read); if (!p) return fail('not seen: ' + s.read); out.push('read: ' + (await p.e.innerText()).replace(/\s+/g, ' ').slice(0, 300)); }
    if (s.count) {
      let c = null;
      for (const f of page.frames()) { const m = (await f.locator('body').innerText({ timeout: 500 }).catch(() => '')).match(/(\d[\d,]*)\s+(results?|items?|records?|rules?)\b/i); if (m) { c = Number(m[1].replace(/,/g, '')); break; } }
      out.push('count=' + c);
      // 1.1.15: no visible result count = NOT a success (1.1.14 returned ok:true with count=null)
      if (c === null) return fail('no result count visible (search may not have run) - take a screenshot and report what is shown');
    }
  } catch (e) { return fail(String(e.message || e).slice(0, 200)); }
}
return { ok: true, ms: Date.now() - t0, out, url: page.url(), title: await page.title() };
