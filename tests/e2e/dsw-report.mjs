// Drives the DeepSee Web addon "reportPages" (Ideas Portal DPI-I-282) in a real browser:
// opens the Monday briefing dashboard in DeepSee Web, checks the lists, saves the PDF, moves a
// widget to a new list, saves again, and checks that DSW kept the arrangement after a reload.
//   node dsw-report.mjs http://localhost:52780 out
import { chromium } from 'playwright';
import fs from 'fs';
import assert from 'assert';

const base = process.argv[2] || 'http://localhost:52780';
const out = process.argv[3] || 'out';
fs.mkdirSync(out, { recursive: true });
const DASH = base + '/dsw/index.html#/SC/Rush%20Ahead/Monday%20briefing.dashboard';

const browser = await chromium.launch();
const ctx = await browser.newContext({ viewport: { width: 1440, height: 1500 }, acceptDownloads: true });
const page = await ctx.newPage();
const errors = [];
page.on('console', m => { if (m.type() === 'error' || /reportPages|addon/i.test(m.text())) { errors.push(m.text().slice(0, 300)); console.log('console', m.type(), m.text().slice(0, 300)); } });
page.on('pageerror', e => { errors.push(e.message); console.log('pageerror', e.message); });

async function openDashboard() {
  await page.goto(base + '/dsw/index.html#/SC', { waitUntil: 'load' });
  await page.waitForTimeout(1500);
  await page.goto(DASH, { waitUntil: 'load' });
  try {
    await page.waitForSelector('.dsw-rp .dsw-rp-list', { timeout: 60000 });
    await page.waitForFunction(() => document.querySelectorAll('svg.highcharts-root').length >= 3 && document.querySelectorAll('.lpt-tableBlock td').length >= 10, null, { timeout: 60000 });
  } catch (e) {
    await page.screenshot({ path: `${out}/failed.png`, fullPage: true });
    fs.writeFileSync(`${out}/failed.html`, await page.content());
    throw e;
  }
  await page.waitForTimeout(2500);   // chart animations
}

async function savePdf(name) {
  const [download] = await Promise.all([page.waitForEvent('download', { timeout: 60000 }), page.click('.dsw-rp button.dsw-rp-main')]);
  const file = `${out}/${name}`;
  await download.saveAs(file);
  const pdf = fs.readFileSync(file).toString('latin1');
  assert.ok(pdf.startsWith('%PDF-1.4'), 'the file is a PDF');
  assert.ok(pdf.trimEnd().endsWith('%%EOF'), 'the PDF is complete');
  return { suggested: download.suggestedFilename(), pdf, pages: pdf.split('/Type /Page ').length - 1, pictures: pdf.split('/Subtype /Image').length - 1 };
}
const has = (pdf, text) => pdf.includes('(' + text.replace(/[()]/g, m => '\\' + m));

// 1. sign in to DeepSee Web
await page.goto(base + '/dsw/index.html#/login', { waitUntil: 'load' });
await page.waitForSelector('#dswLogin', { timeout: 60000 });
await page.fill('#dswLogin', 'SuperUser');
await page.fill('#dswPasword', 'SYS');
if (await page.locator('#ns').isVisible()) await page.fill('#ns', 'SC');
await page.click('#login');
await page.waitForTimeout(4000);

// 2. the dashboard in DeepSee Web, with the addon as one of its widgets
await openDashboard();
await page.screenshot({ path: `${out}/dsw-dashboard.png`, fullPage: true });
await page.locator('.dsw-rp').screenshot({ path: `${out}/dsw-addon.png` });
assert.equal(await page.locator('dsw-widget').count(), 6, 'five widgets and the report addon');
assert.equal(await page.locator('.dsw-rp-title').inputValue(), 'Monday pack');
const listTitles = await page.locator('.dsw-rp-head input').evaluateAll(es => es.map(e => e.value));
assert.deepEqual(listTitles, ['Orders at risk', 'Stock'], 'default arrangement from the dashboard definition');
assert.equal(await page.locator('.dsw-rp-item').count(), 5, 'all five widgets are on the lists');

// 3. Save PDF: one page per list, charts as pictures, pivot tables as text
const first = await savePdf('monday-pack.pdf');
console.log('first PDF:', first.suggested, first.pages, 'pages,', first.pictures, 'pictures,', first.pdf.length, 'bytes');
assert.equal(first.suggested, 'Monday pack.pdf');
assert.equal(first.pages, 2, 'two lists, two pages');
assert.equal(first.pictures, 3, 'three charts as pictures');
for (const t of ['Orders at risk', 'Stock', 'Store orders at risk, by store', 'What stops orders from shipping', 'When the late orders are due',
  'Parts that run short', 'Stock that will be written off', 'Hilltop General Store', 'Value at risk', 'Dark Chocolate Santas', 'Baskets short', 'Page 2 of 2']) {
  assert.ok(has(first.pdf, t), `the PDF has the text "${t}"`);
}

// 4. organise: a third list, move one widget to it, name it, take one widget off, landscape
await page.click('.dsw-rp-bar button:has-text("+ List")');
assert.equal(await page.locator('.dsw-rp-list').count(), 3);
const third = page.locator('.dsw-rp-head input').nth(2);
await third.fill('Write-off');
await third.dispatchEvent('change');
const row = page.locator('.dsw-rp-item', { hasText: 'Stock that will be written off' });
await row.locator('select[title="Move to another list"]').selectOption({ index: 2 });
assert.equal(await page.locator('.dsw-rp-list').nth(2).locator('.dsw-rp-item').count(), 1, 'the widget moved to the third list');
await page.locator('.dsw-rp-item', { hasText: 'When the late orders are due' }).locator('button[title="Take off the report"]').click();
assert.ok(await page.locator('.dsw-rp-pool button', { hasText: 'When the late orders are due' }).isVisible(), 'it waits under "Not in the report"');
await page.locator('.dsw-rp-bar select[title="Orientation"]').selectOption('l');
await page.locator('.dsw-rp').screenshot({ path: `${out}/dsw-addon-3-lists.png` });
const second = await savePdf('three-lists.pdf');
console.log('second PDF:', second.pages, 'pages,', second.pictures, 'pictures');
assert.equal(second.pages, 3, 'three lists, three pages');
assert.equal(second.pictures, 2, 'two charts left');
assert.ok(has(second.pdf, 'Write-off'), 'the new list title is printed');
assert.ok(!has(second.pdf, 'When the late orders are due'), 'the widget taken off is not printed');
assert.ok(/MediaBox \[0 0 841\.89 595\.28\]/.test(second.pdf), 'landscape A4');

// 5. DeepSee Web keeps the arrangement (its own widget settings storage)
await openDashboard();
assert.deepEqual(await page.locator('.dsw-rp-head input').evaluateAll(es => es.map(e => e.value)), ['Orders at risk', 'Stock', 'Write-off'], 'lists kept after reload');
assert.equal(await page.locator('.dsw-rp-item').count(), 4);

// 6. put the widget back, portrait again
await page.locator('.dsw-rp-pool button', { hasText: 'When the late orders are due' }).click();
await page.locator('.dsw-rp-bar select[title="Orientation"]').selectOption('p');
const last = await savePdf('three-lists-all.pdf');
assert.equal(last.pictures, 3);
assert.ok(has(last.pdf, 'When the late orders are due'));

const bad = errors.filter(e => /reportPages/i.test(e));
assert.equal(bad.length, 0, 'no addon errors in the console: ' + bad.join(' | '));
console.log('DSW report addon: OK');
await browser.close();
