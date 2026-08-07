import * as React from 'react';
import * as ProgressPrimitive from '@radix-ui/react-progress';
import { cn } from '@/lib/utils';

export interface ProgressProps
  extends React.ComponentPropsWithoutRef<typeof ProgressPrimitive.Root> {

  indicatorClassName?: string;
}

const Progress = React.forwardRef<
  React.ElementRef<typeof ProgressPrimitive.Root>,
  ProgressProps
>(({ className, value, max = 100, indicatorClassName, ...props }, ref) => {
  const safeMax = max > 0 ? max : 100;
  const percent = Math.min(100, Math.max(0, ((value ?? 0) / safeMax) * 100));

  return (
    <ProgressPrimitive.Root
      ref={ref}
      value={value}
      max={safeMax}
      className={cn(
        'relative h-1.5 w-full overflow-hidden rounded-full',
        'border border-rim/[0.06] bg-background/70 shadow-well',
        className,
      )}
      {...props}
    >
      <ProgressPrimitive.Indicator
        className={cn(
          'h-full w-full flex-1 rounded-full bg-primary',
          'shadow-[0_0_0.75rem_0_hsl(var(--accent-neon)/0.55)]',
          'transition-transform duration-200 ease-snap',
          indicatorClassName,
        )}
        style={{ transform: `translate3d(-${100 - percent}%, 0, 0)` }}
      />
    </ProgressPrimitive.Root>
  );
});
Progress.displayName = ProgressPrimitive.Root.displayName;

export { Progress };
