import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import type { GameStats, LockpickConfig } from '@/types';
import { clamp, mulberry32, normalizeDeg } from '@/lib/utils';

/** Keys a pin can ask for. */
const KEY_POOL = ['W', 'A', 'S', 'D'] as const;

/** Needle speed at rotationSpeed = 1. */
const DEG_PER_SEC = 90;

/** Where the needle is parked at the start of every pin. */
const START_DEG = 0;

/** Keeps the arc off the needle's starting position so there is always travel. */
const ARC_MIN_DEG = 55;
const ARC_MAX_DEG = 305;

/**
 * Late presses still land for this long after the needle leaves the arc, and
 * the pin is only blown once the needle clears it. Expressed in milliseconds
 * rather than degrees so the allowance feels identical at every speed.
 */
const GRACE_MS = 140;

/** How long a wrong press stays flashed. */
const WRONG_FLASH_MS = 260;

/** How long the settled dial stays up before the result is reported. */
const FINISH_DELAY_MS = 500;

export type LockpickStatus = 'running' | 'won' | 'lost';

export interface LockpickState {
  status: LockpickStatus;
  pointerDeg: number;
  arcCenterDeg: number;
  arcWidthDeg: number;
  /** Late-press allowance trailing the arc, in degrees at the current speed. */
  graceDeg: number;
  /** True while the pointer is inside the arc or its grace tail — press now. */
  armed: boolean;
  /** The key this pin wants. Changes every time a pin is set. */
  letter: string;
  wrong: boolean;
  pins: number;
  pinsSet: number;
  mistakes: number;
  mistakesAllowed: number;
  timeLeftMs: number;
  timeFraction: number;
}

interface Config {
  pins: number;
  timeLimitMs: number;
  mistakesAllowed: number;
  arcWidthDeg: number;
  degPerSec: number;
  graceDeg: number;
  seed: number;
}

interface Sim {
  rnd: () => number;
  status: LockpickStatus;
  /** Degrees swept since this pin started. The needle parks at START_DEG. */
  travelDeg: number;
  arcCenterDeg: number;
  letter: string;
  pinsSet: number;
  mistakes: number;
  elapsedMs: number;
  wrongUntilMs: number;
}

const int = (value: number, min: number, max: number, fallback: number): number =>
  Math.round(clamp(Number.isFinite(value) ? value : fallback, min, max));

const num = (value: number, min: number, max: number, fallback: number): number =>
  clamp(Number.isFinite(value) ? value : fallback, min, max);

const placeArc = (rnd: () => number): number =>
  ARC_MIN_DEG + rnd() * (ARC_MAX_DEG - ARC_MIN_DEG);

const pickLetter = (rnd: () => number): string =>
  KEY_POOL[Math.min(KEY_POOL.length - 1, Math.floor(rnd() * KEY_POOL.length))];

