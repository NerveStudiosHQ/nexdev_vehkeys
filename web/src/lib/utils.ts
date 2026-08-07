import { clsx, type ClassValue } from 'clsx';
import { twMerge } from 'tailwind-merge';
import type { LocaleStrings } from '@/types';

export function cn(...inputs: ClassValue[]): string {
  return twMerge(clsx(inputs));
}

export function clamp(value: number, min: number, max: number): number {
  if (Number.isNaN(value)) return min;
  return value < min ? min : value > max ? max : value;
}

export function lerp(a: number, b: number, t: number): number {
  return a + (b - a) * t;
}

export function ratio(value: number, min: number, max: number): number {
  if (max === min) return 0;
  return clamp((value - min) / (max - min), 0, 1);
}

export function normalizeDeg(deg: number): number {
  return ((deg % 360) + 360) % 360;
}

export function angleDelta(from: number, to: number): number {
  let delta = normalizeDeg(to) - normalizeDeg(from);
  if (delta > 180) delta -= 360;
  if (delta <= -180) delta += 360;
  return delta;
}

export function isWithinArc(deg: number, centerDeg: number, widthDeg: number): boolean {
  return Math.abs(angleDelta(centerDeg, deg)) <= widthDeg / 2;
}

export function formatSeconds(ms: number, decimals = 1): string {
  return (Math.max(0, ms) / 1000).toFixed(decimals);
}

export function mulberry32(seed: number): () => number {
  let state = seed >>> 0;
  return function next(): number {
    state = (state + 0x6d2b79f5) >>> 0;
    let x = state;
    x = Math.imul(x ^ (x >>> 15), x | 1);
    x ^= x + Math.imul(x ^ (x >>> 7), x | 61);
    return ((x ^ (x >>> 14)) >>> 0) / 4294967296;
  };
}

export function randInt(rng: () => number, min: number, max: number): number {
  return min + Math.floor(rng() * (max - min + 1));
}

export function shuffle<T>(items: readonly T[], rng: () => number): T[] {
  const out = items.slice();
  for (let i = out.length - 1; i > 0; i -= 1) {
    const j = Math.floor(rng() * (i + 1));
    const a = out[i] as T;
    const b = out[j] as T;
    out[i] = b;
    out[j] = a;
  }
  return out;
}

export function t(
  locale: LocaleStrings | undefined,
  key: string,
  fallback: string,
  vars?: Record<string, string | number>,
): string {
  const raw = locale?.[key];
  const template = typeof raw === 'string' && raw.length > 0 ? raw : fallback;
  if (!vars) return template;
  return template.replace(/%\{(\w+)\}/g, (match, name: string) => {
    const value = vars[name];
    return value === undefined ? match : String(value);
  });
}
