import assert from 'node:assert/strict';
import { test } from 'node:test';

import {
  computePlayOrders,
  embedJson,
  escapeHtml,
  foundPageContent,
  notFoundPageContent,
  parseSharePath,
  renderSharePage,
  toPublicShareData,
} from './share';
import type { PublicStroke } from './share';

const sharedDoc = {
  version: 1,
  shareId: 'P5J94wMXekzsN_RjhtSH',
  ownerUid: 'owner-uid',
  artworkId: 'artwork_1795749749920',
  artworkName: '函館の鳥',
  createdAt: '2026-11-26T06:10:00.000Z',
  canvasWidth: 390,
  canvasHeight: 707.6,
  strokeCount: 2,
  totalSteps: 3960,
  totalDistance: 3.692,
  sharedAt: { seconds: 1, nanoseconds: 0 },
  strokes: [
    {
      polyline: '_p~iF~ps|U',
      pointCount: 1,
      x: 202.3,
      y: 255.6,
      scale: 3.77,
      rotation: 0,
      groupId: 'garmin_1795359820741',
      date: '2026-11-22T15:03:40.968Z',
      steps: 2560,
      distance: 2.21,
    },
    'broken',
  ],
};

test('共有ページの URL を読む', () => {
  assert.deepEqual(parseSharePath('/s/P5J94wMXekzsN_RjhtSH'), {
    shareId: 'P5J94wMXekzsN_RjhtSH',
    image: false,
  });
  assert.deepEqual(parseSharePath('/s/P5J94wMXekzsN_RjhtSH/'), {
    shareId: 'P5J94wMXekzsN_RjhtSH',
    image: false,
  });
  assert.deepEqual(parseSharePath('/s/P5J94wMXekzsN_RjhtSH/image.png'), {
    shareId: 'P5J94wMXekzsN_RjhtSH',
    image: true,
  });
  assert.equal(parseSharePath('/s/'), null);
  assert.equal(parseSharePath('/s/short'), null);
  assert.equal(parseSharePath('/s/../users/x'), null);
  assert.equal(parseSharePath('/s/P5J94wMXekzsN_RjhtSH/other'), null);
  assert.equal(parseSharePath('/share/?id=P5J94wMXekzsN_RjhtSH'), null);
});

test('ページに出すのは再生に必要な項目だけ（作成者や作品の ID は出さない）', () => {
  const data = toPublicShareData(sharedDoc);
  assert.ok(data);
  assert.equal(data.artworkName, '函館の鳥');
  assert.equal(data.strokes.length, 1);
  assert.deepEqual(Object.keys(data.strokes[0]).sort(), [
    'date', 'distance', 'layer', 'placedAt', 'polyline', 'rotation', 'scale', 'steps', 'x', 'y',
  ]);
  const json = JSON.stringify(data);
  assert.ok(!json.includes('owner-uid'));
  assert.ok(!json.includes('artwork_1795749749920'));
  assert.ok(!json.includes('garmin_1795359820741'));
});

test('設定ができる前の共有データは地図を公開し、重なり順は並び順で埋める', () => {
  const data = toPublicShareData(sharedDoc);
  assert.ok(data);
  assert.equal(data.showLocation, true);
  assert.equal(data.strokes[0].polyline, '_p~iF~ps|U');
  assert.equal(data.strokes[0].layer, 0);
  assert.equal(data.strokes[0].placedAt, null);
});

test('地図を公開しない共有データでは、緯度経度（polyline）を出さない', () => {
  const data = toPublicShareData({
    ...sharedDoc,
    version: 2,
    showLocation: false,
    strokes: [
      {
        ...sharedDoc.strokes[0] as Record<string, unknown>,
        // 万一 polyline が残っていても出さない
        polyline: '_p~iF~ps|U',
        shape: '??_ibE?',
        layer: 3,
        placedAt: '2026-11-21T01:00:00.000Z',
      },
    ],
  });
  assert.ok(data);
  assert.equal(data.showLocation, false);
  const [stroke] = data.strokes;
  assert.equal(stroke.polyline, undefined);
  assert.equal(stroke.shape, '??_ibE?');
  assert.equal(stroke.layer, 3);
  assert.equal(stroke.placedAt, '2026-11-21T01:00:00.000Z');
  assert.equal(stroke.date, '2026-11-22T15:03:40.968Z');
  assert.equal(stroke.steps, 2560);
  assert.ok(!JSON.stringify(data).includes('_p~iF~ps|U'));
});

test('キャンバスの大きさがない共有データは再生できない', () => {
  assert.equal(toPublicShareData({ strokes: [] }), null);
  assert.equal(toPublicShareData({ canvasWidth: 0, canvasHeight: 600 }), null);
});

test('作品名が空なら無題の作品にする', () => {
  const data = toPublicShareData({ ...sharedDoc, artworkName: '  ' });
  assert.equal(data?.artworkName, '無題の作品');
});

test('作品名などを HTML に入れるときは無害化する', () => {
  assert.equal(
    escapeHtml(`<img src=x onerror="alert('x')">&`),
    '&lt;img src=x onerror=&quot;alert(&#39;x&#39;)&quot;&gt;&amp;',
  );
});

test('埋め込む JSON から </script> で抜け出せない', () => {
  const embedded = embedJson({ name: '</script><script>alert(1)</script>' });
  assert.ok(!embedded.includes('</script>'));
  assert.deepEqual(JSON.parse(embedded), { name: '</script><script>alert(1)</script>' });
});

