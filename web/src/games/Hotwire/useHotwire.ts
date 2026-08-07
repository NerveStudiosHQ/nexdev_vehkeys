import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { mulberry32 } from '@/lib/utils';
import type { GameStats, HotwireConfig } from '@/types';

export type HotwirePhase = 'preview' | 'input' | 'won' | 'lost';

export type NodeVisualState = 'idle' | 'previewing' | 'decoy' | 'latched' | 'wrong';

export interface HotwireNode {
  readonly index: number;
  readonly row: number;
  readonly col: number;
  readonly label: string;
}

export interface UseHotwireOptions {

  onFinish: (stats: GameStats, success: boolean) => void;
}

export interface UseHotwireResult {
  readonly rows: number;
  readonly columns: number;
  readonly nodes: readonly HotwireNode[];
  readonly sequence: readonly number[];
  readonly sequenceLength: number;
  readonly nodeStates: readonly NodeVisualState[];
  readonly phase: HotwirePhase;
  readonly latched: number;
  readonly mistakes: number;
  readonly lives: number;
  readonly timeLeftMs: number;
  readonly timeLimitMs: number;
  readonly timeFraction: number;
  readonly previewProgress: number;
  readonly revealCount: number;
  readonly flowT: number;
  readonly wrongIndex: number | null;
  readonly sparkKey: number;
  readonly progress: number;
  readonly acceptsInput: boolean;
  press: (index: number) => void;
}

const LABEL_POOL = '123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ0';

const INTRO_MS = 420;
const TAIL_MS = 360;
const BASE_STEP_MS = 520;
const WRONG_FLASH_MS = 380;
const WIN_HOLD_MS = 760;
const LOSE_HOLD_MS = 900;

const MAX_FRAME_MS = 100;

const NO_DECOYS: readonly number[] = [];

function clampInt(value: number | undefined, lo: number, hi: number, fallback: number): number {
  const n = Math.floor(Number(value));
  if (!Number.isFinite(n)) return fallback;
  return Math.min(hi, Math.max(lo, n));
}

function clampNum(value: number | undefined, lo: number, hi: number, fallback: number): number {
  const n = Number(value);
  if (!Number.isFinite(n)) return fallback;
  return Math.min(hi, Math.max(lo, n));
}

function clamp01(n: number): number {
  return n < 0 ? 0 : n > 1 ? 1 : n;
}

function pick(rand: () => number, length: number): number {
  return Math.min(length - 1, Math.floor(rand() * length));
}

interface DecoyFlash {
  readonly index: number;
  readonly at: number;
  readonly durationMs: number;
}

interface HotwirePlan {
  readonly rows: number;
  readonly columns: number;
  readonly total: number;
  readonly nodes: readonly HotwireNode[];
  readonly sequence: readonly number[];
  readonly labelIndex: ReadonlyMap<string, number>;
  readonly decoyFlashes: readonly DecoyFlash[];
  readonly timeLimitMs: number;

  readonly lives: number;

  readonly reportCap: number;
  readonly introMs: number;
  readonly stepMs: number;
  readonly previewMs: number;
}

function buildNodes(rows: number, columns: number): HotwireNode[] {
  const nodes: HotwireNode[] = [];
  for (let row = 0; row < rows; row += 1) {
    for (let col = 0; col < columns; col += 1) {
      const index = row * columns + col;
      nodes.push({ index, row, col, label: LABEL_POOL.charAt(index % LABEL_POOL.length) });
    }
  }
  return nodes;
}

function neighboursOf(index: number, rows: number, columns: number): number[] {
  const row = Math.floor(index / columns);
  const col = index % columns;
  const out: number[] = [];
  if (row > 0) out.push(index - columns);
  if (row < rows - 1) out.push(index + columns);
  if (col > 0) out.push(index - 1);
  if (col < columns - 1) out.push(index + 1);
  return out;
}

function buildSequence(
  rand: () => number,
  rows: number,
  columns: number,
  wanted: number,
): number[] {
  const total = rows * columns;
  const target = Math.min(Math.max(wanted, 1), total);
  const visited = new Set<number>();
  const sequence: number[] = [];

  let current = pick(rand, total);
  sequence.push(current);
  visited.add(current);

  while (sequence.length < target) {
    const open = neighboursOf(current, rows, columns).filter((n) => !visited.has(n));
    let next: number;
    if (open.length > 0) {
      next = open[pick(rand, open.length)];
    } else {
      const free: number[] = [];
      for (let i = 0; i < total; i += 1) if (!visited.has(i)) free.push(i);
      if (free.length === 0) break;
      next = free[pick(rand, free.length)];
    }
    sequence.push(next);
    visited.add(next);
    current = next;
  }

  return sequence;
}

