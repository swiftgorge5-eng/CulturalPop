import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';

const dir = new URL('../entry/src/main/ets/domain/', import.meta.url);
const url = (source) => `data:text/javascript;base64,${Buffer.from(source).toString('base64')}`;
const catalog = url(stripTypeScriptTypes(await readFile(new URL('Catalog.ets', dir), 'utf8')));
const module = stripTypeScriptTypes(await readFile(new URL('Discovery.ets', dir), 'utf8'))
  .replace(/import \{ CUES, CulturalCue \} from '.\/Catalog';/, `import { CUES } from '${catalog}';`);
const { anchor, bubbleTargets, bubbleCardArea, isDisplaySentence, liveDiscoveries, localDiscoveries, photoBox, usePhotoCover, validBox } = await import(url(module));
const { CUES } = await import(catalog);
const officialCatalog = JSON.parse(await readFile(new URL('../knowledge/catalog.json', import.meta.url), 'utf8'));

function line(text, x = 10, y = 20) {
  return { text, points: [{ x, y }, { x: x + 25, y }, { x: x + 25, y: y + 12 }, { x, y: y + 12 }] };
}

function live(bubbles, status = 'ok') {
  return JSON.stringify({ requestId: 'a'.repeat(32), mode: 'live', status, model: 'deepseek-v4.1-flash-1017', bubbles });
}

test('出包时的原生知识库与云端使用同一份清单', () => {
  assert.deepEqual(CUES, officialCatalog.cues);
  assert.ok(CUES.every((item) => isDisplaySentence(item.sentence)));
});

test('全角 PED XING 和日本菜单文字均可映射', () => {
  const regions = localDiscoveries([line('ＰＥＤ　ＸＩＮＧ'), line('お通し', 60, 55)], 100, 100, 'auto');
  assert.deepEqual(regions.map((item) => item.id), ['us_ped_xing', 'jp_otoshi']);
  assert.deepEqual(regions[0].bbox, [0.1, 0.2, 0.35, 0.32]);
});

test('跨地区、缺少辅助线索和词边界不产出文化泡泡', () => {
  assert.deepEqual(localDiscoveries([line('BARBIE BBQ')], 100, 100, 'auto'), []);
  assert.deepEqual(localDiscoveries([line('BARBIE')], 100, 100, 'au'), []);
  assert.deepEqual(localDiscoveries([line('BARBIES BBQ')], 100, 100, 'au'), []);
  assert.deepEqual(localDiscoveries([line('PED XING')], 100, 100, 'jp'), []);
  assert.equal(localDiscoveries([line('BARBIE BBQ')], 100, 100, 'au')[0].id, 'au_barbie');
});

test('坐标超框与危险、多句文案安全降级', () => {
  for (const box of [[1.1, .2, .3, .4], [.4, .2, .3, .4], [NaN, .2, .5, .4], [0, 0, 1, 1]]) {
    assert.equal(validBox(box), false);
  }
  assert.equal(isDisplaySentence('先看图。再说。'), false);
  assert.equal(isDisplaySentence('你必须跑过去。'), false);
});

test('云端展示即时生成的句子，并保留已知条目的地区限制', () => {
  const generated = '有些日本神社会在入口旁放一只水盆，供来访的人净手。';
  const region = { id: 'jp_temizu', bbox: [.35,.25,.75,.55], displaySentence: generated };
  assert.equal(liveDiscoveries(live([region]), 'jp').bubbles[0].displaySentence, generated);
  assert.equal(liveDiscoveries(live([region]), 'auto').status, 'no_reliable_information');
  assert.throws(() => liveDiscoveries(live([region], 'no_reliable_information'), 'jp'));
});

