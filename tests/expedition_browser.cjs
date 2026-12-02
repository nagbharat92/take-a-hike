// Local, isolated export only. Production has no test bridge.
const { chromium } = require(process.env.PLAYWRIGHT_MODULE || 'playwright');
const fs = require('node:fs');
const assert = require('node:assert/strict');

async function run() {
  const base = process.env.EXPEDITION_REVIEW_URL || 'http://127.0.0.1:5218';
  assert.match(base, /^http:\/\/127\.0\.0\.1:\d+$/);
  const output = process.env.EXPEDITION_REVIEW_OUTPUT || 'builds/expedition-review';
  fs.mkdirSync(output, { recursive: true });
  const softwareRendering = process.env.PLAYWRIGHT_USE_SOFTWARE_RENDERING !== '0';
  const browserArgs = ['--enable-webgl', '--ignore-gpu-blocklist'];
  if (softwareRendering) browserArgs.push('--use-angle=swiftshader', '--enable-unsafe-swiftshader');
  const browser = await chromium.launch({
    headless: true,
    executablePath: process.env.PLAYWRIGHT_EXECUTABLE_PATH,
    args: browserArgs,
  });
  const context = await browser.newContext({ viewport: { width: 1280, height: 720 } });
  const page = await context.newPage();
  const errors = [], external = [], failed = [];
  page.on('pageerror', e => errors.push(String(e)));
  page.on('console', m => { if (m.type() === 'error') errors.push(m.text()); });
  page.on('request', r => { if (/^https?:/.test(r.url()) && !r.url().startsWith(`${base}/`)) external.push(r.url()); });
  page.on('requestfailed', r => failed.push(r.url()));
  const report = { softwareRendering, combinations: [], controls: {}, errors, external, failed };
  async function command(action, value) {
    return page.evaluate(({ action, value }) => {
      window.lightingReviewCommand(JSON.stringify({ action, value }));
      return window.lightingReviewStats;
    }, { action, value });
  }
  async function settle(ms = 120) {
    await page.waitForTimeout(ms);
    return command('stats');
  }
  try {
    await page.goto(`${base}/review/index.html`);
    await page.waitForFunction(() => window.lightingReviewStats?.hero === 'ancient tree', null, { timeout: 120000 });
    const route = (await command('stats')).route;
    report.webgl = await page.evaluate(() => document.querySelector('canvas').getContext('webgl2').getParameter(0x1F02));
    report.gpu = await page.evaluate(() => {
      const gl = document.querySelector('canvas').getContext('webgl2');
      const info = gl.getExtension('WEBGL_debug_renderer_info');
      return info ? gl.getParameter(info.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER);
    });
    assert.match(report.webgl, /WebGL 2/);
    for (const season of [0, 1, 2]) {
      await command('season', season);
      for (const day of [0.28, 0.67, 0.96]) {
        await command('day', day);
        for (const scene of ['giant', 'lake', 'waterfall', 'meadow', 'vista', 'summit', 'overview']) {
          await command('scene', scene);
          const stats = await settle();
          assert.equal(stats.route, route);
          assert.equal(stats.season, season);
          if (season === 2) assert.ok(stats.snow > 15);
          assert.ok(stats.weather_particles <= 76);
          await page.screenshot({ path: `${output}/web-s${season}-t${day.toFixed(2)}-${scene}.png` });
          report.combinations.push({ season, day, scene, ...stats });
        }
      }
      await command('season', 0);
      await command('day', 0.67);
      await command('surface_probe');
      await page.waitForFunction(() => window.lightingReviewStats?.surface_probe?.stone_changed > 0);
      report.materialProbe = (await command('stats')).surface_probe;
      assert.equal(report.materialProbe.alpha_mismatches, 0);
      assert.ok(report.materialProbe.actor_changed > 0);
      assert.ok(report.materialProbe.stone_changed > 0);
    }
    await command('scene', 'overview');
    const overview = await settle(850);
    await command('clock_live', true);
    const still = await settle(400);
    assert.deepEqual(still.camera, overview.camera);
    assert.equal(still.clock, overview.clock);
    report.controls.staticOverview = true;
    await command('scene', 'stairs');
    await command('live');
    await page.locator('canvas').focus();
    const stairBefore = await settle();
    await page.keyboard.down('ArrowRight');
    await page.waitForTimeout(300);
    await page.keyboard.up('ArrowRight');
    const side = await settle();
    assert.deepEqual(side.player, stairBefore.player);
    await page.keyboard.down('ArrowUp');
    await page.waitForTimeout(450);
    await page.keyboard.up('ArrowUp');
    const up = await settle();
    assert.ok(up.player[1] < stairBefore.player[1] - 20);
    await page.keyboard.down('ArrowDown');
    await page.waitForTimeout(300);
    await page.keyboard.up('ArrowDown');
    assert.ok((await settle()).player[1] > up.player[1] + 10);
    report.controls.stairsAndGating = true;
    await page.keyboard.press('Escape');
    const paused = await settle();
    assert.equal(paused.paused, true);
    const pauseStill = await settle(350);
    assert.equal(pauseStill.clock, paused.clock);
    await page.keyboard.press('Escape');
    assert.equal((await settle()).paused, false);
    report.controls.pauseClock = true;
    await command('scene', 'trailhead');
    await command('live');
    let before = await settle();
    await page.keyboard.down('a'); await page.waitForTimeout(350); await page.keyboard.up('a');
    let after = await settle();
    assert.ok(after.player[0] < before.player[0] - 20);
    await page.keyboard.down('d'); await page.waitForTimeout(250); await page.keyboard.up('d');
    assert.ok((await settle()).player[0] > after.player[0] + 10);
    report.controls.walkBothWays = true;
    await page.keyboard.press('o'); await settle(850);
    const map = await command('stats');
    await page.keyboard.press('Equal'); await settle();
    const zoomed = await command('stats');
    assert.ok(zoomed.zoom > map.zoom);
    await page.waitForTimeout(250);
    assert.deepEqual((await command('stats')).camera, zoomed.camera);
    await page.keyboard.press('t');
    const replay = await settle();
    assert.equal(replay.route, route);
    assert.equal(replay.overview, true);
    assert.equal(replay.clock, 0);
    report.controls.replayZoomAndMap = true;
    await page.keyboard.press('r');
    const fresh = await settle(700);
    assert.notEqual(fresh.route, route);
    assert.equal(fresh.overview, true);
    report.controls.newHike = true;
    await command('seed', 8);
    await command('clock_live', false);
    for (const season of [0, 2]) {
      await command('season', season); await command('weather'); await command('scene', 'lake');
      const weather = await settle();
      assert.ok(weather.precipitation > 0.3);
      assert.equal(weather.weather, season === 2 ? 'snow' : 'rain');
      await page.screenshot({ path: `${output}/web-weather-s${season}.png` });
      report.combinations.push({ condition: 'weather', ...weather });
    }
    await command('record');
    await page.waitForTimeout(2500);
    await command('stop');
    report.frames = await command('stats');
    await page.goto(`${base}/index.html`);
    await page.waitForSelector('canvas', { timeout: 60000 });
    await page.waitForTimeout(2500);
    assert.equal(await page.evaluate(() => typeof window.lightingReviewCommand), 'undefined');
    await page.screenshot({ path: `${output}/web-production.png` });
    assert.deepEqual(errors, []);
    assert.deepEqual(external, []);
    assert.deepEqual(failed, []);
  } finally {
    fs.writeFileSync(`${output}/web-results.json`, JSON.stringify(report, null, 2));
    await browser.close();
  }
  console.log(`PASS WebGL2: ${report.combinations.length} captures, ${Object.keys(report.controls).length} control groups; no errors or external requests`);
}
run().catch(e => { console.error(e); process.exitCode = 1; });
