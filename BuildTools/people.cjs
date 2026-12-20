/**
 * Generate local transparent character sheets from animated Three.js meshes.
 * Dependencies for rebuilding art only: three@0.160.1, playwright-core@1.60.0.
 * CHROMIUM can point to an existing Chromium binary. Run node BuildTools/people.cjs
 * to render everyone, or pass numeric IDs. Set PEOPLE_OUT for a scratch directory.
 */
const { chromium } = require('playwright-core');
const path = require('node:path');
const fs = require('node:fs/promises');
const output = process.env.PEOPLE_OUT || path.resolve(__dirname, '../Web/assets/people');
const requested = process.argv.slice(2).map(Number);
const preview = process.env.PEOPLE_PREVIEW === '1';

async function main() {
  if (preview && !process.env.PEOPLE_OUT) throw new Error('Set PEOPLE_OUT for previews.');
  const browser = await chromium.launch({
    ...(process.env.CHROMIUM ? { executablePath: process.env.CHROMIUM } : {}),
    args: process.platform === 'darwin' ? ['--enable-gpu', '--use-angle=metal'] : [],
  });
  try {
    await fs.mkdir(output, { recursive: true });
    const page = await browser.newPage();
    await page.route('**/*', route => route.abort());
    await page.addScriptTag({ path: path.join(path.dirname(require.resolve('three')), 'three.min.js') });
    await page.addScriptTag({ path: path.join(__dirname, 'people-model.js') });
    const count = await page.evaluate(() => studio.count);
    const ids = requested.length ? requested : Array.from({ length: count }, (_, i) => i);
    for (const id of ids) {
      const start = Date.now();
      if (!Number.isInteger(id) || id < 0 || id >= count) throw new Error('Invalid character ID');
      const art = await page.evaluate(({ id, preview }) => studio.render(id, preview), { id, preview });
      for (const [name, url] of Object.entries(art)) {
        const [header, data] = url.split(',');
        if (header !== 'data:image/webp;base64') throw new Error('WebP support is required');
        await fs.writeFile(path.join(output, id + name + '.webp'), Buffer.from(data, 'base64'));
      }
      console.log('Rendered figure', id, Date.now() - start, 'ms');
    }
  } finally {
    await browser.close();
  }
}
main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
