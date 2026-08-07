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

  sweetSpotDeg: number;

  rotationSpeed: number;

  seed: number;

  jitter: boolean;
}

export interface HotwireConfig {

  rows: number;

  columns: number;

  sequenceLength: number;

  timeLimitMs: number;

  mistakesAllowed: number;

  flowSpeed: number;

  seed: number;

  decoys: number;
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

export interface UiTheme {
  accent: string;
  accentSecondary: string;
  danger: string;
  success: string;
}

export interface UiOptions {
  showTimer: boolean;
  showMistakes: boolean;
  allowEscToCancel: boolean;

  blurBackground: boolean;
  soundEnabled: boolean;

  soundVolume: number;
  theme?: Partial<UiTheme>;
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

export type GamePhase = 'idle' | 'playing' | 'success' | 'fail';

export type TimerVariant = 'ring' | 'bar';

export interface GameShellProps {

  kind: GameKind;
  title: string;
  subtitle?: string;

  phase: GamePhase;

  timeRemainingMs: number;

  timeLimitMs: number;
  mistakes: number;
  mistakesAllowed: number;

  progress: number;

  progressLabel?: string;

  statusLabel?: string;

  progressTitle?: string;
  mistakesTitle?: string;
  timeTitle?: string;

  escToCancelLabel?: string;
  timerVariant?: TimerVariant;
  showTimer?: boolean;
  showMistakes?: boolean;

  allowCancel?: boolean;
  cancelLabel?: string;
  onCancel: () => void;

  footer?: ReactNode;

  children: ReactNode;
  className?: string;
}
