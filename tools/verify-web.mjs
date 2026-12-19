import assert from 'node:assert/strict';
import { mkdir } from 'node:fs/promises';
import { once } from 'node:events';
import { chromium } from 'playwright-core';
import { createStaticServer } from '../server.mjs';

const output = 'output/web-landscape';
const sizes = [[568, 320], [667, 375], [844, 390], [932, 430], [1024, 768], [1366, 768], [1440, 900], [1920, 1080]];
await mkdir(output, { recursive: true });
const browser = await chromium.launch();
const server = createStaticServer('dist/web').listen(0, '127.0.0.1');
try {
  await once(server, 'listening');
  const page = await browser.newPage({ hasTouch: true, locale: 'zh-CN' });
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  page.on('response', response => { if (response.status() >= 400) errors.push(response.url()); });
  page.setDefaultTimeout(8000);
  const base = `http://127.0.0.1:${server.address().port}/`;
  const action = name => page.locator(`[data-action="${name}"]`);
  const waitForLayout = () => page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(() => resolve()))));
  const capture = async (name, saveImage = true) => {
    await waitForLayout();
    const overflow = await page.evaluate(() => {
      const issues = [];
      for (const element of document.querySelectorAll('main,.game-head,.route,.tray-grid,.dock,.win-card,.level-grid,.game-title,.hero-button')) {
        if (element.scrollWidth > element.clientWidth + 1 || element.scrollHeight > element.clientHeight + 1) issues.push(element.className);
      }
      for (const element of document.querySelectorAll('main button,.course,.board-canvas,.feedback,.stage-bar,.level-card')) {
        const rect = element.getBoundingClientRect();
        if (rect.width && (rect.left < -1 || rect.top < -1 || rect.bottom > innerHeight + 1 || rect.right > innerWidth + 1)) issues.push(element.className);
      }
      const steps = [...document.querySelectorAll('.course li')];
      steps.slice(0, -1).forEach((step, i) => {
        const current = step.getBoundingClientRect(), next = steps[i + 1].getBoundingClientRect();
        const direction = step.querySelector('.arrow')?.dataset.direction;
        const aligned = direction === 'down'
          ? next.top > current.bottom && Math.abs(current.left - next.left) < 1
          : current.top === next.top && (direction === 'right' ? next.left > current.right
            : direction === 'left' && next.right < current.left);
        if (!aligned) issues.push(`course step ${i + 1} (${direction})`);
      });
      return issues;
    });
    if (saveImage || overflow.length) await page.screenshot({ path: `${output}/${name}.png` });
    assert.deepEqual(overflow, [], `${name} layout errors: ${overflow.join(', ')}`);
  };
  await page.goto(base);
  for (const [width, height] of sizes) {
    await page.setViewportSize({ width, height });
    const size = `${width}x${height}`;
    await page.locator('.home').waitFor();
    await capture(`${size}-home`);
    const examples = [1, 5, 65, 76, 80];
    const levels = width === 568 ? Array.from({ length: 80 }, (_, i) => i + 1) : examples;
    for (const level of levels) {
      await page.goto(`${base}#/level/${level}`);
      await page.locator('.game-title b').filter({ hasText: `第 ${String(level).padStart(2, '0')} 关` }).waitFor();
      await capture(`${size}-level-${level}`, examples.includes(level));
    }
    await action('home').click();
    console.log(`${size} home and ${levels.length} levels passed`);
  }
  await page.setViewportSize({ width: 667, height: 375 });
  await page.locator('.home').waitFor();
  await page.locator('[data-difficulty=starter]').tap();
  await page.locator('.level-card[data-level="1"]').tap();
  await action('intro-next').tap();
  await action('intro-close').tap();
  await action('help').tap();
  await action('intro').tap();
  await action('intro-close').tap();
  await action('hint').tap();
  await action('skip').waitFor();
  await action('skip').tap();
  await page.locator('.win').waitFor();
  await capture('667x375-win');
  await action('next').tap();
  await page.locator('.game').waitFor();
  await page.goto(`${base}#/level/65`);
  await page.locator('[data-piece="4"]').tap();
  await action('cw').tap();
  assert.equal(await page.locator('[data-piece="4"]').getAttribute('data-turn'), '1');
  const card = await page.locator('[data-piece="4"]').boundingBox();
  const destination = await page.evaluate(() => {
    const rect = document.querySelector('.board-canvas').getBoundingClientRect();
    const [left, top] = window.racingClub.view.camera.project([.85, .16, 1.35]);
    return { left: rect.left + left, top: rect.top + top };
  });
  await page.mouse.move(card.x + card.width / 2, card.y + card.height / 2);
  await page.mouse.down();
  await page.mouse.move(destination.left, destination.top, { steps: 8 });
  await page.mouse.up();
  await page.locator('[data-piece="4"].is-placed').waitFor();
  await page.setViewportSize({ width: 375, height: 667 });
  await page.locator('#orientation').waitFor();
  const paused = await page.evaluate(() => window.racingClub.session.time());
  await page.keyboard.press('h');
  await waitForLayout();
  assert.equal(await page.evaluate(() => window.racingClub.session.time()), paused);
  await page.screenshot({ path: `${output}/portrait.png` });
  await page.setViewportSize({ width: 844, height: 390 });
  await page.locator('#orientation').waitFor({ state: 'hidden' });
  await action('home').tap();
  await page.locator('.home').waitFor();
  await page.reload();
  await page.locator('.hero-button[data-level="65"]').tap();
  await page.locator('[data-piece="4"].is-placed').waitFor();
  assert.deepEqual(await page.evaluate(() => window.racingClub.session.placed), [{ id: 4, x: 0, y: 0, r: 1 }]);
  for (let hint = 0; hint < 4; hint++) await action('hint').tap();
  await action('skip').waitFor();
  await capture('844x390-run');
  assert.deepEqual(await page.evaluate(() => {
    const { session } = window.racingClub;
    return [session.startGate, session.finishGate];
  }), ['A', 'A']);
  await page.setViewportSize({ width: 440, height: 315 });
  await page.getByText('请扩大游戏窗口').waitFor();
  const pausedRun = await page.evaluate(() => window.racingClub.session.runProgress);
  await waitForLayout();
  assert.equal(await page.evaluate(() => window.racingClub.session.runProgress), pausedRun);
  await page.setViewportSize({ width: 844, height: 390 });
  await page.locator('#orientation').waitFor({ state: 'hidden' });
  await action('skip').tap();
  await page.locator('.win').waitFor();
  assert.equal(await page.evaluate(() => window.racingClub.session.store.scores(65).length), 1);
  await action('next').tap();
  await page.locator('.game-title b').filter({ hasText: '第 66 关' }).waitFor();
  await action('settings').tap();
  await action('confirm-clear').tap();
  await action('clear').tap();
  await page.reload();
  await page.locator('.game').waitFor();
  assert.deepEqual(await page.evaluate(() => {
    const { session, rules } = window.racingClub;
    return [rules.levels.filter(level => session.solved(level.id)).length, session.store.scores(65).length];
  }), [0, 1]);
  await page.goto(`${base}#/level/3`);
  await page.locator('.game-title b').filter({ hasText: '第 03 关' }).waitFor();
  for (const key of ['1', 'q', 'Enter', 'ArrowRight']) await page.keyboard.press(key);
  const placements = () => page.evaluate(() => window.racingClub.session.placed);
  assert.deepEqual(await placements(), [{ id: 1, x: 1, y: 0, r: 3 }]);
  await page.keyboard.press('Control+z');
  assert.deepEqual(await placements(), [{ id: 1, x: 0, y: 0, r: 3 }]);
  await page.keyboard.press('Delete');
  assert.deepEqual(await placements(), []);
  await action('settings').click();
  const fullscreen = page.locator('.club-dialog [data-fullscreen]');
  if (await fullscreen.count()) {
    await page.evaluate(() => {
      document.documentElement.requestFullscreen = async () => { throw new DOMException('Unavailable'); };
    });
    await fullscreen.click();
    await page.getByText('全屏不可用').waitFor();
  }
  await action('close').click();
  await page.emulateMedia({ reducedMotion: 'reduce' });
  for (const [level, next] of [[16, 17], [64, 65], [80, null]]) {
    await page.goto(`${base}#/level/${level}`);
    await page.locator('.game-title b').filter({ hasText: `第 ${level} 关` }).waitFor();
    const count = await page.locator('.piece-card').count();
    for (let i = 0; i < count; i++) await action('hint').tap();
    await page.locator('.win').waitFor();
    await action('next').tap();
    if (next) await page.locator('.game-title b').filter({ hasText: `第 ${next} 关` }).waitFor();
    else await page.locator('.home').waitFor();
  }
  assert.deepEqual(errors, []);
  console.log('Tutorial, touch, drag, keyboard, pause, resume, auto-run, skip, next, clear, reduced motion and final level passed');
} finally {
  await browser.close();
  server.close();
}