function buildDecoyFlashes(
  rand: () => number,
  total: number,
  taken: ReadonlySet<number>,
  wanted: number,
  windowMs: number,
): DecoyFlash[] {
  const pool: number[] = [];
  for (let i = 0; i < total; i += 1) if (!taken.has(i)) pool.push(i);

  const count = Math.min(Math.max(wanted, 0), pool.length);
  const flashes: DecoyFlash[] = [];

  for (let i = 0; i < count; i += 1) {
    const slot = pick(rand, pool.length);
    const index = pool[slot];
    pool.splice(slot, 1);

    const durationMs = 220 + rand() * 200;
    const at = INTRO_MS * 0.5 + rand() * Math.max(1, windowMs - INTRO_MS * 0.5 - durationMs);
    flashes.push({ index, at, durationMs });
  }

  return flashes;
}

function buildPlan(raw: HotwireConfig): HotwirePlan {

  const config: Partial<HotwireConfig> = raw ?? {};

  const rows = clampInt(config.rows, 3, 6, 4);
  const columns = clampInt(config.columns, 3, 6, 4);
  const total = rows * columns;
  const seed = clampInt(config.seed, 0, 0xffffffff, 1);
  const rand = mulberry32(seed);

  const sequence = buildSequence(rand, rows, columns, clampInt(config.sequenceLength, 2, total, 5));
  const taken = new Set<number>(sequence);

  const flowSpeed = clampNum(config.flowSpeed, 0.35, 3, 1);
  const stepMs = BASE_STEP_MS / flowSpeed;
  const previewMs = INTRO_MS + Math.max(0, sequence.length - 1) * stepMs + TAIL_MS;

  const decoyFlashes = buildDecoyFlashes(
    rand,
    total,
    taken,
    clampInt(config.decoys, 0, Math.max(0, total - sequence.length), 0),
    previewMs,
  );

  const nodes = buildNodes(rows, columns);
  const labelIndex = new Map<string, number>();
  for (const node of nodes) labelIndex.set(node.label, node.index);

  const reportCap = clampInt(config.mistakesAllowed, 0, 99, 3);

  return {
    rows,
    columns,
    total,
    nodes,
    sequence,
    labelIndex,
    decoyFlashes,
    timeLimitMs: clampInt(config.timeLimitMs, 2000, 600000, 20000),
    lives: Math.max(1, reportCap),
    reportCap,
    introMs: INTRO_MS,
    stepMs,
    previewMs,
  };
}

interface GameRuntime {
  phase: HotwirePhase;

  startedAt: number;
  phaseAt: number;
  revealCount: number;
  flowT: number;
  previewProgress: number;
  activeDecoys: readonly number[];
  latched: number;
  latchedSet: Set<number>;
  mistakes: number;
  timeLeftMs: number;
  wrongIndex: number | null;
  wrongUntil: number;
  sparkKey: number;
  done: boolean;
  won: boolean;
  durationMs: number;
  reportAt: number;
  reported: boolean;
}

function createRuntime(plan: HotwirePlan, now: number): GameRuntime {
  return {
    phase: 'preview',
    startedAt: now,
    phaseAt: now,
    revealCount: 0,
    flowT: 0,
    previewProgress: 0,
    activeDecoys: NO_DECOYS,
    latched: 0,
    latchedSet: new Set<number>(),
    mistakes: 0,
    timeLeftMs: plan.timeLimitMs,
    wrongIndex: null,
    wrongUntil: 0,
    sparkKey: 0,
    done: false,
    won: false,
    durationMs: 0,
    reportAt: 0,
    reported: false,
  };
}

function endRun(game: GameRuntime, won: boolean, now: number): void {
  if (game.done) return;
  game.done = true;
  game.won = won;
  game.phase = won ? 'won' : 'lost';
  game.durationMs = Math.max(0, Math.round(now - game.startedAt));
  game.reportAt = now + (won ? WIN_HOLD_MS : LOSE_HOLD_MS);
}

