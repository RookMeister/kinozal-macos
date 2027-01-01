// Рисует картинки для README и сайта: docs/media/*.jpg.
//   cd scripts/media && npm install && node render.js          все картинки
//   node render.js home title                                  только названные
// Нужен Playwright с Chromium (npm install --no-save playwright && npx playwright install chromium).

const fs = require('fs');
const os = require('os');
const path = require('path');
const { pathToFileURL } = require('url');
const { chromium } = require('playwright');
const screens = require('./screens');

const media = path.join(__dirname, '../../docs/media');
const url = (file) => pathToFileURL(file).href;

(async () => {
  const names = process.argv.slice(2).length ? process.argv.slice(2) : Object.keys(screens);
  const unknown = names.filter((name) => !screens[name]);
  if (unknown.length) throw new Error(`Нет такого экрана: ${unknown.join(', ')}. Есть: ${Object.keys(screens).join(', ')}`);

  const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'kinozal-media-'));
  const browser = await chromium.launch();
  try {
    // Вдвое крупнее, чтобы текст был чётким на экранах Retina.
    const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: 2 });
    for (const name of names) {
      const file = path.join(folder, `${name}.html`);
      fs.writeFileSync(file, `<!DOCTYPE html><html lang="ru"><meta charset="utf-8"><link rel="stylesheet" href="${url(require.resolve('@fontsource-variable/inter/opsz.css'))}"><link rel="stylesheet" href="${url(path.join(__dirname, 'style.css'))}"><body>${screens[name](url(media))}</body></html>`);
      await page.goto(url(file));
      await page.evaluate(() => document.fonts.ready);
      if (!(await page.evaluate(() => document.fonts.check('13px "Inter Variable"', 'Кино')))) throw new Error('Шрифт Inter не загрузился: сначала npm install');
      await page.locator('body > div').screenshot({ path: path.join(media, `${name}.jpg`), type: 'jpeg', quality: 86 });
      console.log(`docs/media/${name}.jpg`);
    }
  } finally {
    await browser.close();
    fs.rmSync(folder, { recursive: true, force: true });
  }
})().catch((error) => {
  console.error(error.message);
  process.exit(1);
});
