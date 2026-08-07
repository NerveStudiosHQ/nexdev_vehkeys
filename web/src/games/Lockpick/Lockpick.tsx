import type { ReactElement } from 'react';
import { Frame } from '@/components/Frame';
import type { GameProps, LockpickConfig } from '@/types';
import { useLockpick } from './useLockpick';
import { Dial } from './Dial';

export default function Lockpick({
  config,
  ui,
  onFinish,
  onCancel,
}: GameProps<LockpickConfig>): ReactElement {
  const game = useLockpick(config, onFinish);

  const tone = game.status === 'won' ? 'win' : game.status === 'lost' ? 'fail' : 'live';

  void onCancel; // ESC is wired at the app level.

  return (
    <Frame
      timeFraction={game.timeFraction}
      mistakes={game.mistakes}
      mistakesAllowed={game.mistakesAllowed}
      tone={tone}
      showTimer={ui.showTimer}
      showMistakes={ui.showMistakes}
    >
      <Dial
        pointerDeg={game.pointerDeg}
        arcCenterDeg={game.arcCenterDeg}
        arcWidthDeg={game.arcWidthDeg}
        graceDeg={game.graceDeg}
        armed={game.armed}
        letter={game.letter}
        wrong={game.wrong}
        pinsSet={game.pinsSet}
        pins={game.pins}
        status={game.status}
      />
    </Frame>
  );
}
