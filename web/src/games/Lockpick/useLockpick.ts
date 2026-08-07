import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import type { GameStats, LockpickConfig } from '@/types';
import { clamp, isWithinArc, mulberry32, normalizeDeg } from '@/lib/utils';

const BASE_DEG_PER_SEC = 58;

const ARC_SHRINK_TOTAL = 0.28;
const SPEED_GAIN_TOTAL = 0.35;

const MIN_ARC_DEG = 4;
const MIN_ARC_FRACTION = 0.6;

const LOCKOUT_MS = 420;

const INPUT_COOLDOWN_MS = 90;

const FLIP_MIN_TRAVEL_DEG = 150;
const FLIP_MAX_TRAVEL_DEG = 330;

const LEAD_MIN_DEG = 40;
const LEAD_MAX_DEG = 200;

const LEAD_MAX_JITTER_DEG = 150;

const FINISH_DELAY_MS = 500;

const MAX_FRAME_DT_MS = 100;

export type LockpickStatus = 'running' | 'won' | 'lost';
export type LockpickFeedback = 'none' | 'hit' | 'miss';
export type SpinDirection = 1 | -1;

export interface LockpickSnapshot {
  status: LockpickStatus;

  pointerDeg: number;

  sweetCenterDeg: number;

  sweetWidthDeg: number;
  direction: SpinDirection;
  pins: number;
  pinsSet: number;
  mistakes: number;

  mistakesAllowed: number;

  lives: number;
  timeLeftMs: number;
  timeLimitMs: number;

  timeFraction: number;
  lockedOut: boolean;
  feedback: LockpickFeedback;

  feedbackSeq: number;
}

export interface LockpickApi extends LockpickSnapshot {

  attempt: () => void;
}

export type LockpickFinishHandler = (stats: GameStats, success: boolean) => void;

interface SafeConfig {
  pins: number;
  timeLimitMs: number;

  mistakesAllowed: number;

  lives: number;
  sweetSpotDeg: number;
  rotationSpeed: number;
  seed: number;
  jitter: boolean;
}

interface Simulation {
  rnd: () => number;
  status: LockpickStatus;
  pointerDeg: number;
  direction: SpinDirection;
  sweetCenterDeg: number;
  sweetWidthDeg: number;
  pinsSet: number;
  mistakes: number;

  elapsedMs: number;
  lockoutUntilMs: number;

  travelSinceFlipDeg: number;
  nextFlipTravelDeg: number;
  feedback: LockpickFeedback;
  feedbackUntilMs: number;
  feedbackSeq: number;

  lastInputAt: number;
}

const clampInt = (value: number, min: number, max: number, fallback: number = min): number =>
  Math.round(clamp(Number.isFinite(value) ? value : fallback, min, max));

const rampProgress = (cfg: SafeConfig, pinIndex: number): number =>
  cfg.pins > 1 ? clamp(pinIndex / (cfg.pins - 1), 0, 1) : 0;

const arcForPin = (cfg: SafeConfig, pinIndex: number): number => {
  const floor = Math.max(MIN_ARC_DEG, cfg.sweetSpotDeg * MIN_ARC_FRACTION);
  const ramped = cfg.sweetSpotDeg * (1 - ARC_SHRINK_TOTAL * rampProgress(cfg, pinIndex));
  return Math.max(floor, ramped);
};

const speedForPin = (cfg: SafeConfig, pinIndex: number): number =>
  cfg.rotationSpeed * BASE_DEG_PER_SEC * (1 + SPEED_GAIN_TOTAL * rampProgress(cfg, pinIndex));

const placeSweetSpot = (
  cfg: SafeConfig,
  rnd: () => number,
  pointerDeg: number,
  direction: SpinDirection,
  width: number,
): number => {
  const leadMax = cfg.jitter ? LEAD_MAX_JITTER_DEG : LEAD_MAX_DEG;
  const lead = LEAD_MIN_DEG + width / 2 + rnd() * (leadMax - LEAD_MIN_DEG);
  return normalizeDeg(pointerDeg + direction * lead);
};

const nextFlipTravel = (rnd: () => number): number =>
  FLIP_MIN_TRAVEL_DEG + rnd() * (FLIP_MAX_TRAVEL_DEG - FLIP_MIN_TRAVEL_DEG);

const relocateSweetSpot = (sim: Simulation, cfg: SafeConfig, fromDeg: number): void => {
  sim.sweetCenterDeg = placeSweetSpot(cfg, sim.rnd, fromDeg, sim.direction, sim.sweetWidthDeg);
  sim.travelSinceFlipDeg = 0;
  sim.nextFlipTravelDeg = nextFlipTravel(sim.rnd);
};