test('未收录的文化线索通过输出检查后可以显示', () => {
  const region = { id: 'live_1', bbox: [.3,.36,.7,.51], displaySentence: 'おみくじ是日本神社里用来抽运势的小纸签。' };
  assert.deepEqual(liveDiscoveries(live([region]), 'jp').bubbles, [region]);
  assert.equal(liveDiscoveries(live([{ ...region, id: 'unknown' }]), 'jp').bubbles.length, 0);
  assert.equal(liveDiscoveries(live([{ ...region, displaySentence: '请访问 https://example.org。' }]), 'jp').bubbles.length, 0);
  const { model, ...legacy } = JSON.parse(live([region]));
  assert.throws(() => liveDiscoveries(JSON.stringify(legacy), 'jp'));
});

test('拒绝伪装的运行模式', () => {
  assert.throws(() => liveDiscoveries(live([]).replace('"live"', '"mock"'), 'auto'));
});

test('横竖屏留黑边框的坐标及边缘点击区域', () => {
  assert.deepEqual(anchor([.4,.4,.6,.6], 400, 800, 400, 400), { x: 176, y: 176 });
  assert.deepEqual(anchor([.4,.4,.6,.6], 800, 400, 300, 500), { x: 126, y: 226 });
  assert.deepEqual(anchor([.98,.98,1,1], 300, 300, 300, 300), { x: 252, y: 252 });
});

test('取景框中的线索描边与原图在两种方向的实际可见区域对齐', () => {
  const detection = [.25, .25, .75, .75];
  assert.deepEqual(photoBox(detection, 800, 400, 400, 400), { x: 100, y: 150, width: 200, height: 100 });
  assert.deepEqual(photoBox(detection, 400, 800, 400, 400), { x: 150, y: 100, width: 100, height: 200 });
});

test('靠近照片边缘的线索使用完整取景，居中的线索可以使用铺满视图', () => {
  const center = { id: 'center', bbox: [.3, .3, .6, .6] };
  const edge = { id: 'edge', bbox: [.02, .01, .4, .04] };
  assert.equal(usePhotoCover(400, 800, 400, 640, [center]), true);
  assert.equal(usePhotoCover(400, 800, 400, 640, [center, edge]), false);
  assert.equal(usePhotoCover(800, 400, 400, 640, [center]), false);
  assert.deepEqual(photoBox(center.bbox, 400, 800, 400, 640, true), { x: 120, y: 160, width: 120, height: 240 });
});

test('同一区域内分行的美式道路标线合并，两处无关文字保持分开', () => {
  const result = localDiscoveries([line('XING', 20, 10), line('PED', 22, 26)], 100, 100, 'us');
  assert.deepEqual(result[0].bbox, [0.2, 0.1, 0.47, 0.38]);
  assert.deepEqual(localDiscoveries([line('XING', 64, 10), line('PED', 22, 26)], 100, 100, 'us'), []);
});

test('照片上的泡泡使用显示坐标，相邻泡泡之间保留点击空间', () => {
  const boxes = [
    { x: 120, y: 210, width: 40, height: 20 },
    { x: 135, y: 215, width: 30, height: 20 },
    { x: 0, y: 0, width: 20, height: 12 },
  ];
  const targets = bubbleTargets(boxes, 330, 680);
  assert.deepEqual(targets, [{ x: 116, y: 196 }, { x: 178, y: 201 }, { x: 8, y: 60 }]);
});

test('解释卡贴着同一个泡泡，在底边向上展开，在横屏也留在照片内', () => {
  const [top, bottom] = bubbleTargets([
    { x: 0, y: 0, width: 20, height: 20 },
    { x: 315, y: 665, width: 15, height: 15 },
  ], 330, 680);
  const below = bubbleCardArea(top, 330, 680);
  assert.equal(below.above, false);
  assert.equal(below.y, top.y + 48 + 4);
  assert.equal(below.x, 8);
  const above = bubbleCardArea(bottom, 330, 680);
  assert.equal(above.above, true);
  assert.equal(above.y + above.height, bottom.y - 4);
  assert.equal(above.x + above.width, 322);
  const landscape = bubbleCardArea({ x: 300, y: 120 }, 680, 260);
  assert.ok(landscape.height > 0);
  assert.ok(landscape.y + landscape.height <= 252);
});