export function useLockpick(
  config: LockpickConfig,
  onFinish: (stats: GameStats, success: boolean) => void,
): LockpickState & { attempt: (key: string) => void } {
  const cfg = useMemo<Config>(() => {
    const degPerSec = num(config.rotationSpeed, 0.1, 6, 1) * DEG_PER_SEC;
    return {
      pins: int(config.pins, 1, 12, 5),
      timeLimitMs: int(config.timeLimitMs, 1000, 600000, 25000),
      mistakesAllowed: int(config.mistakesAllowed, 1, 20, 3),
      arcWidthDeg: num(config.sweetSpotDeg, 4, 90, 18),
      degPerSec,
      graceDeg: (degPerSec * GRACE_MS) / 1000,
      seed: Math.abs(Math.floor(Number.isFinite(config.seed) ? config.seed : 1)) >>> 0,
    };
  }, [
    config.pins,
    config.timeLimitMs,
    config.mistakesAllowed,
    config.sweetSpotDeg,
    config.rotationSpeed,
    config.seed,
  ]);

  const [state, setState] = useState<LockpickState>(() => ({
    status: 'running',
    pointerDeg: START_DEG,
    arcCenterDeg: 180,
    arcWidthDeg: cfg.arcWidthDeg,
    graceDeg: cfg.graceDeg,
    armed: false,
    letter: 'W',
    wrong: false,
    pins: cfg.pins,
    pinsSet: 0,
    mistakes: 0,
    mistakesAllowed: cfg.mistakesAllowed,
    timeLeftMs: cfg.timeLimitMs,
    timeFraction: 1,
  }));

  const onFinishRef = useRef(onFinish);
  onFinishRef.current = onFinish;

  const publish = useCallback(
    (sim: Sim) => {
      const timeLeftMs = Math.max(0, cfg.timeLimitMs - sim.elapsedMs);
      const opens = sim.arcCenterDeg - cfg.arcWidthDeg / 2;
      const closes = sim.arcCenterDeg + cfg.arcWidthDeg / 2 + cfg.graceDeg;
      setState({
        status: sim.status,
        pointerDeg: normalizeDeg(START_DEG + sim.travelDeg),
        arcCenterDeg: sim.arcCenterDeg,
        arcWidthDeg: cfg.arcWidthDeg,
        graceDeg: cfg.graceDeg,
        armed: sim.status === 'running' && sim.travelDeg >= opens && sim.travelDeg <= closes,
        letter: sim.letter,
        wrong: sim.elapsedMs < sim.wrongUntilMs,
        pins: cfg.pins,
        pinsSet: sim.pinsSet,
        mistakes: sim.mistakes,
        mistakesAllowed: cfg.mistakesAllowed,
        timeLeftMs,
        timeFraction: cfg.timeLimitMs > 0 ? timeLeftMs / cfg.timeLimitMs : 0,
      });
    },
    [cfg],
  );

  const attemptRef = useRef<(key: string) => void>(() => undefined);

  useEffect(() => {
    const rnd = mulberry32(cfg.seed);
    const sim: Sim = {
      rnd,
      status: 'running',
      travelDeg: 0,
      arcCenterDeg: placeArc(rnd),
      letter: pickLetter(rnd),
      pinsSet: 0,
      mistakes: 0,
      elapsedMs: 0,
      wrongUntilMs: 0,
    };
    publish(sim);

    const startedAt = performance.now();
    let last = startedAt;
    let raf = 0;
    let finishTimer = 0;
    let reported = false;

    // Travel is measured from the pin's start, so these never wrap past 360.
    const openAt = (s: Sim): number => s.arcCenterDeg - cfg.arcWidthDeg / 2;
    const closeAt = (s: Sim): number => s.arcCenterDeg + cfg.arcWidthDeg / 2 + cfg.graceDeg;

    const report = (): void => {
      if (reported) return;
      reported = true;
      const stats: GameStats = {
        durationMs: Math.max(0, Math.round(performance.now() - startedAt)),
        mistakes: Math.min(sim.mistakes, cfg.mistakesAllowed),
        progress: clamp(sim.pinsSet / cfg.pins, 0, 1),
      };
      const success = sim.status === 'won';
      finishTimer = window.setTimeout(() => onFinishRef.current(stats, success), FINISH_DELAY_MS);
    };

    const loop = (now: number): void => {
      const dt = Math.min(now - last, 100);
      last = now;

      sim.elapsedMs += dt;
      if (sim.elapsedMs >= cfg.timeLimitMs) {
        sim.elapsedMs = cfg.timeLimitMs;
        sim.status = 'lost';
      } else {
        sim.travelDeg += cfg.degPerSec * (dt / 1000);

        // The needle cleared the arc and its grace tail without a hit.
        if (sim.travelDeg > closeAt(sim)) {
          sim.mistakes += 1;
          sim.status = 'lost';
        }
      }

      publish(sim);

      if (sim.status === 'running') raf = requestAnimationFrame(loop);
      else report();
    };

    raf = requestAnimationFrame(loop);

    attemptRef.current = (key: string): void => {
      if (sim.status !== 'running') return;

      const inWindow = sim.travelDeg >= openAt(sim) && sim.travelDeg <= closeAt(sim);

      if (inWindow && key === sim.letter) {
        sim.pinsSet += 1;
        if (sim.pinsSet >= cfg.pins) {
          sim.status = 'won';
          publish(sim);
          report();
          return;
        }
        // Fresh pin: needle back to the start, new spot, new key.
        sim.travelDeg = 0;
        sim.arcCenterDeg = placeArc(sim.rnd);
        sim.letter = pickLetter(sim.rnd);
        publish(sim);
        return;
      }

      // Wrong key, or the right key too early.
      sim.mistakes += 1;
      sim.wrongUntilMs = sim.elapsedMs + WRONG_FLASH_MS;
      if (sim.mistakes >= cfg.mistakesAllowed) {
        sim.status = 'lost';
        publish(sim);
        report();
        return;
      }

      publish(sim);
    };

    const onKeyDown = (event: KeyboardEvent): void => {
      if (event.repeat || event.ctrlKey || event.altKey || event.metaKey) return;
      const key = event.key.toUpperCase();
      if (!KEY_POOL.includes(key as (typeof KEY_POOL)[number])) return;
      event.preventDefault();
      attemptRef.current(key);
    };

    window.addEventListener('keydown', onKeyDown);

    return () => {
      cancelAnimationFrame(raf);
      if (finishTimer) clearTimeout(finishTimer);
      window.removeEventListener('keydown', onKeyDown);
    };
  }, [cfg, publish]);

  const attempt = useCallback((key: string) => attemptRef.current(key), []);

  return { ...state, attempt };
}
