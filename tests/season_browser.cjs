// Run against the isolated review export, never a public deployment.
const { chromium } = require(process.env.PLAYWRIGHT_MODULE || 'playwright');
const fs = require('node:fs');
const assert = require('node:assert/strict');

async function run() {
  const base = process.env.SEASON_REVIEW_URL || 'http://127.0.0.1:5207';
  assert.match(base, /^http:\/\/(127\.0\.0\.1|localhost):\d+$/);
  const output = process.env.SEASON_REVIEW_OUTPUT || 'builds/season-review';
  fs.mkdirSync(output, { recursive: true });
  const browser = await chromium.launch({
    headless: true,
    executablePath: process.env.PLAYWRIGHT_EXECUTABLE_PATH || undefined,
    args: ['--use-angle=swiftshader', '--enable-webgl', '--ignore-gpu-blocklist',
      '--enable-unsafe-swiftshader'],
  });
  const context = await browser.newContext({ viewport: { width: 1280, height: 720 } });
  const page = await context.newPage();
  const errors = [];
  const consoleLog = [];
  const externalRequests = [];
  const failedRequests = [];
  page.on('request', request => {
    if (/^https?:/.test(request.url()) && !request.url().startsWith(`${base}/`)) {
      externalRequests.push(request.url());
    }
  });
  page.on('requestfailed', request => failedRequests.push(request.url()));
  page.on('pageerror', error => errors.push(String(error)));
  page.on('console', message => {
    consoleLog.push(`${message.type()}: ${message.text()}`);
    if (message.type() === 'error') errors.push(message.text());
  });
  const report = { base, combinations: [], interactions: {}, errors, externalRequests, failedRequests };
  async function command(action, value) {
    return page.evaluate(({ action, value }) => {
      window.lightingReviewCommand(JSON.stringify({ action, value }));
      return window.lightingReviewStats;
    }, { action, value });
  }
  async function settle(milliseconds = 250) {
    await page.waitForTimeout(milliseconds);
    return command('stats');
  }
  try {
    await page.goto(`${base}/review/index.html?seed=8&season=0&mood=0&scene=trailhead`);
    await page.waitForFunction(() => window.lightingReviewStats, null, { timeout: 120000 });
    assert.deepEqual(errors, [], 'Review must load without script or resource errors');
    const route = (await command('stats')).route;
    const webgl = await page.evaluate(() => {
      const gl = document.querySelector('canvas').getContext('webgl2');
      return gl && gl.getParameter(gl.VERSION);
    });
    assert.match(webgl, /WebGL 2/);
    report.webgl = webgl;
    for (const season of [0, 1]) {
      await command('season', season);
      for (const mood of [0, 1, 2]) {
        await command('mood', mood);
        const prefix = `${['summer', 'autumn'][season]}-${['morning', 'golden', 'blue'][mood]}`;
        for (const scene of ['trailhead', 'forest', 'midtrail', 'rest', 'stairs', 'summit', 'overview']) {
          await command('scene', scene);
          const stats = await settle();
          assert.equal(stats.route, route);
          assert.equal(stats.season, season);
          assert.equal(stats.mood, mood);
          assert.ok(stats.leaves + stats.motes <= 22);
          if (season) assert.ok(stats.litter > 15);
          await page.screenshot({ path: `${output}/web-${prefix}-${scene}.png` });
          report.combinations.push({ prefix, scene, ...stats });
        }
      }
    }
    await command('mood', 1);
    await command('surface_probe');
    await page.waitForFunction(() => window.lightingReviewStats?.surface_probe?.stone_changed > 0);
    report.materialProbe = (await command('stats')).surface_probe;
    assert.equal(report.materialProbe.alpha_mismatches, 0);
    assert.ok(report.materialProbe.actor_changed > 0);
    await command('scene', 'stairs');
    await command('live');
    await page.locator('canvas').focus();
    let stairBefore = await settle();
    await page.keyboard.down('ArrowUp');
    await page.waitForTimeout(650);
    await page.keyboard.up('ArrowUp');
    let stairAfter = await settle();
    assert.ok(stairAfter.player[1] < stairBefore.player[1] - 20);
    await page.keyboard.down('ArrowDown');
    await page.waitForTimeout(450);
    await page.keyboard.up('ArrowDown');
    let descended = await settle();
    assert.ok(descended.player[1] > stairAfter.player[1] + 10);
    await page.keyboard.down('ArrowRight');
    await page.waitForTimeout(250);
    await page.keyboard.up('ArrowRight');
    let stationary = await settle();
    assert.deepEqual(stationary.player, descended.player, 'Horizontal input cannot bypass stair physics');
    const shadowBeforeZoom = [stationary.surface_recipe, stationary.surface_samples];
    await page.keyboard.press('+');
    stationary = await settle();
    assert.notEqual(stationary.zoom, descended.zoom, 'Manual zoom must actually change scale');
    assert.deepEqual([stationary.surface_recipe, stationary.surface_samples], shadowBeforeZoom);
    report.interactions.stairsAndAnchoring = true;
    await command('scene', 'trailhead');
    await command('live');
    await page.locator('canvas').focus();
    let before = await settle();
    await page.keyboard.down('ArrowLeft');
    await page.waitForTimeout(800);
    await page.keyboard.up('ArrowLeft');
    let after = await settle();
    assert.ok(Math.hypot(after.player[0] - before.player[0], after.player[1] - before.player[1]) > 30);
    report.interactions.walk = { before: before.player, after: after.player };
    await page.keyboard.down('ArrowRight');
    await page.waitForTimeout(300);
    await page.keyboard.up('ArrowRight');
    const reversed = await settle();
    assert.ok(reversed.player[0] > after.player[0] + 10);
    report.interactions.reverseWalk = true;
    await page.keyboard.press('t');
    after = await settle(450);
    assert.equal(after.seed, before.seed);
    assert.equal(after.season, before.season);
    assert.equal(after.mood, before.mood);
    assert.ok(Math.hypot(after.player[0] - before.player[0], after.player[1] - before.player[1]) < 1);
    report.interactions.replay = true;
    await page.keyboard.press('o');
    before = await settle(1300);
    assert.ok(before.overview);
    after = await settle(600);
    assert.deepEqual(after.camera, before.camera);
    report.interactions.staticOverview = true;
    await page.keyboard.press('r');
    after = await settle(1800);
    assert.notEqual(after.seed, before.seed);
    assert.notEqual(after.route, before.route);
    assert.ok(after.overview);
    before = after;
    after = await settle(600);
    assert.deepEqual(after.camera, before.camera);
    assert.equal(after.zoom, before.zoom);
    report.interactions.newHikeKeepsMap = { seed: after.seed, season: after.season, mood: after.mood };
    await page.keyboard.press('t');
    after = await settle(450);
    assert.equal(after.seed, before.seed);
    assert.equal(after.route, before.route);
    assert.ok(after.overview);
    report.interactions.replayKeepsMap = true;
    await page.keyboard.press('o');
    after = await settle(1300);
    assert.ok(!after.overview);
    report.interactions.returnToWalk = true;
    const seeds = [0, 1, 2, 8, 3, 4, 0, 1, 2, 8, 3, 4];
    for (const seed of seeds) {
      await command('seed', seed);
      await settle(60);
    }
    report.regeneration = (await command('stats')).regeneration_ms;
    await page.goto(`${base}/index.html`);
    await page.waitForFunction(() => document.querySelector('canvas')?.width > 0);
    await page.waitForTimeout(4500);
    assert.equal(await page.evaluate(() => typeof window.lightingReviewCommand), 'undefined');
    await page.screenshot({ path: `${output}/web-production-start.png` });
    await page.locator('canvas').focus();
    await page.keyboard.press('o');
    await page.waitForTimeout(1300);
    await page.screenshot({ path: `${output}/web-production-toggle.png` });
    await page.keyboard.press('r');
    await page.waitForTimeout(1800);
    await page.keyboard.press('t');
    await page.waitForTimeout(300);
    await page.keyboard.press('o');
    await page.waitForTimeout(1300);
    await page.screenshot({ path: `${output}/web-production-new-map.png` });
    report.productionLoadedWithoutFixture = true;
    assert.deepEqual(errors, []);
    assert.deepEqual(externalRequests, [], 'Game resources must remain local');
    assert.deepEqual(failedRequests, [], 'No missing or failed resource requests');
    report.passed = true;
  } finally {
    fs.writeFileSync(`${output}/browser-results.json`, JSON.stringify(report, null, 2));
    fs.writeFileSync(`${output}/browser-console.log`, consoleLog.join('\n'));
    await browser.close();
  }
  console.log(`PASS: WebGL2, ${report.combinations.length} seasonal route views, actual walk/T/O/R, static map, local production export; ${errors.length} console errors`);
}

run().catch(error => { console.error(error); process.exitCode = 1; });
