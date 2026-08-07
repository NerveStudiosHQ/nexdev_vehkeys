/**
 * Tailwind v3 ONLY. v4 emits oklch()/@property which Chromium 103 cannot parse,
 * so the whole UI would render unstyled inside FiveM's CEF.
 *
 * Colours are `H S% L%` triplets in index.css consumed as
 * `hsl(var(--x) / <alpha-value>)` so opacity modifiers (`border-border/40`)
 * still work while the palette stays swappable at runtime from Lua.
 *
 * @type {import('tailwindcss').Config}
 */
export default {
  darkMode: ['class'],
  content: ['./index.html', './src/**/*.{ts,tsx}'],
  /**
   * The extractor treats any matching token in a scanned file — including one inside a JSDoc
   * comment that documents the ban, or inside an inline CSS template literal — as a class
   * candidate. `transition` is the one that actually bit: no JSX uses the bare `transition`
   * utility, but `transition:box-shadow .25s ease` in Hotwire.tsx and `transition:transform
   * .18s ease` in WireBoard.tsx are scanned as candidates, and Tailwind's `.transition`
   * shorthand lists `backdrop-filter` among its `transition-property` values — which is how a
   * literal `backdrop-filter` kept reappearing in the shipped stylesheet. corePlugins cannot
   * express "drop one utility from transitionProperty", so this one stays on the blocklist.
   *
   * The backdrop ban itself is NOT expressed here: a blocklist only ever blocks the exact
   * names it lists, so `backdrop-blur-md` and friends would still compile. See corePlugins.
   */
  blocklist: ['transition'],
  /**
   * Structural, complete-by-construction backdrop ban. Chromium 103 (FiveM CEF) cannot render
   * `backdrop-filter`, so every Tailwind utility that can emit one is switched off at the
   * source: a future `className="backdrop-blur-md"` now produces no CSS at all rather than a
   * declaration that silently does nothing in game.
   */
  corePlugins: {
    backdropFilter: false,
    backdropBlur: false,
    backdropBrightness: false,
    backdropContrast: false,
    backdropGrayscale: false,
    backdropHueRotate: false,
    backdropInvert: false,
    backdropOpacity: false,
    backdropSaturate: false,
    backdropSepia: false,
  },
  theme: {
    extend: {
      colors: {
        border: 'hsl(var(--border) / <alpha-value>)',
        input: 'hsl(var(--input) / <alpha-value>)',
        ring: 'hsl(var(--ring) / <alpha-value>)',
        background: 'hsl(var(--background) / <alpha-value>)',
        foreground: 'hsl(var(--foreground) / <alpha-value>)',
        primary: {
          DEFAULT: 'hsl(var(--primary) / <alpha-value>)',
          foreground: 'hsl(var(--primary-foreground) / <alpha-value>)',
        },
        secondary: {
          DEFAULT: 'hsl(var(--secondary) / <alpha-value>)',
          foreground: 'hsl(var(--secondary-foreground) / <alpha-value>)',
        },
        destructive: {
          DEFAULT: 'hsl(var(--destructive) / <alpha-value>)',
          foreground: 'hsl(var(--destructive-foreground) / <alpha-value>)',
        },
        success: {
          DEFAULT: 'hsl(var(--success) / <alpha-value>)',
          foreground: 'hsl(var(--success-foreground) / <alpha-value>)',
        },
        warning: {
          DEFAULT: 'hsl(var(--warning) / <alpha-value>)',
          foreground: 'hsl(var(--warning-foreground) / <alpha-value>)',
        },
        muted: {
          DEFAULT: 'hsl(var(--muted) / <alpha-value>)',
          foreground: 'hsl(var(--muted-foreground) / <alpha-value>)',
        },
        accent: {
          DEFAULT: 'hsl(var(--accent) / <alpha-value>)',
          foreground: 'hsl(var(--accent-foreground) / <alpha-value>)',
        },
        popover: {
          DEFAULT: 'hsl(var(--popover) / <alpha-value>)',
          foreground: 'hsl(var(--popover-foreground) / <alpha-value>)',
        },
        card: {
          DEFAULT: 'hsl(var(--card) / <alpha-value>)',
          foreground: 'hsl(var(--card-foreground) / <alpha-value>)',
        },
        /* Game-overlay extras: the neon accent engine. */
        neon: {
          DEFAULT: 'hsl(var(--accent-neon) / <alpha-value>)',
          soft: 'hsl(var(--accent-neon-soft) / <alpha-value>)',
          alt: 'hsl(var(--accent-neon-2) / <alpha-value>)',
        },
        rim: 'hsl(var(--rim) / <alpha-value>)',
      },
      borderRadius: {
        lg: 'var(--radius)',
        md: 'calc(var(--radius) - 0.25rem)',
        sm: 'calc(var(--radius) - 0.375rem)',
        xl: 'calc(var(--radius) + 0.25rem)',
      },
      fontFamily: {
        sans: [
          'Inter',
          'ui-sans-serif',
          'system-ui',
          'Segoe UI',
          'Roboto',
          'Helvetica Neue',
          'Arial',
          'sans-serif',
        ],
        mono: [
          'ui-monospace',
          'SFMono-Regular',
          'JetBrains Mono',
          'Cascadia Mono',
          'Consolas',
          'Liberation Mono',
          'Menlo',
          'monospace',
        ],
      },
      boxShadow: {
        panel:
          '0 0.0625rem 0 0 hsl(var(--rim) / 0.06) inset, 0 0 0 0.0625rem hsl(var(--rim) / 0.04) inset, 0 1.5rem 4rem -1rem hsl(var(--shadow-color) / 0.85), 0 0 5rem -2rem hsl(var(--accent-neon) / 0.55)',
        neon: '0 0 0 0.0625rem hsl(var(--accent-neon) / 0.5), 0 0 1.25rem -0.25rem hsl(var(--accent-neon) / 0.55)',
        'inset-hi': '0 0.0625rem 0 0 hsl(var(--rim) / 0.08) inset',
        well: '0 0.125rem 0.5rem 0 hsl(var(--shadow-color) / 0.7) inset, 0 0.0625rem 0 0 hsl(var(--rim) / 0.05)',
      },
      transitionTimingFunction: {
        snap: 'cubic-bezier(0.22, 1, 0.36, 1)',
        hard: 'cubic-bezier(0.16, 1, 0.3, 1)',
      },
      keyframes: {
        'nex-fade-in': {
          from: { opacity: '0' },
          to: { opacity: '1' },
        },
        'nex-pulse': {
          '0%, 100%': { opacity: '0.55' },
          '50%': { opacity: '1' },
        },
        'nex-shake': {
          '0%, 100%': { transform: 'translate3d(0, 0, 0)' },
          '20%': { transform: 'translate3d(-0.25rem, 0, 0)' },
          '40%': { transform: 'translate3d(0.25rem, 0, 0)' },
          '60%': { transform: 'translate3d(-0.125rem, 0, 0)' },
          '80%': { transform: 'translate3d(0.125rem, 0, 0)' },
        },
        'nex-sweep': {
          from: { transform: 'translate3d(-100%, 0, 0)' },
          to: { transform: 'translate3d(100%, 0, 0)' },
        },
        'nex-spin': {
          from: { transform: 'rotate(0deg)' },
          to: { transform: 'rotate(360deg)' },
        },
      },
      animation: {
        'fade-in': 'nex-fade-in 180ms ease-out both',
        'pulse-neon': 'nex-pulse 1.6s ease-in-out infinite',
        shake: 'nex-shake 320ms cubic-bezier(0.36, 0.07, 0.19, 0.97) both',
        sweep: 'nex-sweep 1.8s linear infinite',
        'spin-slow': 'nex-spin 8s linear infinite',
      },
    },
  },
  plugins: [],
};
