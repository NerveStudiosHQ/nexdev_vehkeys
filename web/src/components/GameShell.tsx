import * as React from 'react';
import { AnimatePresence, motion, useAnimationControls } from 'framer-motion';
import { KeyRound, TriangleAlert, X, Zap } from 'lucide-react';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { Progress } from '@/components/ui/progress';
import { cn, clamp, formatSeconds } from '@/lib/utils';
import type { GameShellProps } from '@/types';

const RING_RADIUS = 19;
const RING_CIRCUMFERENCE = 2 * Math.PI * RING_RADIUS;

const URGENT_AT = 0.28;

export function GameShell({
  kind,
  title,
  subtitle,
  phase,
  timeRemainingMs,
  timeLimitMs,
  mistakes,
  mistakesAllowed,
  progress,
  progressLabel,
  statusLabel,
  progressTitle = 'Progress',
  mistakesTitle = 'Mistakes',
  timeTitle = 'Time',
  timerVariant = 'ring',
  showTimer = true,
  showMistakes = true,
  allowCancel = true,
  cancelLabel = 'Cancel',
  escToCancelLabel = 'ESC to abort',
  onCancel,
  footer,
  children,
  className,
}: GameShellProps): React.JSX.Element {
  const shake = useAnimationControls();
  const previousMistakes = React.useRef(mistakes);

  const timeFraction = timeLimitMs > 0 ? clamp(timeRemainingMs / timeLimitMs, 0, 1) : 0;
  const urgent = phase === 'playing' && timeFraction <= URGENT_AT;
  const settled = phase === 'success' || phase === 'fail';

  React.useEffect(() => {
    if (mistakes > previousMistakes.current) {
      void shake.start({
        x: [0, -7, 7, -4, 4, -2, 0],
        transition: { duration: 0.34, ease: 'easeInOut' },
      });
    }
    previousMistakes.current = mistakes;
  }, [mistakes, shake]);

  const KindIcon = kind === 'lockpick' ? KeyRound : Zap;
  const pips = Math.max(0, Math.trunc(mistakesAllowed));
  const usedPips = clamp(Math.trunc(mistakes), 0, pips);
  const progressPercent = clamp(progress, 0, 1) * 100;

  return (
    <motion.div
      className="pointer-events-auto"
      initial={{ opacity: 0, scale: 0.92, y: 28 }}
      animate={{ opacity: 1, scale: 1, y: 0 }}
      exit={{ opacity: 0, scale: 0.94, y: 14, transition: { duration: 0.18, ease: 'easeIn' } }}
      transition={{ type: 'spring', stiffness: 340, damping: 30, mass: 0.9 }}
    >
      <motion.section
        animate={shake}
        className={cn(
          'nex-panel relative w-[min(44rem,86vw)] overflow-hidden',
          'transition-[box-shadow,border-color] duration-300 ease-snap',
          phase === 'success' && 'nex-glow-success',
          phase === 'fail' && 'nex-glow-danger',
          className,
        )}
      >
        {}
        <header className="flex items-start gap-4 p-5">
          <div
            className={cn(
              'nex-raised grid size-11 shrink-0 place-items-center rounded-md',
              'text-neon',
              phase === 'fail' && 'text-destructive',
              phase === 'success' && 'text-success',
            )}
          >
            <KindIcon className="size-5" strokeWidth={1.75} aria-hidden="true" />
          </div>

          <div className="min-w-0 flex-1">
            <div className="flex items-center gap-2">
              <h1 className="truncate text-lg font-semibold leading-tight tracking-tight">
                {title}
              </h1>
              <StatusChip phase={phase} />
            </div>
            {subtitle ? (
              <p className="mt-1 truncate text-sm leading-snug text-muted-foreground">{subtitle}</p>
            ) : null}
          </div>

          {showTimer && timerVariant === 'ring' ? (
            <TimerRing
              fraction={timeFraction}
              remainingMs={timeRemainingMs}
              urgent={urgent}
              title={timeTitle}
            />
          ) : null}

          {allowCancel ? (
            <Button
              variant="ghost"
              size="icon-sm"
              onClick={onCancel}
              aria-label={cancelLabel}
              title={cancelLabel}
              className="shrink-0 hover:text-destructive"
            >
              <X aria-hidden="true" />
            </Button>
          ) : null}
        </header>

        {showTimer && timerVariant === 'bar' ? (
          <div className="px-5 pb-4">
            <TimerBar
              fraction={timeFraction}
              remainingMs={timeRemainingMs}
              urgent={urgent}
              title={timeTitle}
            />
          </div>
        ) : null}

        <div className="nex-hairline" />

        {}
        <div className="p-5">{children}</div>

        {}
        <div className="nex-hairline" />
        <footer className="flex flex-col gap-3 p-5">
          <div className="flex items-center gap-4">
            <div className="min-w-0 flex-1">
              <div className="mb-1.5 flex items-baseline justify-between gap-3">
                <span className="nex-label">{progressTitle}</span>
                {progressLabel ? (
                  <span className="nex-tabular text-xs text-muted-foreground">{progressLabel}</span>
                ) : null}
              </div>
              <Progress
                value={progressPercent}
                indicatorClassName={cn(
                  phase === 'success' &&
                    'bg-success shadow-[0_0_0.75rem_0_hsl(var(--success)/0.6)]',
                  phase === 'fail' &&
                    'bg-destructive shadow-[0_0_0.75rem_0_hsl(var(--destructive)/0.6)]',
                )}
              />
            </div>

            {showMistakes && pips > 0 ? (
              <MistakePips total={pips} used={usedPips} title={mistakesTitle} />
            ) : null}
          </div>

          <div className="flex min-h-5 items-center justify-between gap-3">
            <AnimatePresence mode="wait" initial={false}>
              {statusLabel ? (
                <motion.p
                  key={statusLabel}
                  initial={{ opacity: 0, y: 4 }}
                  animate={{ opacity: 1, y: 0 }}
                  exit={{ opacity: 0, y: -4 }}
                  transition={{ duration: 0.16 }}
                  className={cn(
                    'truncate text-xs leading-none',
                    phase === 'fail' ? 'text-destructive' : 'text-muted-foreground',
                  )}
                >
                  {statusLabel}
                </motion.p>
              ) : (
                <span key="__spacer" />
              )}
            </AnimatePresence>

            {allowCancel ? (
              <button
                type="button"
                onClick={onCancel}

                aria-label={cancelLabel}
                className="flex shrink-0 items-center gap-1.5 text-xs leading-none text-muted-foreground transition-colors duration-150 hover:text-destructive"
              >
                <span className="truncate">{escToCancelLabel}</span>
              </button>
            ) : null}
          </div>

          {footer}
        </footer>

        {}
        <AnimatePresence>
          {settled ? (
            <motion.div
              key={phase}
              aria-hidden="true"
              className="pointer-events-none absolute inset-0 z-10"
              initial={{ opacity: 0 }}
              animate={{ opacity: [0, 1, 0.45, 0.85, 0] }}
              exit={{ opacity: 0 }}
              transition={{
                duration: phase === 'fail' ? 0.62 : 0.5,
                times: [0, 0.16, 0.42, 0.66, 1],
                ease: 'easeOut',
              }}
              style={{
                backgroundImage:
                  phase === 'success'
                    ? 'radial-gradient(ellipse 90% 70% at 50% 50%, hsl(var(--success) / 0.34) 0%, hsl(var(--success) / 0) 72%)'
                    : 'radial-gradient(ellipse 90% 70% at 50% 50%, hsl(var(--destructive) / 0.36) 0%, hsl(var(--destructive) / 0) 72%)',
              }}
            />
          ) : null}
        </AnimatePresence>
      </motion.section>
    </motion.div>
  );
}

