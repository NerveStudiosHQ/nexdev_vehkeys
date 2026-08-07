import type { ReactElement } from 'react';
import { Frame } from '@/components/Frame';
import { Button } from '@/components/ui/button';
import { cn } from '@/lib/utils';
import type { GameProps, HotwireConfig } from '@/types';
import { useHotwire } from './useHotwire';

export default function Hotwire({
  config,
  ui,
  onFinish,
  onCancel,
}: GameProps<HotwireConfig>): ReactElement {
  const game = useHotwire(config, onFinish);

  const tone = game.phase === 'won' ? 'win' : game.phase === 'lost' ? 'fail' : 'live';
  const live = game.phase === 'running';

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
      <div className="relative w-full">
        <div className="flex w-full gap-1.5">
          {game.keys.map((key, i) => {
            const hit = i < game.hits;
            const under = live && i === game.current;
            const missed = !hit && (i < game.current || (!live && tone === 'fail'));

            return (
              <Button
                key={i}
                size="key"
                variant={
                  hit ? 'default' : under && game.wrong ? 'destructive' : missed ? 'ghost' : 'outline'
                }
                disabled={!live}
                onClick={() => game.press(key)}
                aria-label={`Key ${key}${hit ? ' hit' : under ? ' under cursor' : ''}`}
                className={cn(
                  'aspect-square flex-1',
                  under && !game.wrong && !hit && 'scale-110 border-primary text-primary',
                  missed && 'scale-95 text-muted-foreground opacity-40',
                )}
              >
                {key}
              </Button>
            );
          })}
        </div>

        {/* The cursor: press a key while this line is crossing it. */}
        {live ? (
          <span
            aria-hidden="true"
            className={cn(
              'pointer-events-none absolute -top-1.5 bottom-[-0.375rem] w-0.5 rounded-full opacity-90',
              'duration-200 ease-out',
              game.wrong ? 'bg-destructive' : 'bg-primary',
            )}
            style={{
              left: `${game.cursor * 100}%`,
              transitionProperty: 'background-color',
            }}
          />
        ) : null}
      </div>
    </Frame>
  );
}
