import type { ReactElement } from 'react';
import { Progress } from '@/components/ui/progress';
import { cn } from '@/lib/utils';
import type { FrameProps } from '@/types';

/**
 * The entire chrome around a minigame: a thin time bar and one dot per life.
 * No title, no labels, no buttons — the game itself is the UI.
 */
export function Frame({
  timeFraction,
  mistakes,
  mistakesAllowed,
  tone,
  showTimer = true,
  showMistakes = true,
  children,
}: FrameProps): ReactElement {
  const color = tone === 'fail' ? 'bg-destructive' : 'bg-primary';
  const left = Math.max(0, mistakesAllowed - mistakes);

  return (
    <div className="nvk-in pointer-events-auto flex w-44 flex-col items-center gap-2.5">
      {children}

      {showTimer ? (
        <Progress
          value={Math.max(0, Math.min(1, timeFraction)) * 100}
          className="h-1 rounded-full bg-secondary"
          indicatorClassName={cn('rounded-full duration-200 ease-out', color)}
        />
      ) : null}

      {showMistakes && mistakesAllowed > 0 ? (
        <div className="flex gap-1.5">
          {Array.from({ length: mistakesAllowed }, (_unused, i) => (
            <span
              key={i}
              className={cn(
                'size-1.5 rounded-full duration-300 ease-out',
                i < left ? 'bg-muted-foreground' : 'bg-destructive scale-90',
              )}
              style={{ transitionProperty: 'background-color, transform' }}
            />
          ))}
        </div>
      ) : null}
    </div>
  );
}

export default Frame;