function advance(game: GameRuntime, plan: HotwirePlan, now: number, dt: number): void {
  if (game.wrongIndex !== null && now >= game.wrongUntil) game.wrongIndex = null;

  if (game.phase === 'preview') {
    const elapsed = now - game.phaseAt;
    const afterIntro = elapsed - plan.introMs;

    if (afterIntro < 0) {
      game.revealCount = 0;
      game.flowT = 0;
    } else {
      const raw = afterIntro / plan.stepMs;
      const reveal = 1 + Math.floor(raw);
      game.revealCount = Math.min(plan.sequence.length, reveal);
      game.flowT = reveal >= plan.sequence.length ? 1 : raw - Math.floor(raw);
    }

    game.previewProgress = clamp01(elapsed / plan.previewMs);

    let active: number[] | null = null;
    for (const flash of plan.decoyFlashes) {
      if (elapsed >= flash.at && elapsed < flash.at + flash.durationMs) {
        if (active === null) active = [];
        active.push(flash.index);
      }
    }
    game.activeDecoys = active ?? NO_DECOYS;

    if (elapsed >= plan.previewMs) {
      game.phase = 'input';
      game.phaseAt = now;

      game.startedAt = now;
      game.revealCount = 0;
      game.flowT = 0;
      game.previewProgress = 1;
      game.activeDecoys = NO_DECOYS;
      game.timeLeftMs = plan.timeLimitMs;
    }
    return;
  }

  if (game.phase === 'input') {
    game.timeLeftMs -= dt;
    if (game.timeLeftMs <= 0) {
      game.timeLeftMs = 0;
      endRun(game, false, now);
    }
  }
}

interface Snapshot {
  phase: HotwirePhase;
  revealCount: number;
  flowT: number;
  previewProgress: number;
  activeDecoys: readonly number[];
  latched: number;
  mistakes: number;
  timeLeftMs: number;
  wrongIndex: number | null;
  sparkKey: number;
}

function snapshotOf(game: GameRuntime): Snapshot {
  return {
    phase: game.phase,
    revealCount: game.revealCount,

    flowT: Math.round(game.flowT * 1000) / 1000,
    previewProgress: Math.round(game.previewProgress * 200) / 200,
    activeDecoys: game.activeDecoys,
    latched: game.latched,
    mistakes: game.mistakes,
    timeLeftMs: Math.max(0, Math.round(game.timeLeftMs / 50) * 50),
    wrongIndex: game.wrongIndex,
    sparkKey: game.sparkKey,
  };
}

function sameIndices(a: readonly number[], b: readonly number[]): boolean {
  if (a === b) return true;
  if (a.length !== b.length) return false;
  for (let i = 0; i < a.length; i += 1) if (a[i] !== b[i]) return false;
  return true;
}

function snapshotsEqual(a: Snapshot, b: Snapshot): boolean {
  return (
    a.phase === b.phase &&
    a.revealCount === b.revealCount &&
    a.flowT === b.flowT &&
    a.previewProgress === b.previewProgress &&
    a.latched === b.latched &&
    a.mistakes === b.mistakes &&
    a.timeLeftMs === b.timeLeftMs &&
    a.wrongIndex === b.wrongIndex &&
    a.sparkKey === b.sparkKey &&
    sameIndices(a.activeDecoys, b.activeDecoys)
  );
}

