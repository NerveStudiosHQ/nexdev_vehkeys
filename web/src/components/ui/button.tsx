import * as React from 'react';
import { Slot } from '@radix-ui/react-slot';
import { cva, type VariantProps } from 'class-variance-authority';
import { cn } from '@/lib/utils';

const buttonVariants = cva(
  [
    'inline-flex items-center justify-center gap-2 whitespace-nowrap',
    'rounded-md text-sm font-medium leading-none',
    'transition-[color,background-color,border-color,box-shadow,transform] duration-150 ease-snap',
    'ring-offset-background focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2',
    'disabled:pointer-events-none disabled:opacity-45',
    'active:translate-y-px',
    '[&_svg]:pointer-events-none [&_svg]:shrink-0',
  ].join(' '),
  {
    variants: {
      variant: {
        default:
          'bg-primary text-primary-foreground shadow-neon hover:bg-primary/90 hover:shadow-[0_0_0_0.0625rem_hsl(var(--accent-neon)/0.7),0_0_1.75rem_-0.25rem_hsl(var(--accent-neon)/0.75)]',
        destructive:
          'bg-destructive text-destructive-foreground hover:bg-destructive/90 shadow-[0_0_1.25rem_-0.5rem_hsl(var(--destructive)/0.9)]',
        outline:
          'nex-raised border border-border/70 text-foreground hover:border-neon/50 hover:text-neon',
        secondary: 'bg-secondary text-secondary-foreground hover:bg-secondary/80 shadow-inset-hi',
        ghost: 'text-muted-foreground hover:bg-secondary/60 hover:text-foreground',
        link: 'text-neon underline-offset-4 hover:underline',

        neon: 'nex-raised border border-neon/35 text-neon hover:border-neon/70 hover:shadow-neon',
      },
      size: {
        default: 'h-9 px-4 py-2 [&_svg]:size-4',
        sm: 'h-8 rounded-sm px-3 text-xs [&_svg]:size-3.5',
        lg: 'h-11 rounded-lg px-6 text-base [&_svg]:size-5',
        icon: 'h-9 w-9 [&_svg]:size-4',
        'icon-sm': 'h-7 w-7 rounded-sm [&_svg]:size-3.5',
      },
    },
    defaultVariants: {
      variant: 'default',
      size: 'default',
    },
  },
);

export interface ButtonProps
  extends React.ButtonHTMLAttributes<HTMLButtonElement>,
    VariantProps<typeof buttonVariants> {

  asChild?: boolean;
}

const Button = React.forwardRef<HTMLButtonElement, ButtonProps>(
  ({ className, variant, size, asChild = false, type, ...props }, ref) => {
    const Comp = asChild ? Slot : 'button';
    return (
      <Comp
        ref={ref}
        className={cn(buttonVariants({ variant, size }), className)}

        {...(asChild ? {} : { type: type ?? 'button' })}
        {...props}
      />
    );
  },
);
Button.displayName = 'Button';

export { Button, buttonVariants };
