import type { ReactNode } from 'react';

export interface NuiMessage<TData = unknown> {
  action: string;
  data: TData;
}

export type CloseReason = 'cancel' | 'timeout' | 'done';

export type GameKind = 'lockpick' | 'hotwire';

export interface LockpickConfig {
  pins: number;
  timeLimitMs: number;
  mistakesAllowed: number;

  /** Width of the hit arc, in degrees. Smaller = harder. */
  sweetSpotDeg: number;

  /** Needle speed multiplier. Higher = harder. */
  rotationSpeed: number;

  /** Server-issued, so the arc placement matches server-side expectations. */
  seed: number;
}

export interface HotwireConfig {
  /** How many key prompts must be pressed, in order. */
  steps: number;
  timeLimitMs: number;
  mistakesAllowed: number;
  seed: number;
}

export type GameConfig = LockpickConfig | HotwireConfig;

export interface GameStats {
  durationMs: number;
  mistakes: number;
  progress: number;
}

export interface GameResult {
  token: string;
  success: boolean;
  stats: GameStats;
}

export interface LocaleStrings {
  readonly [key: string]: string | undefined;
}

export interface UiOptions {
  showTimer: boolean;
  showMistakes: boolean;
  allowEscToCancel: boolean;

  /** Config.UI.accentColor — hex or an `H S% L%` triplet. */
  accent?: string;
}

export interface NuiOpenData {
  game: GameKind;
  token: string;
  config: GameConfig;
  locale?: LocaleStrings;
  ui?: Partial<UiOptions>;
}

export interface NuiCloseData {
  reason: CloseReason;
}

export type NuiFinishBody = GameResult;

export interface NuiCancelBody {
  token: string;
}

export interface GameProps<TConfig extends GameConfig> {
  config: TConfig;
  locale: LocaleStrings;
  ui: UiOptions;
  onFinish: (stats: GameStats, success: boolean) => void;
  onCancel: () => void;
}

export type Tone = 'live' | 'win' | 'fail';

export interface FrameProps {
  /** Remaining time, 0..1. */
  timeFraction: number;
  mistakes: number;
  mistakesAllowed: number;
  tone: Tone;
  showTimer?: boolean;
  showMistakes?: boolean;
  children: ReactNode;
}
