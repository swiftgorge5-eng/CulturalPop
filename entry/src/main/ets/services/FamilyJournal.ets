import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { FamilyRound, FamilyState, familyStateString, localDay, readFamilyState, retainedRounds } from '../domain/FamilyActivity';

const STORE: preferences.Options = { name: 'family_activity' };
const KEY: string = 'activity_v1';

export class FamilyJournal {
  private store: preferences.Preferences | undefined;
  private opening: Promise<void> | undefined;
  private pending: Promise<void> = Promise.resolve();
  private state: FamilyState = { enabled: false, rounds: [] };
  private settingsPending: boolean = false;
  writeFailed: boolean = false;

  open(context: common.UIAbilityContext): Promise<void> {
    if (!this.opening) {
      this.opening = this.read(context).catch((error: Error): void => {
        this.opening = undefined;
        throw error;
      });
    }
    return this.opening;
  }

  private async read(context: common.UIAbilityContext): Promise<void> {
    const store = await preferences.getPreferences(context, STORE);
    const saved = await store.get(KEY, '0');
    this.state = readFamilyState(typeof saved === 'string' ? saved : '0', Date.now());
    this.store = store;
    if (typeof saved === 'string' && saved !== familyStateString(this.state)) {
      await this.persist(this.state).catch((): void => {});
    }
  }

  isRecording(): boolean {
    return this.state.enabled && !this.settingsPending;
  }

  snapshot(): FamilyState {
    const rounds = retainedRounds(this.state.rounds, Date.now())
      .map((round: FamilyRound): FamilyRound => ({ day: round.day, firstMs: round.firstMs }));
    return { enabled: this.state.enabled, rounds: rounds };
  }

  showRound(): FamilyRound | undefined {
    if (!this.isRecording()) return undefined;
    const now = Date.now();
    const round: FamilyRound = { day: localDay(now), firstMs: -1 };
    this.state.rounds = retainedRounds(this.state.rounds.concat([round]), now);
    void this.persist(this.state).catch((): void => {});
    return round;
  }

  tapRound(round: FamilyRound, elapsed: number): void {
    if (!this.isRecording() || round.firstMs >= 0 || !this.state.rounds.includes(round)) return;
    round.firstMs = Math.round(elapsed);
    this.state.rounds = retainedRounds(this.state.rounds, Date.now());
    void this.persist(this.state).catch((): void => {});
  }

  async updateSettings(enabled: boolean, clear: boolean): Promise<void> {
    if (this.settingsPending) return;
    this.settingsPending = true;
    try {
      const next: FamilyState = { enabled: enabled, rounds: clear ? [] : retainedRounds(this.state.rounds, Date.now()) };
      await this.persist(next);
      this.state = next;
    } finally {
      this.settingsPending = false;
    }
  }

  private persist(state: FamilyState): Promise<void> {
    const saved = familyStateString(state);
    const write = this.pending.then(async (): Promise<void> => {
      const store = this.store;
      if (!store) throw new Error('family_store_unavailable');
      await store.put(KEY, saved);
      await store.flush();
      this.writeFailed = false;
    });
    this.pending = write.catch((): void => { this.writeFailed = true; });
    return write;
  }
}
