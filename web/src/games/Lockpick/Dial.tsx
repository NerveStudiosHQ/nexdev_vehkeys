import type { ReactElement } from 'react';

const VIEW = 160;
const C = VIEW / 2;

const R_PROGRESS = 68; // outer hairline: one pin at a time
const R_TRACK = 54; // the lane the pointer rides
const R_FACE = 34; // disc behind the key

const TRACK_W = 10;
const PROGRESS_W = 2.5;

const PRIMARY = 'hsl(var(--primary))';
const DESTRUCTIVE = 'hsl(var(--destructive))';
const SECONDARY = 'hsl(var(--secondary))';
const BORDER = 'hsl(var(--border))';
const BACKGROUND = 'hsl(var(--background))';
const FOREGROUND = 'hsl(var(--foreground))';

/**
 * A round linecap bulges half a stroke past the path's end. In angular terms
 * that is this many degrees, which we inset the drawn arc by so the *painted*
 * zone still lines up exactly with the window you can actually hit.
 */
const CAP_DEG = (Math.asin(Math.min(1, TRACK_W / 2 / R_TRACK)) * 180) / Math.PI;

const EASE = 'cubic-bezier(0.22, 1, 0.36, 1)';

interface DialProps {
  pointerDeg: number;
  arcCenterDeg: number;
  arcWidthDeg: number;
  graceDeg: number;
  /** True while the pointer is anywhere inside the arc or its grace tail. */
  armed: boolean;
  letter: string;
  wrong: boolean;
  pinsSet: number;
  pins: number;
  status: 'running' | 'won' | 'lost';
}

const point = (radius: number, deg: number): [number, number] => {
  const rad = (deg * Math.PI) / 180;
  return [C + radius * Math.sin(rad), C - radius * Math.cos(rad)];
};

const arcPath = (radius: number, startDeg: number, endDeg: number): string => {
  const sweep = ((endDeg - startDeg) % 360 + 360) % 360;
  const [x1, y1] = point(radius, startDeg);
  const [x2, y2] = point(radius, endDeg);
  return `M ${x1.toFixed(2)} ${y1.toFixed(2)} A ${radius} ${radius} 0 ${sweep > 180 ? 1 : 0} 1 ${x2.toFixed(2)} ${y2.toFixed(2)}`;
};

export function Dial({
  pointerDeg,
  arcCenterDeg,
  arcWidthDeg,
  graceDeg,
  armed,
  letter,
  wrong,
  pinsSet,
  pins,
  status,
}: DialProps): ReactElement {
  const live = status === 'running';
  const bad = status === 'lost' || wrong;
  const accent = bad ? DESTRUCTIVE : PRIMARY;

  const start = arcCenterDeg - arcWidthDeg / 2;
  const end = arcCenterDeg + arcWidthDeg / 2;

  // Only round the zone when it is wide enough to absorb both caps honestly.
  const roundZone = arcWidthDeg > CAP_DEG * 2 + 1;
  const zoneInset = roundZone ? CAP_DEG : 0;

  // The tail butts against the zone, so only its trailing cap needs insetting.
  const roundTail = graceDeg > CAP_DEG + 1;
  const tailEnd = end + graceDeg - (roundTail ? CAP_DEG : 0);

  const [px, py] = point(R_TRACK, pointerDeg);
  const done = pins > 0 ? Math.min(1, pinsSet / pins) : 0;

  const strokeEase = { transition: `stroke 220ms ${EASE}, opacity 180ms ${EASE}` };

  return (
    <svg
      viewBox={`0 0 ${VIEW} ${VIEW}`}
      className="block h-36 w-36 overflow-visible"
      role="img"
      aria-label={`Lock, ${pinsSet} of ${pins} pins set, press ${letter}`}
      /*
       * The true window, not the painted one — the zone below is inset to keep
       * its rounded caps honest, so the drawn arc is narrower than the target.
       */
      data-pointer={pointerDeg.toFixed(2)}
      data-arc-center={arcCenterDeg.toFixed(2)}
      data-arc-width={arcWidthDeg.toFixed(2)}
      data-grace={graceDeg.toFixed(2)}
      data-armed={armed}
    >
      {/* Pin progress, as a hairline around everything */}
      <circle cx={C} cy={C} r={R_PROGRESS} fill="none" stroke={BORDER} strokeWidth={PROGRESS_W} />
      {done > 0 ? (
        <path
          d={arcPath(R_PROGRESS, 0, Math.min(359.9, done * 360))}
          fill="none"
          stroke={accent}
          strokeWidth={PROGRESS_W}
          strokeLinecap="round"
          style={{ transition: `stroke 220ms ${EASE}` }}
        />
      ) : null}

      {/* Track */}
      <circle cx={C} cy={C} r={R_TRACK} fill="none" stroke={SECONDARY} strokeWidth={TRACK_W} />

      {/* Grace tail — late presses still land here */}
      {live && graceDeg > 0 ? (
        <path
          data-role="grace"
          d={arcPath(R_TRACK, end, tailEnd)}
          fill="none"
          stroke={accent}
          strokeWidth={TRACK_W}
          strokeLinecap={roundTail ? 'round' : 'butt'}
          opacity={armed ? 0.5 : 0.22}
          style={strokeEase}
        />
      ) : null}

      {/* The target. Eases up to solid the moment the pointer is inside it. */}
      <path
        data-role="zone"
        d={arcPath(R_TRACK, start + zoneInset, end - zoneInset)}
        fill="none"
        stroke={accent}
        strokeWidth={TRACK_W}
        strokeLinecap={roundZone ? 'round' : 'butt'}
        opacity={!live ? 0.9 : armed ? 1 : 0.58}
        style={strokeEase}
      />

      {/* Pointer. Outlined in the page background so it reads on either tone. */}
      <circle
        data-role="pointer"
        cx={px}
        cy={py}
        r={6}
        fill={bad ? DESTRUCTIVE : FOREGROUND}
        stroke={BACKGROUND}
        strokeWidth={3}
        style={{ transition: `fill 220ms ${EASE}` }}
      />

      {/* Face + the key this pin wants */}
      <circle cx={C} cy={C} r={R_FACE} fill={BACKGROUND} stroke={BORDER} strokeWidth={1} />
      <text
        key={letter}
        className="nvk-fade"
        x={C}
        y={C}
        textAnchor="middle"
        dominantBaseline="central"
        fill={accent}
        style={{
          fontSize: 32,
          fontWeight: 700,
          /* Inter needs tightening at display sizes or the caps look loose. */
          letterSpacing: '-0.02em',
          transition: `fill 220ms ${EASE}`,
        }}
      >
        {letter}
      </text>
    </svg>
  );
}

export default Dial;