const createSimulation = (cfg: SafeConfig): Simulation => {
  const rnd = mulberry32(cfg.seed);
  const direction: SpinDirection = rnd() < 0.5 ? -1 : 1;
  const pointerDeg = rnd() * 360;
  const sweetWidthDeg = arcForPin(cfg, 0);
  return {
    rnd,
    status: 'running',
    pointerDeg,
    direction,
    sweetWidthDeg,
    sweetCenterDeg: placeSweetSpot(cfg, rnd, pointerDeg, direction, sweetWidthDeg),
    pinsSet: 0,
    mistakes: 0,
    elapsedMs: 0,
    lockoutUntilMs: 0,
    travelSinceFlipDeg: 0,
    nextFlipTravelDeg: nextFlipTravel(rnd),
    feedback: 'none',
    feedbackUntilMs: 0,
    feedbackSeq: 0,
    lastInputAt: 0,
  };
};

const buildSnapshot = (sim: Simulation, cfg: SafeConfig): LockpickSnapshot => {
  const timeLeftMs = Math.max(0, cfg.timeLimitMs - sim.elapsedMs);
  return {
    status: sim.status,
    pointerDeg: sim.pointerDeg,
    sweetCenterDeg: sim.sweetCenterDeg,
    sweetWidthDeg: sim.sweetWidthDeg,
    direction: sim.direction,
    pins: cfg.pins,
    pinsSet: sim.pinsSet,
    mistakes: sim.mistakes,
    mistakesAllowed: cfg.mistakesAllowed,
    lives: cfg.lives,
    timeLeftMs,
    timeLimitMs: cfg.timeLimitMs,
    timeFraction: cfg.timeLimitMs > 0 ? timeLeftMs / cfg.timeLimitMs : 0,
    lockedOut: sim.status === 'running' && sim.elapsedMs < sim.lockoutUntilMs,
    feedback: sim.feedback,
    feedbackSeq: sim.feedbackSeq,
  };
};