function StatusChip({ phase }: { phase: GameShellProps['phase'] }): React.JSX.Element | null {
  if (phase === 'success') {
    return (
      <Badge variant="success" className="shrink-0">
        Open
      </Badge>
    );
  }
  if (phase === 'fail') {
    return (
      <Badge variant="destructive" className="shrink-0">
        <TriangleAlert aria-hidden="true" />
        Failed
      </Badge>
    );
  }
  if (phase === 'playing') {
    return (
      <Badge variant="neon" className="shrink-0 animate-pulse-neon">
        Live
      </Badge>
    );
  }
  return null;
}

interface TimerProps {
  fraction: number;
  remainingMs: number;
  urgent: boolean;

  title: string;
}

function TimerRing({ fraction, remainingMs, urgent, title }: TimerProps): React.JSX.Element {
  return (
    <div className="relative size-11 shrink-0" role="timer" aria-label={title}>
      <svg viewBox="0 0 44 44" className="size-11 -rotate-90">
        <circle
          cx="22"
          cy="22"
          r={RING_RADIUS}
          fill="none"
          stroke="hsl(var(--rim) / 0.09)"
          strokeWidth="3"
        />
        <circle
          cx="22"
          cy="22"
          r={RING_RADIUS}
          fill="none"
          stroke={urgent ? 'hsl(var(--destructive))' : 'hsl(var(--accent-neon))'}
          strokeWidth="3"
          strokeLinecap="round"
          strokeDasharray={RING_CIRCUMFERENCE}
          strokeDashoffset={RING_CIRCUMFERENCE * (1 - fraction)}
          style={{
            transition: 'stroke-dashoffset 120ms linear, stroke 200ms ease',
            filter: urgent
              ? 'drop-shadow(0 0 0.25rem hsl(var(--destructive) / 0.85))'
              : 'drop-shadow(0 0 0.25rem hsl(var(--accent-neon) / 0.7))',
          }}
        />
      </svg>
      <span
        className={cn(
          'nex-tabular absolute inset-0 grid place-items-center text-[0.6875rem] font-semibold',
          urgent ? 'text-destructive' : 'text-foreground',
        )}
      >
        {formatSeconds(remainingMs, 0)}
      </span>
    </div>
  );
}

