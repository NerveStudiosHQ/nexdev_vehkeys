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
      },
      borderRadius: {
        lg: 'var(--radius)',
        md: 'calc(var(--radius) - 0.25rem)',
        sm: 'calc(var(--radius) - 0.375rem)',
        xl: 'calc(var(--radius) + 0.25rem)',
      },
      fontFamily: {
        /* Inter is bundled in index.css, so this is a real font, not a wish. */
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
    },
  },
  plugins: [],
};