test('テンプレートを埋める（値の中の {{...}} は埋め直さない）', () => {
  const data = toPublicShareData({ ...sharedDoc, artworkName: '{{SHARE_DATA}}<b>' });
  assert.ok(data);
  const html = renderSharePage(
    '<title>{{TITLE}}</title><meta content="{{IMAGE_URL}}">' +
      '<script type="application/json">{{SHARE_DATA}}</script>{{UNKNOWN}}',
    foundPageContent(data, 'https://gpstroke.web.app', 'P5J94wMXekzsN_RjhtSH'),
  );
  assert.ok(html.includes('<title>{{SHARE_DATA}}&lt;b&gt; | GPStroke</title>'));
  assert.ok(html.includes('content="https://gpstroke.web.app/s/P5J94wMXekzsN_RjhtSH/image.png"'));
  assert.ok(html.includes('{{UNKNOWN}}'));
  const json = /<script type="application\/json">(.*)<\/script>/.exec(html)?.[1];
  assert.equal(JSON.parse(json ?? 'null').artworkName, '{{SHARE_DATA}}<b>');
});

test('作品が見つからないときは共有データを null にする', () => {
  const html = renderSharePage(
    '<title>{{TITLE}}</title><script>{{SHARE_DATA}}</script>',
    notFoundPageContent('https://gpstroke.web.app'),
  );
  assert.equal(html, '<title>作品が見つかりません | GPStroke</title><script>null</script>');
});

test('説明文に作品の概要を入れる', () => {
  const data = toPublicShareData(sharedDoc);
  assert.ok(data);
  assert.equal(
    foundPageContent(data, 'https://gpstroke.web.app', 'P5J94wMXekzsN_RjhtSH').description,
    '歩いた軌跡を集めて描いた GPS アート（1 ストローク · 3,960 歩 · 3.69 km）',
  );
});

/** 再生順のテスト用のストローク（指定しない項目は既定値） */
const stroke = (fields: Partial<PublicStroke> & { layer: number }): PublicStroke => ({
  polyline: '',
  x: 0,
  y: 0,
  scale: 1,
  rotation: 0,
  placedAt: null,
  date: '',
  steps: 0,
  distance: 0,
  ...fields,
});

test('記録順: 記録日時の古い順に並べ、日時が分からないものは末尾', () => {
  const orders = computePlayOrders([
    stroke({ layer: 0, date: '2026-03-01T00:00:00.000Z' }),
    stroke({ layer: 1, date: '' }),
    stroke({ layer: 2, date: '2026-01-01T00:00:00.000Z' }),
    stroke({ layer: 3, date: '2026-02-01T00:00:00.000Z' }),
  ]);
  assert.deepEqual(orders.recorded, [2, 3, 0, 1]);
});

test('距離の長い順: 同じ距離は重なり順のまま', () => {
  const orders = computePlayOrders(
    [1.2, 3.5, 1.2, 0.4, 3.5].map((distance, i) => stroke({ layer: i, distance })),
  );
  assert.deepEqual(orders.distance, [1, 4, 0, 2, 3]);
});

test('配置順: 配置日時の古い順に並べ、配置日時の無いものは先頭に重なり順のまま', () => {
  const placed = computePlayOrders([
    stroke({ layer: 0, placedAt: '2026-11-25T10:02:00.000Z' }),
    stroke({ layer: 1, placedAt: '2026-11-25T10:00:00.000Z' }),
    stroke({ layer: 2, placedAt: '2026-11-25T10:01:00.000Z' }),
  ]);
  assert.deepEqual(placed.placement, [1, 2, 0]);

  const mixed = computePlayOrders([
    stroke({ layer: 0, placedAt: '2026-11-25T10:00:00.000Z' }),
    stroke({ layer: 1 }),
    stroke({ layer: 2 }),
  ]);
  assert.deepEqual(mixed.placement, [1, 2, 0]);
});

test('値が同じときは、共有データの並び（記録順）ではなく作品の重なり順を保つ', () => {
  // 共有データは記録順に並んでいて、重なり順（layer）とは一致しない
  const orders = computePlayOrders([
    stroke({ layer: 2, distance: 1 }),
    stroke({ layer: 0, distance: 1 }),
    stroke({ layer: 1, distance: 1 }),
  ]);
  assert.deepEqual(orders.distance, [1, 2, 0]);
  assert.deepEqual(orders.placement, [1, 2, 0]);
});

test('共有ページに再生順ごとの並びを渡す', () => {
  const data = toPublicShareData({
    ...sharedDoc,
    version: 2,
    strokes: [
      { ...(sharedDoc.strokes[0] as Record<string, unknown>), layer: 1, distance: 1.0,
        date: '2026-11-20T00:00:00.000Z', placedAt: '2026-11-21T00:00:00.000Z' },
      { ...(sharedDoc.strokes[0] as Record<string, unknown>), layer: 0, distance: 2.0,
        date: '2026-11-22T00:00:00.000Z', placedAt: '2026-11-21T00:01:00.000Z' },
    ],
  });
  assert.ok(data);
  assert.deepEqual(data.playOrders, {
    recorded: [0, 1],
    distance: [1, 0],
    placement: [0, 1],
  });
});
