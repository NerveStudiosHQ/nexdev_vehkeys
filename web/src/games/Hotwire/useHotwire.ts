import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { clamp, mulberry32 } from '@/lib/utils';
import type { GameStats, HotwireConfig } from '@/types';

/** Keys the prompts are drawn from. */
const KEY_POOL = ['W', 'A', 'S', 'D'] as const;

/** How long a wrong key stays flashed. */
const WRONG_FLASH_MS = 260;

/** How long the settled game stays up before the result is reported. */
const FINISH_DELAY_MS = 500;

export type HotwirePhase = 'running' | 'won' | 'lost';

export interface HotwireState {
  keys: readonly string[];
  /** Cursor position across the row, 0..1. */
  cursor: number;
  /** Index the cursor is currently over. */
  current: number;
  /** How many keys have been hit — tiles resolve left to right. */
  hits: number;
  wrong: boolean;
  mistakes: number;
  mistakesAllowed: number;
  timeLeftMs: number;
  timeFraction: number;
  phase: HotwirePhase;
}

interface Plan {
  keys: readonly string[];
  sweepMs: number;
  mistakesAllowed: number;
}

interface Sim {
  phase: HotwirePhase;
  elapsedMs: number;
  hits: number;
  mistakes: number;
  wrongUntilMs: number;
}

const int = (value: number, min: number, max: number, fallback: number): number =>
  Math.round(clamp(Number.isFinite(value) ? value : fallback, min, max));

export function useHotwire(
  config: HotwireConfig,
  onFinish: (stats: GameStats, success: boolean) => void,
): HotwireState & { press: (key: string) => void } {
  const plan = useMemo<Plan>(() => {
    const seed = Math.abs(Math.floor(Number.isFinite(config.seed) ? config.seed : 1)) >>> 0;
    const rnd = mulberry32(seed);
    const steps = int(config.steps, 2, 10, 5);

    return {
      keys: Array.from(
        { length: steps },
        () => KEY_POOL[Math.min(KEY_POOL.length - 1, Math.floor(rnd() * KEY_POOL.length))],
      ),
      // The sweep is the clock: the cursor takes the whole limit to cross.
      sweepMs: int(config.timeLimitMs, 1000, 600000, 4500),
      mistakesAllowed: int(config.mistakesAllowed, 1, 20, 3),
    };
  }, [config.steps, config.seed, config.timeLimitMs, config.mistakesAllowed]);

  const steps = plan.keys.length;

  const simRef = useRef<Sim | null>(null);
  const [state, setState] = useState<HotwireState>(() => ({
    keys: plan.keys,
    cursor: 0,
    current: 0,
    hits: 0,
    wrong: false,
    mistakes: 0,
    mistakesAllowed: plan.mistakesAllowed,
    timeLeftMs: plan.sweepMs,
    timeFraction: 1,
    phase: 'running',
  }));

  const onFinishRef = useRef(onFinish);
  onFinishRef.current = onFinish;

  const publish = useCallback(
    (sim: Sim) => {
      const cursor = clamp(sim.elapsedMs / plan.sweepMs, 0, 1);
      const left = Math.max(0, plan.sweepMs - sim.elapsedMs);
      setState({
        keys: plan.keys,
        cursor,
        current: Math.min(steps - 1, Math.floor(cursor * steps)),
        hits: sim.hits,
        wrong: sim.elapsedMs < sim.wrongUntilMs,
        mistakes: sim.mistakes,
        mistakesAllowed: plan.mistakesAllowed,
        timeLeftMs: left,
        timeFraction: left / plan.sweepMs,
        phase: sim.phase,
      });
    },
    [plan, steps],
  );

  const pressRef = useRef<(key: string) => void>(() => undefined);

  useEffect(() => {
    const sim: Sim = {
      phase: 'running',
      elapsedMs: 0,
      hits: 0,
      mistakes: 0,
      wrongUntilMs: 0,
    };
    simRef.current = sim;
    publish(sim);

    const startedAt = performance.now();
    let last = startedAt;
    let raf = 0;
    let finishTimer = 0;
    let reported = false;

    const report = (): void => {
      if (reported) return;
      reported = true;
      const stats: GameStats = {
        durationMs: Math.max(0, Math.round(performance.now() - startedAt)),
        mistakes: Math.min(sim.mistakes, plan.mistakesAllowed),
        progress: clamp(sim.hits / steps, 0, 1),
      };
      const success = sim.phase === 'won';
      finishTimer = window.setTimeout(() => onFinishRef.current(stats, success), FINISH_DELAY_MS);
    };

    const loop = (now: number): void => {
      const dt = Math.min(now - last, 100);
      last = now;

      const before = Math.min(steps - 1, Math.floor((sim.elapsedMs / plan.sweepMs) * steps));
      sim.elapsedMs += dt;
      const cursor = sim.elapsedMs / plan.sweepMs;

      if (cursor >= 1) {
        sim.elapsedMs = plan.sweepMs;
        // The sweep is over: every key had to land for this to be a win.
        if (sim.hits >= steps) {
          sim.phase = 'won';
        } else {
          // The last key ran out of track. Only this branch can catch it, since
          // `after` below is clamped to the final index and never advances past it.
          sim.mistakes += 1;
          sim.phase = 'lost';
        }
      } else {
        const after = Math.min(steps - 1, Math.floor(cursor * steps));
        // The cursor left a key that was never hit.
        if (after > before && sim.hits <= before) {
          sim.mistakes += 1;
          sim.phase = 'lost';
        }
      }

      publish(sim);

      if (sim.phase === 'running') raf = requestAnimationFrame(loop);
      else report();
    };

    raf = requestAnimationFrame(loop);

    pressRef.current = (key: string): void => {
      if (sim.phase !== 'running') return;

      const cursor = clamp(sim.elapsedMs / plan.sweepMs, 0, 1);
      const index = Math.min(steps - 1, Math.floor(cursor * steps));

      // Already cleared this one — ignore extra taps rather than punish them.
      if (sim.hits > index) return;

      if (key === plan.keys[index]) {
        sim.hits += 1;
        if (sim.hits >= steps) {
          sim.phase = 'won';
          publish(sim);
          report();
          return;
        }
      } else {
        sim.mistakes += 1;
        sim.wrongUntilMs = sim.elapsedMs + WRONG_FLASH_MS;
        if (sim.mistakes >= plan.mistakesAllowed) {
          sim.phase = 'lost';
          publish(sim);
          report();
          return;
        }
      }

      publish(sim);
    };

    const onKeyDown = (event: KeyboardEvent): void => {
      if (event.repeat || event.ctrlKey || event.altKey || event.metaKey) return;
      const key = event.key.toUpperCase();
      if (!KEY_POOL.includes(key as (typeof KEY_POOL)[number])) return;
      event.preventDefault();
      pressRef.current(key);
    };

    window.addEventListener('keydown', onKeyDown);

    return () => {
      cancelAnimationFrame(raf);
      if (finishTimer) clearTimeout(finishTimer);
      window.removeEventListener('keydown', onKeyDown);
    };
  }, [plan, steps, publish]);

  const press = useCallback((key: string) => pressRef.current(key), []);

  return { ...state, press };
}
