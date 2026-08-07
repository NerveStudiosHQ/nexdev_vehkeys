import { useId } from 'react';
import type { ReactElement } from 'react';
import type { LockpickFeedback, LockpickStatus, SpinDirection } from './useLockpick';

export interface TumblerProps {

  pointerDeg: number;
  sweetCenterDeg: number;
  sweetWidthDeg: number;
  direction: SpinDirection;
  pins: number;
  pinsSet: number;

  timeFraction: number;
  status: LockpickStatus;
  feedback: LockpickFeedback;

  feedbackSeq: number;
  lockedOut: boolean;

  size?: number;
}

const VIEW = 260;
const CX = VIEW / 2;
const CY = VIEW / 2;

const R_TIMER = 118;
const R_PIN_TICK_INNER = 103;
const R_PIN_TICK_OUTER = 113;
const R_FINE_TICK_INNER = 92;
const R_FINE_TICK_OUTER = 97;
const R_TRACK = 80;
const R_HUB = 56;
const R_NEEDLE_TIP = 88;

const R_TRAIL = 66;

const TIMER_CIRCUMFERENCE = 2 * Math.PI * R_TIMER;
const FINE_TICKS = 72;

const ACCENT = 'hsl(var(--primary))';
const ACCENT_DIM = 'hsl(var(--primary) / 0.28)';
const DANGER = 'hsl(var(--destructive))';
const DANGER_DIM = 'hsl(var(--destructive) / 0.3)';
const SUCCESS = 'hsl(var(--success))';
const SUCCESS_DIM = 'hsl(var(--success) / 0.3)';
const WARNING = 'hsl(38 94% 56%)';
const TRACK = 'rgba(255, 255, 255, 0.06)';
const HAIRLINE = 'rgba(255, 255, 255, 0.1)';

const polar = (radius: number, deg: number): { x: number; y: number } => {
  const rad = (deg * Math.PI) / 180;
  return { x: CX + radius * Math.sin(rad), y: CY - radius * Math.cos(rad) };
};

const arcPath = (radius: number, startDeg: number, endDeg: number): string => {
  const sweep = ((endDeg - startDeg) % 360 + 360) % 360;
  const from = polar(radius, startDeg);
  const to = polar(radius, endDeg);
  return `M ${from.x.toFixed(3)} ${from.y.toFixed(3)} A ${radius} ${radius} 0 ${
    sweep > 180 ? 1 : 0
  } 1 ${to.x.toFixed(3)} ${to.y.toFixed(3)}`;
};

const KEYFRAMES = `
@keyframes nvkTmbSpin { from { transform: rotate(0deg); } to { transform: rotate(360deg); } }
@keyframes nvkTmbBreathe { 0%, 100% { opacity: 0.72; } 50% { opacity: 1; } }
@keyframes nvkTmbBurst {
  from { opacity: 0.9; transform: scale(0.78); }
  to { opacity: 0; transform: scale(1.14); }
}
@keyframes nvkTmbShake {
  0%, 100% { transform: translate3d(0, 0, 0); }
  18% { transform: translate3d(-5px, 0, 0); }
  36% { transform: translate3d(5px, 0, 0); }
  54% { transform: translate3d(-3px, 0, 0); }
  72% { transform: translate3d(3px, 0, 0); }
  86% { transform: translate3d(-1px, 0, 0); }
}
@keyframes nvkTmbSettle {
  from { opacity: 0; transform: scale(0.9); }
  to { opacity: 1; transform: scale(1); }
}
`;

