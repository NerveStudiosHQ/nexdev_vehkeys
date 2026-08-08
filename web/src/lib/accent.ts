/**
 * Applies Config.UI.accentColor to the theme at runtime.
 *
 * Tailwind reads the palette as `hsl(var(--primary) / <alpha-value>)`, so the
 * variable has to be a bare `H S% L%` triplet — not a hex string. Anything the
 * server sends is normalised to that here.
 */

/** Matches `258 90% 66%`, with or without the percent signs. */
const TRIPLET = /^(-?\d+(?:\.\d+)?)\s+(\d+(?:\.\d+)?)%?\s+(\d+(?:\.\d+)?)%?$/;

const HEX = /^#?([0-9a-f]{3}|[0-9a-f]{6})$/i;

function hexToTriplet(hex: string): string | null {
  const match = HEX.exec(hex.trim());
  if (!match) return null;

  let body = match[1];
  if (body.length === 3) body = body[0] + body[0] + body[1] + body[1] + body[2] + body[2];

  const r = parseInt(body.slice(0, 2), 16) / 255;
  const g = parseInt(body.slice(2, 4), 16) / 255;
  const b = parseInt(body.slice(4, 6), 16) / 255;

  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const l = (max + min) / 2;
  const d = max - min;

  let h = 0;
  let s = 0;

  if (d !== 0) {
    s = d / (1 - Math.abs(2 * l - 1));
    if (max === r) h = ((g - b) / d) % 6;
    else if (max === g) h = (b - r) / d + 2;
    else h = (r - g) / d + 4;
    h *= 60;
    if (h < 0) h += 360;
  }

  const round = (n: number): number => Math.round(n * 10) / 10;
  return `${round(h)} ${round(s * 100)}% ${round(l * 100)}%`;
}

/** Normalises a hex string or an HSL triplet into a bare `H S% L%` triplet. */
export function toHslTriplet(value: string): string | null {
  const raw = value.trim();
  if (raw.length === 0) return null;

  const triplet = TRIPLET.exec(raw);
  if (triplet) return `${triplet[1]} ${triplet[2]}% ${triplet[3]}%`;

  return hexToTriplet(raw);
}

/**
 * Paints the accent onto the document. Also picks the colour that sits *on*
 * the accent, so a dark accent keeps readable text instead of near-black on
 * near-black.
 */
export function applyAccent(value: string | undefined): void {
  const root = document.documentElement;

  const triplet = typeof value === 'string' ? toHslTriplet(value) : null;
  if (!triplet) {
    // Fall back to whatever index.css defines.
    root.style.removeProperty('--primary');
    root.style.removeProperty('--primary-foreground');
    root.style.removeProperty('--ring');
    return;
  }

  const lightness = Number.parseFloat(triplet.split(' ')[2]);
  const onAccent = Number.isFinite(lightness) && lightness > 55 ? '0 0% 9%' : '0 0% 98%';

  root.style.setProperty('--primary', triplet);
  root.style.setProperty('--primary-foreground', onAccent);
  root.style.setProperty('--ring', triplet);
}
