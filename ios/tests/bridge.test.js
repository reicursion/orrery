// Opens the web app in Chromium as the iPhone app would, with a stand-in for iOS. Run: node ios/tests/bridge.test.js
const { chromium } = require('playwright'), http = require('http'), fs = require('fs'), path = require('path'), assert = require('assert');
const root = path.join(__dirname, '../../public'), shots = process.argv[2];
const at = (n) => { const d = new Date(); d.setDate(d.getDate() + n); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`; };
(async () => {
  const server = http.createServer((q, r) => { const f = path.join(root, q.url === '/' ? 'index.html' : q.url.split('?')[0]); fs.existsSync(f) ? r.end(fs.readFileSync(f)) : r.writeHead(404).end(); }).listen(0);
  const browser = await chromium.launch(process.env.HTTPS_PROXY ? { proxy: { server: process.env.HTTPS_PROXY, bypass: 'localhost' } } : {});
  const page = await browser.newPage({ viewport: { width: 393, height: 852 }, deviceScaleFactor: 2, ignoreHTTPSErrors: true }), errors = [];
  page.on('pageerror', (e) => errors.push(e.message));
  await page.addInitScript(() => {
    window.calls = []; window.tapped = false;
    window.webkit = { messageHandlers: { orrery: { postMessage: async (m) => { calls.push(m); return { about: { device: 'iPhone', allowed: 'unknown', until: Date.now() + 6 * 864e5 }, ask: 'granted', test: true, plan: m.list?.length, tapped: window.tapped }[m.do] ?? null; } } } };
  });
  await page.addInitScript({ path: path.join(__dirname, '../Orrery/bridge.js') });
  await page.goto(`http://localhost:${server.address().port}/`);
  await page.waitForSelector('#ios-box label', { state: 'attached' });
  assert(!(await page.evaluate(() => calls.some((c) => c.do === 'ask'))), "doesn't ask for notifications by itself");
  await page.evaluate(({ a, b, c, d }) => {
    hubData.pantry = [{ id: 'a', name: 'Oat milk', zone: 'Fridge', expiry: a }, { id: 'b', name: 'Tuna', zone: 'Pantry', expiry: b }, { id: 'o', name: 'Old jam', zone: 'Fridge', expiry: c }];
    hubData.beauty = []; hubData.medicine = [{ id: 'm', name: 'Cough syrup', category: 'Medicine', expiry: a }]; Object.keys(stuffData).forEach((k) => { stuffData[k] = []; });
    hubData.upkeep = [{ id: 'u', name: 'Change the bedsheets', every: 1, unit: 'weeks', last: c }, { id: 'v', name: 'Clean the fridge', every: 1, unit: 'weeks', last: d }];
    saveHubData(); switchModule('settings');
  }, { a: at(10), b: at(3), c: at(-20), d: at(-4) });
  await page.click('#ios-on'); await page.waitForFunction(() => calls.some((c) => c.do === 'plan' && c.list.length));
  const list = await page.evaluate(() => calls.filter((c) => c.do === 'plan').pop().list), on = (n) => list.find((x) => x.id === 'day-' + at(n));
  const first = list[0]; assert.equal(first.title, 'Home upkeep'); assert.equal(first.body, 'Change the bedsheets');
  assert([0, 1].some((n) => first.id === 'day-' + at(n)) && first.at > Date.now(), 'late upkeep comes at the next chance');
  assert.equal(on(3).title, 'Expires today'); assert.equal(on(3).body, 'Today: Tuna\nIn 7 days: Oat milk and Cough syrup\nTo do: Clean the fridge');
  assert.equal(on(10).body, 'Oat milk and Cough syrup'); assert(!JSON.stringify(list).includes('Old jam')); assert.equal(list.length, 3);
  assert.equal(new Date(on(10).at).getHours(), 9);
  await page.selectOption('#ios-before', '0'); await page.waitForFunction(() => !JSON.stringify(calls.filter((c) => c.do === 'plan').pop().list).includes('In 7'));
  await page.selectOption('#ios-before', '7'); await page.click('#ios-test'); await page.waitForFunction(() => document.querySelector('#ios-box').textContent.includes('5 seconds'));
  if (shots) { await page.evaluate(() => hideToast?.()); await page.locator('#ios-box').scrollIntoViewIfNeeded(); await page.screenshot({ path: shots + '/settings-phone.png' }); await page.setViewportSize({ width: 1180, height: 820 }); await page.screenshot({ path: shots + '/settings-ipad.png' }); }
  await page.evaluate(() => { tapped = true; return orreryApp.look(); }); assert(await page.evaluate(() => document.getElementById('urgent').open), 'a tapped reminder opens Urgent');
  await page.evaluate(() => closeDialogs()); await page.setViewportSize({ width: 393, height: 852 });
  await page.uncheck('#ios-on'); await page.waitForFunction(() => calls.filter((c) => c.do === 'plan').pop().list.length === 0);
  await page.evaluate(() => { document.documentElement.dataset.theme = 'dark'; }); await page.waitForFunction(() => calls.some((c) => c.do === 'theme' && c.theme === 'dark'));
  assert.deepEqual(errors, []); console.log('ok');
  await browser.close(); server.close();
})().catch((e) => { console.error(e); process.exit(1); });