export function Tumbler({
  pointerDeg,
  sweetCenterDeg,
  sweetWidthDeg,
  direction,
  pins,
  pinsSet,
  timeFraction,
  status,
  feedback,
  feedbackSeq,
  lockedOut,
  size = 288,
}: TumblerProps): ReactElement {

  const uid = useId().replace(/[^a-zA-Z0-9]/g, '');
  const glowId = `nvkGlow${uid}`;
  const sweetGradId = `nvkSweet${uid}`;
  const hubGradId = `nvkHub${uid}`;
  const timerGradId = `nvkTimer${uid}`;

  const failing = status === 'lost' || feedback === 'miss' || lockedOut;
  const won = status === 'won';
  const live = won ? SUCCESS : failing ? DANGER : ACCENT;
  const liveDim = won ? SUCCESS_DIM : failing ? DANGER_DIM : ACCENT_DIM;

  const timerColor = timeFraction <= 0.2 ? DANGER : timeFraction <= 0.45 ? WARNING : live;

  const sweetStart = sweetCenterDeg - sweetWidthDeg / 2;
  const sweetEnd = sweetCenterDeg + sweetWidthDeg / 2;

  const fineTicks: ReactElement[] = [];
  for (let i = 0; i < FINE_TICKS; i += 1) {
    const deg = (360 / FINE_TICKS) * i;
    const a = polar(R_FINE_TICK_INNER, deg);
    const b = polar(R_FINE_TICK_OUTER, deg);
    fineTicks.push(
      <line
        key={`fine-${i}`}
        x1={a.x}
        y1={a.y}
        x2={b.x}
        y2={b.y}
        stroke="rgba(255,255,255,0.16)"
        strokeWidth={i % 6 === 0 ? 1.4 : 0.7}
        strokeLinecap="round"
      />,
    );
  }

  const pinTicks: ReactElement[] = [];
  for (let i = 0; i < pins; i += 1) {
    const deg = (360 / pins) * i;
    const a = polar(R_PIN_TICK_INNER, deg);
    const b = polar(R_PIN_TICK_OUTER, deg);
    const isSet = i < pinsSet;
    const isNext = i === pinsSet && status === 'running';
    pinTicks.push(
      <g key={`pin-${i}`}>
        <line
          x1={a.x}
          y1={a.y}
          x2={b.x}
          y2={b.y}
          stroke={isSet ? live : 'rgba(255,255,255,0.2)'}
          strokeWidth={isSet ? 4.5 : 2.5}
          strokeLinecap="round"
          filter={isSet ? `url(#${glowId})` : undefined}
        />
        {isNext ? (
          <circle
            cx={polar(R_PIN_TICK_OUTER + 7, deg).x}
            cy={polar(R_PIN_TICK_OUTER + 7, deg).y}
            r={2.2}
            fill={live}
            style={{ animation: 'nvkTmbBreathe 1.1s ease-in-out infinite' }}
          />
        ) : null}
      </g>,
    );
  }

  return (
    <div
      className="relative select-none"
      style={{
        width: size,
        height: size,

        animation:
          feedback === 'miss' ? 'nvkTmbShake 380ms cubic-bezier(0.36, 0.07, 0.19, 0.97)' : undefined,
      }}
    >
      <style>{KEYFRAMES}</style>

      {}
      <div
        aria-hidden="true"
        className="pointer-events-none absolute inset-0 rounded-full"
        style={{
          background: `conic-gradient(from 0deg, rgba(255,255,255,0) 0deg, ${liveDim} 70deg, rgba(255,255,255,0) 150deg, rgba(255,255,255,0) 210deg, ${liveDim} 280deg, rgba(255,255,255,0) 356deg)`,
          WebkitMaskImage:
            'radial-gradient(circle, rgba(0,0,0,0) 60%, rgba(0,0,0,1) 63%, rgba(0,0,0,1) 84%, rgba(0,0,0,0) 88%)',
          maskImage:
            'radial-gradient(circle, rgba(0,0,0,0) 60%, rgba(0,0,0,1) 63%, rgba(0,0,0,1) 84%, rgba(0,0,0,0) 88%)',

          animation: 'nvkTmbSpin 16s linear infinite',
          opacity: status === 'running' ? 0.85 : 0.35,
          transition: 'opacity 220ms ease',
        }}
      />

      {}
      <div
        aria-hidden="true"
        className="pointer-events-none absolute rounded-full"
        style={{
          inset: '14%',
          background:
            'radial-gradient(circle at 50% 32%, rgba(255,255,255,0.07) 0%, rgba(255,255,255,0.015) 42%, rgba(0,0,0,0.42) 100%)',
          boxShadow:
            'inset 0 1px 0 rgba(255,255,255,0.12), inset 0 -14px 30px rgba(0,0,0,0.55), 0 18px 44px rgba(0,0,0,0.5)',
        }}
      />

      {}
      {feedback !== 'none' ? (
        <div
          key={`burst-${feedbackSeq}`}
          aria-hidden="true"
          className="pointer-events-none absolute rounded-full"
          style={{
            inset: '16%',
            border: `2px solid ${feedback === 'hit' ? live : DANGER}`,
            boxShadow: `0 0 34px ${feedback === 'hit' ? liveDim : DANGER_DIM}`,
            animation: 'nvkTmbBurst 480ms ease-out forwards',
          }}
        />
      ) : null}

      <svg
        viewBox={`0 0 ${VIEW} ${VIEW}`}
        className="relative block h-full w-full"
        role="img"
        aria-label={`Lock cylinder, ${pinsSet} of ${pins} pins set`}
      >
        <defs>
          <filter id={glowId} x="-60%" y="-60%" width="220%" height="220%">
            <feGaussianBlur stdDeviation="3.2" result="blurred" />
            <feMerge>
              <feMergeNode in="blurred" />
              <feMergeNode in="SourceGraphic" />
            </feMerge>
          </filter>

          <linearGradient id={sweetGradId} x1="0" y1="0" x2="1" y2="1">
            <stop offset="0%" stopColor={live} stopOpacity="0.55" />
            <stop offset="50%" stopColor={live} stopOpacity="1" />
            <stop offset="100%" stopColor={live} stopOpacity="0.55" />
          </linearGradient>

          <linearGradient id={timerGradId} x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor={timerColor} stopOpacity="1" />
            <stop offset="100%" stopColor={timerColor} stopOpacity="0.55" />
          </linearGradient>

          <radialGradient id={hubGradId} cx="50%" cy="34%" r="72%">
            <stop offset="0%" stopColor="rgba(255,255,255,0.11)" />
            <stop offset="58%" stopColor="rgba(10,14,20,0.85)" />
            <stop offset="100%" stopColor="rgba(4,6,10,0.96)" />
          </radialGradient>
        </defs>

        {}
        <circle cx={CX} cy={CY} r={R_TIMER} fill="none" stroke={TRACK} strokeWidth={4} />
        <circle
          cx={CX}
          cy={CY}
          r={R_TIMER}
          fill="none"
          stroke={`url(#${timerGradId})`}
          strokeWidth={4}
          strokeLinecap="round"
          strokeDasharray={`${Math.max(0, timeFraction) * TIMER_CIRCUMFERENCE} ${TIMER_CIRCUMFERENCE}`}
          transform={`rotate(-90 ${CX} ${CY})`}
          filter={`url(#${glowId})`}
        />

        <g opacity={lockedOut ? 0.4 : 1} style={{ transition: 'opacity 140ms ease' }}>
          {pinTicks}
          {fineTicks}

          {}
          <circle cx={CX} cy={CY} r={R_TRACK} fill="none" stroke={TRACK} strokeWidth={14} />
          <circle cx={CX} cy={CY} r={R_TRACK} fill="none" stroke={HAIRLINE} strokeWidth={0.8} />
          <path
            d={arcPath(R_TRACK, sweetStart, sweetEnd)}
            fill="none"
            stroke={`url(#${sweetGradId})`}
            strokeWidth={14}
            strokeLinecap="butt"
            filter={`url(#${glowId})`}
            style={{
              animation: status === 'running' ? 'nvkTmbBreathe 1.6s ease-in-out infinite' : undefined,
            }}
          />
          {}
          <path
            d={arcPath(R_TRACK + 8.5, sweetStart, sweetEnd)}
            fill="none"
            stroke={live}
            strokeWidth={1.6}
            strokeLinecap="round"
            opacity={0.85}
          />
        </g>

        {}
        <circle cx={CX} cy={CY} r={R_HUB} fill={`url(#${hubGradId})`} />
        <circle cx={CX} cy={CY} r={R_HUB} fill="none" stroke={HAIRLINE} strokeWidth={1} />
        <circle cx={CX} cy={CY} r={R_HUB - 7} fill="none" stroke="rgba(255,255,255,0.05)" strokeWidth={1} />

        {}
        <path
          d={
            direction === 1
              ? arcPath(R_TRAIL, pointerDeg - 34, pointerDeg)
              : arcPath(R_TRAIL, pointerDeg, pointerDeg + 34)
          }
          fill="none"
          stroke={live}
          strokeWidth={2}
          strokeLinecap="round"
          opacity={status === 'running' ? 0.22 : 0}
        />

        {}
        <g transform={`rotate(${pointerDeg} ${CX} ${CY})`}>
          <line
            x1={CX}
            y1={CY + 12}
            x2={CX}
            y2={CY - R_NEEDLE_TIP + 10}
            stroke="rgba(255,255,255,0.32)"
            strokeWidth={5}
            strokeLinecap="round"
          />
          <line
            x1={CX}
            y1={CY + 12}
            x2={CX}
            y2={CY - R_NEEDLE_TIP}
            stroke={live}
            strokeWidth={2.2}
            strokeLinecap="round"
            filter={`url(#${glowId})`}
          />
          <polygon
            points={`${CX},${CY - R_NEEDLE_TIP - 9} ${CX - 5.5},${CY - R_NEEDLE_TIP + 3} ${CX + 5.5},${CY - R_NEEDLE_TIP + 3}`}
            fill={live}
            filter={`url(#${glowId})`}
          />
          <circle cx={CX} cy={CY} r={7} fill={live} />
          <circle cx={CX} cy={CY} r={3} fill="rgba(6,10,14,0.9)" />
        </g>

        {}
        <g style={{ animation: 'nvkTmbSettle 260ms ease-out both' }}>
          <text
            x={CX}
            y={CY - 4}
            textAnchor="middle"
            fill="rgba(255,255,255,0.94)"
            style={{
              fontSize: '30px',
              fontWeight: 700,
              fontVariantNumeric: 'tabular-nums',
              fontFamily: 'ui-monospace, SFMono-Regular, Menlo, Consolas, monospace',
              letterSpacing: '0.02em',
            }}
          >
            {pinsSet}
            <tspan fill="rgba(255,255,255,0.34)">{`/${pins}`}</tspan>
          </text>
          <text
            x={CX}
            y={CY + 16}
            textAnchor="middle"
            fill={lockedOut ? DANGER : 'rgba(255,255,255,0.42)'}
            style={{ fontSize: '9px', fontWeight: 600, letterSpacing: '0.28em' }}
          >
            {lockedOut ? 'JAMMED' : 'PINS'}
          </text>
        </g>
      </svg>
    </div>
  );
}

export default Tumbler;
