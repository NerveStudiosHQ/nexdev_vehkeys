import type { ReactElement } from 'react';
import { GameShell } from '@/components/GameShell';
import { t } from '@/lib/utils';
import type { GameProps, HotwireConfig } from '@/types';
import WireBoard from './WireBoard';
import { useHotwire } from './useHotwire';

export default function Hotwire({
  config,
  locale,
  ui,
  onFinish,
  onCancel,
}: GameProps<HotwireConfig>): ReactElement {

  const game = useHotwire(config, { onFinish });

  const { phase } = game;
  const shellPhase = phase === 'won' ? 'success' : phase === 'lost' ? 'fail' : 'playing';

  const statusLabel =
    phase === 'won'
      ? t(locale, 'ui_success', 'Success')
      : phase === 'lost'
        ? t(locale, 'ui_failed', 'Failed')
        : phase === 'preview'
          ? t(locale, 'ui_hotwire_hint_preview', 'Trace the current — memorise the wire path')
          : undefined;

  return (
    <GameShell
      kind="hotwire"
      title={t(locale, 'ui_hotwire_title', 'Hotwire')}
      subtitle={t(locale, 'ui_hotwire_subtitle', 'Repeat the ignition sequence')}
      phase={shellPhase}
      timerVariant="bar"
      timeRemainingMs={game.timeLeftMs}
      timeLimitMs={game.timeLimitMs}
      mistakes={game.mistakes}
      mistakesAllowed={game.lives}
      progress={game.progress}
      progressLabel={`${game.latched} / ${game.sequenceLength} ${t(locale, 'ui_sequence', 'Sequence').toLowerCase()}`}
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
          <span className="nex-key">LMB</span>
          <span className="nex-key">1-9</span>
          <span className="truncate">
            {t(locale, 'ui_hotwire_hint', 'Click the nodes, or press the key shown on each one')}
          </span>
        </div>
      }
    >
      <style dangerouslySetInnerHTML={{ __html: PANEL_CSS }} />

      <div className={`hwp-root hwp-${phase}`}>
        <div className="hwp-board">
          <WireBoard
            rows={game.rows}
            columns={game.columns}
            nodes={game.nodes}
            nodeStates={game.nodeStates}
            sequence={game.sequence}
            phase={game.phase}
            revealCount={game.revealCount}
            flowT={game.flowT}
            latched={game.latched}
            wrongIndex={game.wrongIndex}
            sparkKey={game.sparkKey}
            onPress={game.press}
          />
        </div>
      </div>
    </GameShell>
  );
}

const PANEL_CSS = `
.hwp-root{
  --hwp-accent:#3ee7ff;
  --hwp-accent-2:#5cff9d;
  --hwp-danger:#ff4767;
  display:flex;
  flex-direction:column;
  gap:.85rem;
  width:100%;
  min-width:0;
  font-variant-numeric:tabular-nums;
}

.hwp-board{
  padding:.4rem .2rem .1rem;
  border-radius:.9rem;
  background:
    radial-gradient(85% 70% at 50% 0%, rgba(62,231,255,.07), rgba(62,231,255,0) 70%),
    linear-gradient(180deg, rgba(255,255,255,.025), rgba(255,255,255,0));
  box-shadow:inset 0 1px 0 rgba(255,255,255,.05);
  transition:box-shadow .25s ease;
}
.hwp-won .hwp-board{ box-shadow:inset 0 0 0 1px rgba(92,255,157,.35), 0 0 1.6rem rgba(92,255,157,.18) }
.hwp-lost .hwp-board{ box-shadow:inset 0 0 0 1px rgba(255,71,103,.35), 0 0 1.6rem rgba(255,71,103,.16) }
`;
