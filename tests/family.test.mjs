import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';

const file = new URL('../entry/src/main/ets/domain/FamilyActivity.ets', import.meta.url);
const source = stripTypeScriptTypes(await readFile(file, 'utf8'));
const family = await import(`data:text/javascript;base64,${Buffer.from(source).toString('base64')}`);
const now = new Date(2026, 11, 3, 12).getTime();
const today = family.localDay(now);

test('参与汇总区分出现、有点开和未点开，仅用有点击的轮次算中位数', () => {
  const rows = [
    { day: today, firstMs: -1 },
    { day: today, firstMs: 3500 },
    { day: today - 1, firstMs: 8500 },
    { day: today - 8, firstMs: 1000 },
  ];
  const report = family.familyReport(rows, 7, now);
  assert.deepEqual([report.shown, report.opened, report.medianMs], [3, 2, 6000]);
  assert.equal(report.days.length, 7);
  assert.deepEqual(report.days.at(-1), { day: today, shown: 2, opened: 1, medianMs: 3500 });
  assert.equal(family.familyReport(rows, 30, now).shown, 4);
});

test('没有点击的日期显示空中位数，不把未点开解释为零秒', () => {
  const result = family.familyReport([{ day: today, firstMs: -1 }], 7, now);
  assert.equal(result.medianMs, undefined);
  assert.equal(family.latencyLabel(result.medianMs), '—');
  assert.equal(family.latencyLabel(400), '<1 秒');
});

test('只在泡泡可见时累计用时，重复触发生命周期不重置计时', () => {
  const timer = new family.BubbleViewingTime();
  timer.setVisible(true, 1000);
  timer.setVisible(true, 2000);
  timer.setVisible(false, 2500);
  timer.setVisible(false, 7000);
  timer.setVisible(true, 12000);
  assert.equal(timer.stop(13500), 3000);
  assert.equal(timer.stop(20000), 3000);
});

test('持久化保留最近 30 天和最多 300 条，读取后保留同一日和点击状态', () => {
  const rounds = Array.from({ length: 310 }, (_, i) => ({ day: today, firstMs: i * 100 }));
  rounds.unshift({ day: today - 30, firstMs: 6000 });
  rounds.push({ day: today + 1, firstMs: 6000 });
  const bounded = family.retainedRounds(rounds, now);
  assert.equal(bounded.length, 300);
  assert.equal(bounded[0].firstMs, 1000);
  const state = { enabled: true, rounds: bounded };
  assert.deepEqual(family.readFamilyState(family.familyStateString(state), now), state);
  assert.deepEqual(family.readFamilyState('bad preference', now), { enabled: false, rounds: [] });
});

test('本机记录默认关闭，重复点开只记首点，关闭与清除均写入存储', async () => {
  const url = (value) => `data:text/javascript;base64,${Buffer.from(value).toString('base64')}`;
  const mock = url(`
    let saved = '0';
    const store = {
      get: async () => saved,
      put: async (_key, value) => { saved = value; },
      flush: async () => {},
    };
    export const preferences = { getPreferences: async () => store };
  `);
  const file = new URL('../entry/src/main/ets/services/FamilyJournal.ets', import.meta.url);
  const service = stripTypeScriptTypes(await readFile(file, 'utf8'))
    .replace(/import \{ common \} from '[^']+';/, '')
    .replace('@kit.ArkData', mock)
    .replace(/import \{ FamilyRound, FamilyState, (.*) \} from '[^']+';/,
      (_, methods) => `import { ${methods} } from '${url(source)}';`);
  const { FamilyJournal } = await import(url(service));
  const journal = new FamilyJournal();
  await journal.open({});
  assert.equal(journal.showRound(), undefined);
  await journal.updateSettings(true, false);
  const first = journal.showRound();
  assert.ok(first);
  journal.tapRound(first, 1200);
  journal.tapRound(first, 2400);
  assert.ok(journal.showRound());
  await journal.updateSettings(false, false);
  assert.equal(journal.showRound(), undefined);
  const restarted = new FamilyJournal();
  await restarted.open({});
  assert.deepEqual(restarted.snapshot().rounds.map(round => round.firstMs), [1200, -1]);
  await restarted.updateSettings(false, true);
  const afterClear = new FamilyJournal();
  await afterClear.open({});
  assert.deepEqual(afterClear.snapshot(), { enabled: false, rounds: [] });
});