export function useLockpick(
  config: LockpickConfig,
  onFinish: LockpickFinishHandler,
): LockpickApi {

  const cfg = useMemo<SafeConfig>(
    () => {
      const mistakesAllowed = clampInt(config.mistakesAllowed, 0, 20, 3);
      return {
        pins: clampInt(config.pins, 1, 12),
        timeLimitMs: clampInt(config.timeLimitMs, 1000, 600000),
        mistakesAllowed,
        lives: Math.max(1, mistakesAllowed),
        sweetSpotDeg: clamp(Number.isFinite(config.sweetSpotDeg) ? config.sweetSpotDeg : 16, 4, 90),
        rotationSpeed: clamp(
          Number.isFinite(config.rotationSpeed) ? config.rotationSpeed : 1,
          0.1,
          6,
        ),
        seed: Math.abs(Math.floor(Number.isFinite(config.seed) ? config.seed : 1)) >>> 0,
        jitter: Boolean(config.jitter),
      };
    },
    [
      config.pins,
      config.timeLimitMs,
      config.mistakesAllowed,
      config.sweetSpotDeg,
      config.rotationSpeed,
      config.seed,
      config.jitter,
    ],
  );

  const simRef = useRef<Simulation | null>(null);
  if (simRef.current === null) simRef.current = createSimulation(cfg);
  const initialSim = simRef.current;

  const [snapshot, setSnapshot] = useState<LockpickSnapshot>(() =>
    buildSnapshot(initialSim, cfg),
  );

  const rafRef = useRef(0);
  const lastFrameAtRef = useRef(0);
  const startedAtRef = useRef(0);
  const finishTimerRef = useRef(0);
  const finishedRef = useRef(false);
  const mountedRef = useRef(false);
  const heldKeysRef = useRef<Set<string>>(new Set());

  const onFinishRef = useRef<LockpickFinishHandler>(onFinish);
  onFinishRef.current = onFinish;

  const publish = useCallback(() => {
    if (!mountedRef.current) return;
    const sim = simRef.current;
    if (sim === null) return;
    setSnapshot(buildSnapshot(sim, cfg));
  }, [cfg]);

  const finish = useCallback(
    (success: boolean) => {
      const sim = simRef.current;
      if (sim === null || finishedRef.current || sim.status !== 'running') return;
      finishedRef.current = true;
      sim.status = success ? 'won' : 'lost';

      if (rafRef.current !== 0) {
        cancelAnimationFrame(rafRef.current);
        rafRef.current = 0;
      }

      const stats: GameStats = {
        durationMs: Math.max(0, Math.round(performance.now() - startedAtRef.current)),

        mistakes: Math.min(sim.mistakes, cfg.mistakesAllowed),
        progress: cfg.pins > 0 ? clamp(sim.pinsSet / cfg.pins, 0, 1) : 0,
      };

      publish();

      finishTimerRef.current = window.setTimeout(() => {
        finishTimerRef.current = 0;
        if (!mountedRef.current) return;
        onFinishRef.current(stats, success);
      }, FINISH_DELAY_MS);
    },
    [cfg, publish],
  );

  const attempt = useCallback(() => {
    const sim = simRef.current;
    if (sim === null || sim.status !== 'running') return;

    const now = performance.now();
    if (now - sim.lastInputAt < INPUT_COOLDOWN_MS) return;
    sim.lastInputAt = now;

    if (sim.elapsedMs < sim.lockoutUntilMs) return;

    const sinceFrameMs = clamp(now - lastFrameAtRef.current, 0, MAX_FRAME_DT_MS);
    const liveDeg = normalizeDeg(
      sim.pointerDeg + sim.direction * speedForPin(cfg, sim.pinsSet) * (sinceFrameMs / 1000),
    );
    sim.pointerDeg = liveDeg;

    const hit = isWithinArc(liveDeg, sim.sweetCenterDeg, sim.sweetWidthDeg);
    sim.feedbackSeq += 1;
    sim.feedbackUntilMs = sim.elapsedMs + LOCKOUT_MS;

    if (hit) {
      sim.pinsSet += 1;
      sim.feedback = 'hit';
      if (sim.pinsSet >= cfg.pins) {
        finish(true);
        return;
      }

      sim.sweetWidthDeg = arcForPin(cfg, sim.pinsSet);
      relocateSweetSpot(sim, cfg, liveDeg);
    } else {
      sim.mistakes += 1;
      sim.feedback = 'miss';
      sim.lockoutUntilMs = sim.elapsedMs + LOCKOUT_MS;
      relocateSweetSpot(sim, cfg, liveDeg);

      if (sim.mistakes >= cfg.lives) {
        finish(false);
        return;
      }
    }

    publish();
  }, [cfg, finish, publish]);

  useEffect(() => {
    mountedRef.current = true;
    finishedRef.current = false;
    heldKeysRef.current.clear();

    const sim = createSimulation(cfg);
    simRef.current = sim;
    startedAtRef.current = performance.now();
    lastFrameAtRef.current = 0;
    setSnapshot(buildSnapshot(sim, cfg));

    const step = (dtMs: number): void => {
      if (sim.status !== 'running') return;

      sim.elapsedMs += dtMs;

      if (sim.elapsedMs >= cfg.timeLimitMs) {
        sim.elapsedMs = cfg.timeLimitMs;
        finish(false);
        return;
      }

      const stepDeg = speedForPin(cfg, sim.pinsSet) * (dtMs / 1000);
      sim.travelSinceFlipDeg += stepDeg;

      if (cfg.jitter && sim.travelSinceFlipDeg >= sim.nextFlipTravelDeg) {
        sim.direction = sim.direction === 1 ? -1 : 1;
        sim.travelSinceFlipDeg = 0;
        sim.nextFlipTravelDeg = nextFlipTravel(sim.rnd);
      }

      sim.pointerDeg = normalizeDeg(sim.pointerDeg + sim.direction * stepDeg);

      if (sim.feedback !== 'none' && sim.elapsedMs >= sim.feedbackUntilMs) {
        sim.feedback = 'none';
      }
    };

    const loop = (now: number): void => {
      const last = lastFrameAtRef.current;
      lastFrameAtRef.current = now;

      const dt = last === 0 ? 0 : clamp(now - last, 0, MAX_FRAME_DT_MS);

      step(dt);
      publish();

      rafRef.current = sim.status === 'running' ? requestAnimationFrame(loop) : 0;
    };

    rafRef.current = requestAnimationFrame(loop);

    const onKeyDown = (event: KeyboardEvent): void => {
      if (event.repeat) return;
      const code = event.code;
      if (code !== 'Space' && code !== 'Enter' && code !== 'NumpadEnter') return;

      if (heldKeysRef.current.has(code)) return;
      heldKeysRef.current.add(code);
      event.preventDefault();
      attempt();
    };

    const onKeyUp = (event: KeyboardEvent): void => {
      heldKeysRef.current.delete(event.code);
    };

    const onMouseDown = (event: MouseEvent): void => {
      if (event.button !== 0) return;

      const target = event.target;
      if (target instanceof Element && target.closest('button, a, [role="button"]')) return;
      attempt();
    };

    const onBlur = (): void => {
      heldKeysRef.current.clear();
    };

    window.addEventListener('keydown', onKeyDown);
    window.addEventListener('keyup', onKeyUp);
    window.addEventListener('mousedown', onMouseDown);
    window.addEventListener('blur', onBlur);

    return () => {
      mountedRef.current = false;
      if (rafRef.current !== 0) {
        cancelAnimationFrame(rafRef.current);
        rafRef.current = 0;
      }
      if (finishTimerRef.current !== 0) {
        clearTimeout(finishTimerRef.current);
        finishTimerRef.current = 0;
      }
      window.removeEventListener('keydown', onKeyDown);
      window.removeEventListener('keyup', onKeyUp);
      window.removeEventListener('mousedown', onMouseDown);
      window.removeEventListener('blur', onBlur);
      heldKeysRef.current.clear();
    };
  }, [cfg, attempt, finish, publish]);

  return { ...snapshot, attempt };
}