export function useHotwire(config: HotwireConfig, options: UseHotwireOptions): UseHotwireResult {
  const plan = useMemo(
    () => buildPlan(config),

    // eslint-disable-next-line react-hooks/exhaustive-deps
    [
      config?.seed,
      config?.rows,
      config?.columns,
      config?.sequenceLength,
      config?.decoys,
      config?.flowSpeed,
      config?.timeLimitMs,
      config?.mistakesAllowed,
    ],
  );

  const gameRef = useRef<GameRuntime | null>(null);
  const mountedRef = useRef(false);
  const onFinishRef = useRef(options.onFinish);
  onFinishRef.current = options.onFinish;

  const [snapshot, setSnapshot] = useState<Snapshot>(() => snapshotOf(createRuntime(plan, 0)));

  const publish = useCallback((game: GameRuntime) => {
    if (!mountedRef.current) return;
    setSnapshot((prev) => {
      const next = snapshotOf(game);
      return snapshotsEqual(prev, next) ? prev : next;
    });
  }, []);

  useEffect(() => {
    mountedRef.current = true;

    const start = performance.now();
    const game = createRuntime(plan, start);
    gameRef.current = game;
    publish(game);

    let last = start;
    let raf = 0;

    const tick = (now: number): void => {
      const dt = Math.min(Math.max(now - last, 0), MAX_FRAME_MS);
      last = now;

      advance(game, plan, now, dt);
      publish(game);

      if (game.done && now >= game.reportAt) {
        if (!game.reported) {
          game.reported = true;

          if (mountedRef.current) {
            onFinishRef.current(
              {
                durationMs: game.durationMs,
                mistakes: Math.min(game.mistakes, plan.reportCap),
                progress: clamp01(game.latched / Math.max(1, plan.sequence.length)),
              },
              game.won,
            );
          }
        }
        return;
      }

      raf = requestAnimationFrame(tick);
    };

    raf = requestAnimationFrame(tick);

    return () => {
      mountedRef.current = false;
      cancelAnimationFrame(raf);
    };
  }, [plan, publish]);

  const press = useCallback(
    (index: number) => {
      const game = gameRef.current;
      if (!game || game.done || game.phase !== 'input') return;
      if (!Number.isInteger(index) || index < 0 || index >= plan.total) return;

      if (game.latchedSet.has(index)) return;

      const now = performance.now();

      if (index === plan.sequence[game.latched]) {
        game.latchedSet.add(index);
        game.latched += 1;
        game.wrongIndex = null;
        if (game.latched >= plan.sequence.length) endRun(game, true, now);
      } else {
        game.mistakes += 1;
        game.wrongIndex = index;
        game.wrongUntil = now + WRONG_FLASH_MS;
        game.sparkKey += 1;
        if (game.mistakes >= plan.lives) endRun(game, false, now);
      }

      publish(game);
    },
    [plan, publish],
  );

  useEffect(() => {
    const held = new Set<string>();

    const onKeyDown = (event: KeyboardEvent): void => {
      if (event.repeat || event.ctrlKey || event.altKey || event.metaKey) return;
      if (event.key.length !== 1) return;

      const key = event.key.toUpperCase();
      if (held.has(key)) return;
      held.add(key);

      const index = plan.labelIndex.get(key);
      if (index === undefined) return;

      event.preventDefault();
      press(index);
    };

    const onKeyUp = (event: KeyboardEvent): void => {
      if (event.key.length === 1) held.delete(event.key.toUpperCase());
    };

    const onBlur = (): void => held.clear();

    window.addEventListener('keydown', onKeyDown);
    window.addEventListener('keyup', onKeyUp);
    window.addEventListener('blur', onBlur);

    return () => {
      window.removeEventListener('keydown', onKeyDown);
      window.removeEventListener('keyup', onKeyUp);
      window.removeEventListener('blur', onBlur);
    };
  }, [plan, press]);

  const nodeStates = useMemo<NodeVisualState[]>(() => {
    const states: NodeVisualState[] = new Array<NodeVisualState>(plan.total).fill('idle');

    if (snapshot.phase === 'preview') {
      for (const index of snapshot.activeDecoys) states[index] = 'decoy';
      for (let i = 0; i < snapshot.revealCount; i += 1) states[plan.sequence[i]] = 'previewing';
    } else {
      for (let i = 0; i < snapshot.latched; i += 1) states[plan.sequence[i]] = 'latched';
    }

    if (snapshot.wrongIndex !== null) states[snapshot.wrongIndex] = 'wrong';

    return states;
  }, [plan, snapshot.phase, snapshot.revealCount, snapshot.latched, snapshot.wrongIndex, snapshot.activeDecoys]);

  return {
    rows: plan.rows,
    columns: plan.columns,
    nodes: plan.nodes,
    sequence: plan.sequence,
    sequenceLength: plan.sequence.length,
    nodeStates,
    phase: snapshot.phase,
    latched: snapshot.latched,
    mistakes: snapshot.mistakes,
    lives: plan.lives,
    timeLeftMs: snapshot.timeLeftMs,
    timeLimitMs: plan.timeLimitMs,
    timeFraction: clamp01(snapshot.timeLeftMs / plan.timeLimitMs),
    previewProgress: snapshot.previewProgress,
    revealCount: snapshot.revealCount,
    flowT: snapshot.flowT,
    wrongIndex: snapshot.wrongIndex,
    sparkKey: snapshot.sparkKey,
    progress: clamp01(snapshot.latched / Math.max(1, plan.sequence.length)),
    acceptsInput: snapshot.phase === 'input',
    press,
  };
}