function TimerBar({ fraction, remainingMs, urgent, title }: TimerProps): React.JSX.Element {
  return (
    <div role="timer" aria-label={title}>
      <div className="mb-1.5 flex items-baseline justify-between">
        <span className="nex-label">{title}</span>
        <span
          className={cn(
            'nex-tabular text-xs font-semibold',
            urgent ? 'text-destructive' : 'text-foreground',
          )}
        >
          {formatSeconds(remainingMs, 1)}s
        </span>
      </div>
      <Progress
        value={fraction * 100}
        indicatorClassName={cn(
          'transition-none',
          urgent && 'bg-destructive shadow-[0_0_0.75rem_0_hsl(var(--destructive)/0.65)]',
        )}
      />
    </div>
  );
}

function MistakePips({
  total,
  used,
  title,
}: {
  total: number;
  used: number;
  title: string;
}): React.JSX.Element {
  return (
    <div
      className="flex shrink-0 flex-col items-end gap-1.5"
      aria-label={`${used} / ${total} ${title}`}
    >
      <span className="nex-label">{title}</span>
      <div className="flex items-center gap-1">
        {Array.from({ length: total }, (_unused, index) => {
          const spent = index < used;
          return (
            <motion.span
              key={index}
              animate={spent ? { scale: [1, 1.35, 1] } : { scale: 1 }}
              transition={{ duration: 0.25, ease: 'easeOut' }}
              className={cn(
                'block h-1.5 w-4 rounded-full',
                spent
                  ? 'bg-destructive shadow-[0_0_0.5rem_0_hsl(var(--destructive)/0.7)]'
                  : 'bg-rim/[0.12]',
              )}
            />
          );
        })}
      </div>
    </div>
  );
}

export default GameShell;
