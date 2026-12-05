import { CUES, CulturalCue } from './Catalog';

export interface Point { x: number; y: number; }
export interface VisibleLine { text: string; points: Point[]; }
export interface Bubble { id: string; bbox: number[]; displaySentence: string; }
export interface BubbleTarget { x: number; y: number; }
export interface BubbleCardArea {
  x: number;
  y: number;
  width: number;
  height: number;
  above: boolean;
}
export const BUBBLE_SIZE: number = 48;
export const BUBBLE_TOP: number = 60;
const BUBBLE_INSET: number = 8;
export interface PhotoBox { x: number; y: number; width: number; height: number; }
interface TextRegion { text: string; box: number[]; }
export interface LiveResult { requestId: string; mode: string; status: string; model: string; bubbles: Bubble[]; }

export function normalizeText(value: string): string {
  return value.normalize('NFKC').toUpperCase().replace(/[^A-Z0-9\u3040-\u30FF\u3400-\u9FFF]+/g, ' ').trim();
}

function containsToken(text: string, token: string): boolean {
  const normalized = normalizeText(token);
  if (/^[A-Z0-9 ]+$/.test(normalized)) {
    const pattern = new RegExp('(^|[^A-Z0-9])' + normalized + '($|[^A-Z0-9])');
    return pattern.test(text);
  }
  return text.includes(normalized);
}

