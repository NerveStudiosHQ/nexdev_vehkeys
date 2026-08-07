import * as React from 'react';
import { cva, type VariantProps } from 'class-variance-authority';
import { cn } from '@/lib/utils';

const badgeVariants = cva(
  [
    'inline-flex items-center gap-1 rounded-sm border px-2 py-0.5',
    'text-[0.6875rem] font-semibold uppercase tracking-[0.1em] leading-none',
    'transition-colors duration-150 ease-snap',
    '[&_svg]:pointer-events-none [&_svg]:size-3',
  ].join(' '),
  {
    variants: {
      variant: {
        default: 'border-transparent bg-primary/15 text-neon',
        secondary: 'border-border/70 bg-secondary/70 text-secondary-foreground',
        destructive: 'border-destructive/40 bg-destructive/15 text-destructive',
        success: 'border-success/40 bg-success/15 text-success',
        warning: 'border-warning/40 bg-warning/15 text-warning',
        outline: 'border-border/70 text-muted-foreground',

        neon: 'border-neon/45 bg-neon/10 text-neon shadow-[0_0_1rem_-0.375rem_hsl(var(--accent-neon)/0.8)]',
      },
    },
    defaultVariants: {
      variant: 'default',
    },
  },
);

export interface BadgeProps
  extends React.HTMLAttributes<HTMLDivElement>,
    VariantProps<typeof badgeVariants> {}

function Badge({ className, variant, ...props }: BadgeProps): React.JSX.Element {
  return <div className={cn(badgeVariants({ variant }), className)} {...props} />;
}

export { Badge, badgeVariants };
