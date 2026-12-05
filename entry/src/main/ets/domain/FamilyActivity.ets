const DAY_MS: number = 86_400_000;
const MAX_ROUNDS: number = 300;

export interface FamilyRound {
  day: number;
  firstMs: number;
}

export interface FamilyState {
  enabled: boolean;
  rounds: FamilyRound[];
}

export interface FamilyDay {
  day: number;
  shown: number;
  opened: number;
  medianMs: number | undefined;
}

export interface FamilyReport {
  shown: number;
  opened: number;
  medianMs: number | undefined;
  days: FamilyDay[];
}

export function localDay(now: number): number {
  const current = new Date(now);
  return Date.UTC(current.getFullYear(), current.getMonth(), current.getDate()) / DAY_MS;
}

export function dayLabel(day: number): string {
  const date = new Date(day * DAY_MS);
  return (date.getUTCMonth() + 1).toString() + '月' + date.getUTCDate().toString() + '日';
}

export function retainedRounds(rounds: FamilyRound[], now: number): FamilyRound[] {
  const today = localDay(now);
  return rounds.filter((round: FamilyRound): boolean => round.day >= today - 29 && round.day <= today)
    .slice(-MAX_ROUNDS);
}

export function readFamilyState(saved: string, now: number): FamilyState {
  const records = saved.split('|');
  const enabled = records.shift();
  if (enabled !== '1' && enabled !== '0') return { enabled: false, rounds: [] };
  const rounds: FamilyRound[] = [];
  for (const record of records.slice(-MAX_ROUNDS)) {
    if (!/^\d+,(?:-1|\d+)$/.test(record)) continue;
    const values = record.split(',');
    const day = Number(values[0]);
    const firstMs = Number(values[1]);
    if (Number.isSafeInteger(day) && Number.isSafeInteger(firstMs) && firstMs <= DAY_MS) {
      rounds.push({ day: day, firstMs: firstMs });
    }
  }
  return { enabled: enabled === '1', rounds: retainedRounds(rounds, now) };
}

export function familyStateString(state: FamilyState): string {
  const records = state.rounds.map((round: FamilyRound): string => round.day.toString() + ',' + round.firstMs.toString());
  return [state.enabled ? '1' : '0', ...records].join('|');
}

function countOpened(rounds: FamilyRound[]): number {
  return rounds.filter((round: FamilyRound): boolean => round.firstMs >= 0).length;
}

function median(rounds: FamilyRound[]): number | undefined {
  const values = rounds.filter((round: FamilyRound): boolean => round.firstMs >= 0)
    .map((round: FamilyRound): number => round.firstMs)
    .sort((left: number, right: number): number => left - right);
  if (values.length === 0) return undefined;
  const upper = Math.floor(values.length / 2);
  const lower = Math.floor((values.length - 1) / 2);
  return (values[lower] + values[upper]) / 2;
}

export function familyReport(rounds: FamilyRound[], period: number, now: number): FamilyReport {
  const today = localDay(now);
  const first = today - period + 1;
  const included = rounds.filter((round: FamilyRound): boolean => round.day >= first && round.day <= today);
  const days: FamilyDay[] = [];
  for (let day = first; day <= today; day += 1) {
    const daily = included.filter((round: FamilyRound): boolean => round.day === day);
    days.push({ day: day, shown: daily.length, opened: countOpened(daily), medianMs: median(daily) });
  }
  return { shown: included.length, opened: countOpened(included), medianMs: median(included), days: days };
}

export function latencyLabel(value: number | undefined): string {
  if (value === undefined) return '—';
  if (value < 1000) return '<1 秒';
  return (value / 1000).toFixed(value < 10_000 ? 1 : 0).replace(/\.0$/, '') + ' 秒';
}

export class BubbleViewingTime {
  private elapsed: number = 0;
  private started: number | undefined;

  setVisible(visible: boolean, uptime: number): void {
    if (visible) {
      if (this.started === undefined) this.started = uptime;
    } else if (this.started !== undefined) {
      this.elapsed += Math.max(0, uptime - this.started);
      this.started = undefined;
    }
  }

  stop(uptime: number): number {
    this.setVisible(false, uptime);
    return Math.min(DAY_MS, this.elapsed);
  }
}