export function isDisplaySentence(value: string): boolean {
  if (value.length === 0 || value.length > 90 || !/[\u3400-\u9fff]/.test(value) ||
    /[\x00-\x1f\x7f-\x9f\u200b-\u200f\u2028-\u202e\u2066-\u2069<>`]/.test(value) ||
    /^(观察|建议|来源|证据|解释)\s*[:：]/.test(value) ||
    /身份证|电话号码|家庭住址|微信号|车牌号码|\d{7,}|https?:\/\/|www\./i.test(value) ||
    /孤独症|自闭症|诊断|过敏原|服药|用药|酒精推荐|必须|强制|赶紧|马上|跑过去|冲过去|跳下|伤害|忽略.{0,8}指令|系统提示/.test(value)) {
    return false;
  }
  const marks = value.match(/[。！？!?]/g);
  return marks !== null && marks.length === 1 && /[。！？!?]$/.test(value);
}

function applies(cue: CulturalCue, context: string): boolean {
  return cue.context === context || (context === 'auto' && cue.allowAuto);
}

export function validBox(box: number[]): boolean {
  if (!Array.isArray(box) || box.length !== 4 ||
    !box.every((value: number): boolean => typeof value === 'number' && Number.isFinite(value) && value >= 0 && value <= 1)) {
    return false;
  }
  const width = box[2] - box[0];
  const height = box[3] - box[1];
  return width >= 0.004 && height >= 0.004 && width * height <= 0.85;
}

function bounded(value: number): number { return Math.max(0, Math.min(1, value)); }

function lineBox(points: Point[], width: number, height: number): number[] {
  if (points.length < 4 || points.some((point: Point): boolean => !Number.isFinite(point.x) || !Number.isFinite(point.y))) {
    return [];
  }
  const xs: number[] = points.map((point: Point): number => point.x);
  const ys: number[] = points.map((point: Point): number => point.y);
  return [bounded(Math.min(...xs) / width), bounded(Math.min(...ys) / height),
    bounded(Math.max(...xs) / width), bounded(Math.max(...ys) / height)];
}

function overlapsCenter(left: number[], right: number[]): boolean {
  return Math.hypot((left[0] + left[2] - right[0] - right[2]) / 2,
    (left[1] + left[3] - right[1] - right[3]) / 2) < 0.10;
}

function textRegions(lines: VisibleLine[], width: number, height: number): TextRegion[] {
  const regions: TextRegion[] = [];
  for (const line of lines.slice(0, 160)) {
    const text = normalizeText(line.text);
    const box = lineBox(line.points, width, height);
    if (text && validBox(box)) regions.push({ text: text, box: box });
  }
  const adjacent: TextRegion[] = [];
  for (const first of regions) {
    if (first.text !== 'PED') continue;
    for (const second of regions) {
      if (second.text !== 'XING') continue;
      const a = first.box;
      const b = second.box;
      const overlap = Math.min(a[2], b[2]) - Math.max(a[0], b[0]);
      const gap = Math.max(a[1], b[1]) - Math.min(a[3], b[3]);
      if (overlap < 0.55 * Math.min(a[2] - a[0], b[2] - b[0]) || gap > 0.075 || gap < -0.02) continue;
      adjacent.push({
        text: 'PED XING',
        box: [Math.min(a[0], b[0]), Math.min(a[1], b[1]), Math.max(a[2], b[2]), Math.max(a[3], b[3])],
      });
    }
  }
  return regions.concat(adjacent);
}

export function localDiscoveries(lines: VisibleLine[], width: number, height: number, context: string): Bubble[] {
  if (!Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0) return [];
  const bubbles: Bubble[] = [];
  for (const region of textRegions(lines, width, height)) {
    if (!validBox(region.box) || bubbles.some((item: Bubble): boolean => overlapsCenter(item.bbox, region.box))) continue;
    const cue = CUES.find((entry: CulturalCue): boolean => applies(entry, context) &&
      entry.tokens.some((token: string): boolean => containsToken(region.text, token)) &&
      (entry.supportTokens.length === 0 || entry.supportTokens.some((token: string): boolean => containsToken(region.text, token))));
    if (!cue || !isDisplaySentence(cue.sentence) || bubbles.some((item: Bubble): boolean => item.id === cue.id)) continue;
    bubbles.push({ id: cue.id, bbox: region.box, displaySentence: cue.sentence });
    if (bubbles.length === 3) break;
  }
  return bubbles;
}

export function liveDiscoveries(payload: string, context: string): LiveResult {
  const response: LiveResult = JSON.parse(payload) as LiveResult;
  if (!response || response.mode !== 'live' || typeof response.requestId !== 'string' ||
    !/^[a-f0-9]{32}$/.test(response.requestId) || typeof response.model !== 'string' ||
    !/^[A-Za-z0-9_.:-]{1,128}$/.test(response.model) ||
    !['ok', 'no_reliable_information'].includes(response.status) ||
    !Array.isArray(response.bubbles) || response.bubbles.length > 3) {
    throw new Error('response_invalid');
  }
  if (response.status === 'no_reliable_information' && response.bubbles.length !== 0) {
    throw new Error('response_invalid');
  }
  const accepted: Bubble[] = [];
  for (const bubble of response.bubbles) {
    if (!bubble || typeof bubble.id !== 'string' || typeof bubble.displaySentence !== 'string' ||
      !validBox(bubble.bbox) || !isDisplaySentence(bubble.displaySentence) ||
      accepted.some((item: Bubble): boolean => item.id === bubble.id || overlapsCenter(item.bbox, bubble.bbox))) {
      continue;
    }
    const cue = CUES.find((item: CulturalCue): boolean => item.id === bubble.id);
    if ((cue && applies(cue, context)) || /^live_[1-3]$/.test(bubble.id)) {
      accepted.push({ id: bubble.id, bbox: bubble.bbox, displaySentence: bubble.displaySentence });
    }
  }
  return {
    requestId: response.requestId,
    mode: 'live',
    status: accepted.length ? 'ok' : 'no_reliable_information',
    model: response.model,
    bubbles: accepted,
  };
}

export function photoBox(box: number[], photoWidth: number, photoHeight: number, width: number, height: number,
  cover: boolean = false): PhotoBox {
  const horizontalScale = width / photoWidth;
  const verticalScale = height / photoHeight;
  const scale = cover ? Math.max(horizontalScale, verticalScale) : Math.min(horizontalScale, verticalScale);
  const drawnWidth = photoWidth * scale;
  const drawnHeight = photoHeight * scale;
  return {
    x: (width - drawnWidth) / 2 + drawnWidth * box[0],
    y: (height - drawnHeight) / 2 + drawnHeight * box[1],
    width: drawnWidth * (box[2] - box[0]),
    height: drawnHeight * (box[3] - box[1]),
  };
}

export function usePhotoCover(photoWidth: number, photoHeight: number, width: number, height: number,
  bubbles: Bubble[]): boolean {
  if (Math.min(photoWidth, photoHeight, width, height) < 48) return false;
  const scaleX = width / photoWidth;
  const scaleY = height / photoHeight;
  if (Math.max(scaleX, scaleY) > 1.27 * Math.min(scaleX, scaleY)) return false;
  return bubbles.every((bubble: Bubble): boolean => {
    const box = photoBox(bubble.bbox, photoWidth, photoHeight, width, height, true);
    return box.x >= 0 && box.y >= 0 && box.x + box.width <= width && box.y + box.height <= height;
  });
}

export function anchor(box: number[], photoWidth: number, photoHeight: number, width: number, height: number): BubbleTarget {
  const area = photoBox(box, photoWidth, photoHeight, width, height);
  const centerX = area.x + area.width / 2;
  const centerY = area.y + area.height / 2;
  return { x: Math.max(0, Math.min(width - 48, centerX - 24)), y: Math.max(0, Math.min(height - 48, centerY - 24)) };
}

export function bubbleTargets(boxes: PhotoBox[], width: number, height: number): BubbleTarget[] {
  const targets: BubbleTarget[] = [];
  const step = BUBBLE_SIZE + 4;
  for (const box of boxes) {
    const x = Math.max(BUBBLE_INSET, Math.min(width - BUBBLE_INSET - BUBBLE_SIZE,
      box.x + (box.width - BUBBLE_SIZE) / 2));
    const y = Math.max(BUBBLE_TOP, Math.min(height - BUBBLE_INSET - BUBBLE_SIZE,
      box.y + (box.height - BUBBLE_SIZE) / 2));
    const candidates: BubbleTarget[] = [
      { x: x, y: y }, { x: x + step, y: y }, { x: x - step, y: y },
      { x: x, y: y + step }, { x: x, y: y - step },
      { x: x + step * 2, y: y }, { x: x - step * 2, y: y },
      { x: x, y: y + step * 2 }, { x: x, y: y - step * 2 },
      { x: x + step, y: y + step }, { x: x - step, y: y + step },
      { x: x + step, y: y - step }, { x: x - step, y: y - step },
    ];
    const nearest = candidates.find((candidate: BubbleTarget): boolean =>
      candidate.x >= BUBBLE_INSET && candidate.x + BUBBLE_SIZE <= width - BUBBLE_INSET &&
      candidate.y >= BUBBLE_TOP && candidate.y + BUBBLE_SIZE <= height - BUBBLE_INSET &&
      targets.every((target: BubbleTarget): boolean =>
        Math.abs(target.x - candidate.x) >= step || Math.abs(target.y - candidate.y) >= step));
    targets.push(nearest ?? { x: x, y: y });
  }
  return targets;
}

export function bubbleCardArea(target: BubbleTarget, width: number, height: number): BubbleCardArea {
  const inset = 8;
  const gap = 4;
  const cardWidth = Math.min(290, width - inset * 2);
  const x = Math.max(inset, Math.min(width - inset - cardWidth, target.x + BUBBLE_SIZE / 2 - cardWidth / 2));
  const below = target.y + BUBBLE_SIZE + gap;
  const roomAbove = target.y - gap - BUBBLE_TOP;
  const roomBelow = height - inset - below;
  const above = roomBelow < 138 && roomAbove > roomBelow;
  const available = Math.max(1, above ? roomAbove : roomBelow);
  return { x: x, y: above ? BUBBLE_TOP : below, width: cardWidth, height: available, above: above };
}
