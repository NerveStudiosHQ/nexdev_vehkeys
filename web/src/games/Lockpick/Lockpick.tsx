import type { ReactElement } from 'react';
import { GameShell } from '@/components/GameShell';
import { cn, t } from '@/lib/utils';
import type { GameProps, LockpickConfig } from '@/types';
import { useLockpick } from './useLockpick';
import { Tumbler } from './Tumbler';

export default function Lockpick({
  config,
  locale,
  ui,
  onFinish,
  onCancel,
}: GameProps<LockpickConfig>): ReactElement {
  const game = useLockpick(config, onFinish);

  const {
    status,
    pins,
    pinsSet,
    mistakes,
    lives,
    timeLeftMs,
    timeLimitMs,
    timeFraction,
    lockedOut,
    feedback,
  } = game;

  const phase = status === 'won' ? 'success' : status === 'lost' ? 'fail' : 'playing';

  const statusLabel =
    status === 'won'
      ? t(locale, 'ui_success', 'Success')
      : status === 'lost'
        ? t(locale, 'ui_failed', 'Failed')
        : lockedOut
          ? t(locale, 'ui_lockpick_jammed', 'Pick slipped — reset the tension')
          : undefined;

  return (
    <GameShell
      kind="lockpick"
      title={t(locale, 'ui_lockpick_title', 'Lockpick')}
      subtitle={t(locale, 'ui_lockpick_subtitle', 'Set every pin before the tension slips')}
      phase={phase}
      timeRemainingMs={timeLeftMs}
      timeLimitMs={timeLimitMs}
      mistakes={mistakes}

      mistakesAllowed={lives}
      progress={pins > 0 ? pinsSet / pins : 0}
      progressLabel={`${pinsSet} / ${pins} ${t(locale, 'ui_pins', 'Pins').toLowerCase()}`}
      statusLabel={statusLabel}
      progressTitle={t(locale, 'ui_progress', 'Progress')}
      mistakesTitle={t(locale, 'ui_mistakes', 'Mistakes')}
      timeTitle={t(locale, 'ui_time', 'Time')}
      showTimer={ui.showTimer}
      showMistakes={ui.showMistakes}
      allowCancel={ui.allowEscToCancel}
      cancelLabel={t(locale, 'ui_cancel', 'Cancel')}
      escToCancelLabel={t(locale, 'ui_esc_to_cancel', 'ESC to abort')}
      onCancel={onCancel}
      footer={
        <div className="flex items-center justify-center gap-2 text-xs leading-none text-muted-foreground">
          <span className="nex-key">SPACE</span>
          <span className="nex-key">LMB</span>
          <span className="truncate">
            {t(locale, 'ui_lockpick_hint', 'Press SPACE when the pointer crosses the lit arc')}
          </span>
        </div>
      }
    >
      <div className="flex flex-col items-center gap-6">
        <Tumbler
          pointerDeg={game.pointerDeg}
          sweetCenterDeg={game.sweetCenterDeg}
          sweetWidthDeg={game.sweetWidthDeg}
          direction={game.direction}
          pins={pins}
          pinsSet={pinsSet}
          timeFraction={timeFraction}
          status={status}
          feedback={feedback}
          feedbackSeq={game.feedbackSeq}
          lockedOut={lockedOut}
        />

        {}
        <div className="flex flex-col items-center gap-2">
          <span className="nex-label">{t(locale, 'ui_pins', 'Pins')}</span>
          <div className="flex items-end justify-center gap-1.5">
            {Array.from({ length: pins }, (_unused, index) => (
              <PinBar
                key={index}
                isSet={index < pinsSet}
                isNext={index === pinsSet && status === 'running'}
              />
            ))}
          </div>
        </div>
      </div>
    </GameShell>
  );
}

function PinBar({ isSet, isNext }: { isSet: boolean; isNext: boolean }): ReactElement {
  return (
    <span
      className={cn(
        'block w-2 rounded-full border transition-[height,background-color,border-color] duration-200 ease-out',
        isSet
          ? 'h-6 border-primary bg-primary shadow-[0_0_0.75rem_0_hsl(var(--primary)/0.55)]'
          : isNext
            ? 'h-5 border-primary/70 bg-primary/20'
            : 'h-4 border-white/10 bg-white/[0.06]',
      )}
    />
  );
}
