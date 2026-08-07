import { useMemo } from 'react';
import type { HotwireNode, HotwirePhase, NodeVisualState } from './useHotwire';

export interface WireBoardProps {
  rows: number;
  columns: number;
  nodes: readonly HotwireNode[];
  nodeStates: readonly NodeVisualState[];
  sequence: readonly number[];
  phase: HotwirePhase;

  revealCount: number;

  flowT: number;
  latched: number;
  wrongIndex: number | null;

  sparkKey: number;
  onPress: (index: number) => void;
}

const CELL = 100;
const PAD = 58;
const NODE_R = 27;
const HIT_R = 44;

const SPARK_BOLTS = [0, 45, 90, 135, 180, 225, 270, 315];

function cx(...parts: Array<string | false | null | undefined>): string {
  return parts.filter(Boolean).join(' ');
}

export function WireBoard(props: WireBoardProps) {
  const {
    rows,
    columns,
    nodes,
    nodeStates,
    sequence,
    phase,
    revealCount,
    flowT,
    latched,
    wrongIndex,
    sparkKey,
    onPress,
  } = props;

  const width = (columns - 1) * CELL + PAD * 2;
  const height = (rows - 1) * CELL + PAD * 2;

  const geometry = useMemo(() => {
    const point = (index: number) => ({
      x: PAD + (index % columns) * CELL,
      y: PAD + Math.floor(index / columns) * CELL,
    });

    const lattice: string[] = [];
    for (let row = 0; row < rows; row += 1) {
      for (let col = 0; col < columns; col += 1) {
        const index = row * columns + col;
        const from = point(index);
        if (col < columns - 1) {
          const to = point(index + 1);
          lattice.push(`M${from.x} ${from.y}L${to.x} ${to.y}`);
        }
        if (row < rows - 1) {
          const to = point(index + columns);
          lattice.push(`M${from.x} ${from.y}L${to.x} ${to.y}`);
        }
      }
    }

    const poly = (indices: readonly number[]): string =>
      indices
        .map((index, i) => {
          const p = point(index);
          return `${i === 0 ? 'M' : 'L'}${p.x} ${p.y}`;
        })
        .join('');

    return { point, latticeD: lattice.join(''), poly };
  }, [rows, columns]);

  const segments = Math.max(1, sequence.length - 1);
  const previewing = phase === 'preview';

  const previewSpan = previewing ? Math.min(segments, Math.max(0, revealCount - 1 + flowT)) : 0;
  const previewOffset = 1 - previewSpan / segments;
  const fullD = useMemo(() => geometry.poly(sequence), [geometry, sequence]);
  const latchedD = useMemo(
    () => (latched >= 2 ? geometry.poly(sequence.slice(0, latched)) : ''),
    [geometry, sequence, latched],
  );

  let head: { x: number; y: number } | null = null;
  if (previewing && revealCount > 0) {
    const fromIndex = sequence[Math.min(revealCount - 1, sequence.length - 1)];
    const toIndex = sequence[Math.min(revealCount, sequence.length - 1)];
    const a = geometry.point(fromIndex);
    const b = geometry.point(toIndex);
    head = { x: a.x + (b.x - a.x) * flowT, y: a.y + (b.y - a.y) * flowT };
  }

  const wrongPoint = wrongIndex !== null ? geometry.point(wrongIndex) : null;
  const locked = phase !== 'input';

  return (
    <svg
      className={cx('hw-board', `hw-phase-${phase}`)}
      viewBox={`0 0 ${width} ${height}`}
      role="group"
      aria-label="Wire matrix"
      preserveAspectRatio="xMidYMid meet"
    >
      <style dangerouslySetInnerHTML={{ __html: BOARD_CSS }} />

      <path className="hw-lattice" d={geometry.latticeD} />
      <path className="hw-lattice-live" d={geometry.latticeD} />

      {previewing && sequence.length > 1 ? (
        <g className="hw-trace-group">
          <path
            className="hw-trace-glow"
            d={fullD}
            pathLength={1}
            strokeDasharray={1}
            strokeDashoffset={previewOffset}
          />
          <path
            className="hw-trace"
            d={fullD}
            pathLength={1}
            strokeDasharray={1}
            strokeDashoffset={previewOffset}
          />
        </g>
      ) : null}

      {!previewing && latchedD ? (
        <g className="hw-trace-group">
          <path className="hw-trace-glow hw-trace-latched" d={latchedD} pathLength={1} />
          <path className="hw-trace hw-trace-latched" d={latchedD} pathLength={1} />
          <path className="hw-pulse" d={latchedD} pathLength={1} />
        </g>
      ) : null}

      {head ? <circle className="hw-head" cx={head.x} cy={head.y} r={7} /> : null}

      {nodes.map((node) => {
        const state = nodeStates[node.index] ?? 'idle';
        const p = geometry.point(node.index);
        return (
          <g key={node.index} transform={`translate(${p.x} ${p.y})`}>
            <g
              className={cx('hw-node', `is-${state}`, locked && 'is-locked')}
              role="button"
              aria-label={`Wire node ${node.label}`}
              onMouseDown={(event) => {
                event.preventDefault();
                onPress(node.index);
              }}
            >
              <circle className="hw-hit" r={HIT_R} />
              <circle className="hw-ring" r={NODE_R} />
              <circle className="hw-fill" r={NODE_R} />
              <circle className="hw-ping" r={NODE_R} />
              <text className="hw-label" dy=".34em">
                {node.label}
              </text>
            </g>
          </g>
        );
      })}

      {wrongPoint ? (
        <g key={sparkKey} className="hw-spark" transform={`translate(${wrongPoint.x} ${wrongPoint.y})`}>
          <circle className="hw-spark-ring" r={NODE_R} />
          {SPARK_BOLTS.map((angle) => (
            <line
              key={angle}
              className="hw-spark-bolt"
              x1={0}
              y1={0}
              x2={0}
              y2={-NODE_R - 6}
              transform={`rotate(${angle})`}
            />
          ))}
        </g>
      ) : null}
    </svg>
  );
}

export default WireBoard;

const BOARD_CSS = `
.hw-board{
  --hw-accent:#3ee7ff;
  --hw-accent-2:#5cff9d;
  --hw-decoy:#ffab3d;
  --hw-danger:#ff4767;
  --hw-wire:rgba(150,188,214,.15);
  display:block;
  width:100%;
  height:auto;
  overflow:visible;
}

.hw-lattice{
  fill:none;
  stroke:var(--hw-wire);
  stroke-width:3;
  stroke-linecap:round;
}
.hw-lattice-live{
  fill:none;
  stroke:rgba(62,231,255,.16);
  stroke-width:3;
  stroke-linecap:round;
  stroke-dasharray:5 27;
  animation:hw-drift 3.2s linear infinite;
}
@keyframes hw-drift{
  from{ stroke-dashoffset:32 }
  to{ stroke-dashoffset:0 }
}

.hw-trace-group{ pointer-events:none }
.hw-trace{
  fill:none;
  stroke:var(--hw-accent);
  stroke-width:4.5;
  stroke-linecap:round;
  stroke-linejoin:round;
}
.hw-trace-glow{
  fill:none;
  stroke:var(--hw-accent);
  stroke-width:13;
  stroke-linecap:round;
  stroke-linejoin:round;
  opacity:.2;
  filter:blur(3px);
}
.hw-trace-latched{ stroke:var(--hw-accent-2) }
.hw-pulse{
  fill:none;
  stroke:#f2fffa;
  stroke-width:2.6;
  stroke-linecap:round;
  stroke-linejoin:round;
  opacity:.9;
  stroke-dasharray:.1 .9;
  animation:hw-flow 1.25s linear infinite;
}
@keyframes hw-flow{
  from{ stroke-dashoffset:1 }
  to{ stroke-dashoffset:0 }
}

.hw-head{
  fill:#eafcff;
  pointer-events:none;
  filter:drop-shadow(0 0 5px var(--hw-accent)) drop-shadow(0 0 13px var(--hw-accent));
}

.hw-node{
  cursor:pointer;
  transform-origin:0 0;
  transition:transform .18s ease;
}
.hw-node.is-locked{ cursor:default }
.hw-hit{ fill:transparent }

.hw-ring{
  fill:rgba(8,14,21,.92);
  stroke:rgba(152,192,218,.22);
  stroke-width:2.5;
  transition:stroke .18s ease, fill .18s ease;
}
.hw-fill{
  fill:var(--hw-accent);
  fill-opacity:0;
  transition:fill-opacity .18s ease, fill .18s ease;
}
.hw-ping{
  fill:none;
  stroke:var(--hw-accent);
  stroke-width:2;
  opacity:0;
  transform-origin:0 0;
  pointer-events:none;
}
.hw-label{
  font-family:ui-monospace,"SFMono-Regular",Menlo,Consolas,"Liberation Mono",monospace;
  font-size:26px;
  font-weight:700;
  letter-spacing:.02em;
  text-anchor:middle;
  fill:rgba(206,230,245,.55);
  pointer-events:none;
  user-select:none;
  -webkit-user-select:none;
  transition:fill .18s ease;
}

.hw-node.is-previewing{
  transform:scale(1.08);
  filter:drop-shadow(0 0 9px rgba(62,231,255,.75));
}
.hw-node.is-previewing .hw-ring{ stroke:var(--hw-accent); fill:rgba(6,34,44,.95) }
.hw-node.is-previewing .hw-fill{ fill:var(--hw-accent); fill-opacity:.9 }
.hw-node.is-previewing .hw-label{ fill:#04141b }
.hw-node.is-previewing .hw-ping{
  stroke:var(--hw-accent);
  animation:hw-ping .9s ease-out infinite;
}

.hw-node.is-decoy{ filter:drop-shadow(0 0 7px rgba(255,171,61,.55)) }
.hw-node.is-decoy .hw-ring{ stroke:var(--hw-decoy); fill:rgba(40,24,4,.95) }
.hw-node.is-decoy .hw-fill{ fill:var(--hw-decoy); fill-opacity:.34 }
.hw-node.is-decoy .hw-label{ fill:#ffd9a3 }

.hw-node.is-latched{
  animation:hw-pop .38s ease-out;
  filter:drop-shadow(0 0 9px rgba(92,255,157,.65));
}
.hw-node.is-latched .hw-ring{ stroke:var(--hw-accent-2); fill:rgba(6,38,24,.95) }
.hw-node.is-latched .hw-fill{ fill:var(--hw-accent-2); fill-opacity:.88 }
.hw-node.is-latched .hw-label{ fill:#032015 }
.hw-node.is-latched .hw-ping{
  stroke:var(--hw-accent-2);
  animation:hw-ping 1.8s ease-out infinite;
}

.hw-node.is-wrong{
  animation:hw-shake .34s ease-in-out;
  filter:drop-shadow(0 0 11px rgba(255,71,103,.8));
}
.hw-node.is-wrong .hw-ring{ stroke:var(--hw-danger); fill:rgba(44,6,15,.95) }
.hw-node.is-wrong .hw-fill{ fill:var(--hw-danger); fill-opacity:.55 }
.hw-node.is-wrong .hw-label{ fill:#ffe4ea }

@keyframes hw-ping{
  0%{ transform:scale(.86); opacity:.55 }
  70%{ opacity:0 }
  100%{ transform:scale(1.75); opacity:0 }
}
@keyframes hw-pop{
  0%{ transform:scale(.82) }
  55%{ transform:scale(1.16) }
  100%{ transform:scale(1) }
}
@keyframes hw-shake{
  0%,100%{ transform:translate(0,0) }
  25%{ transform:translate(-3px,1px) }
  50%{ transform:translate(3px,-1px) }
  75%{ transform:translate(-2px,0) }
}

.hw-spark{ pointer-events:none }
.hw-spark-ring{
  fill:none;
  stroke:var(--hw-danger);
  stroke-width:4;
  transform-origin:0 0;
  animation:hw-spark-ring .46s ease-out forwards;
}
.hw-spark-bolt{
  stroke:#ffd0d9;
  stroke-width:3;
  stroke-linecap:round;
  transform-origin:0 0;
  animation:hw-spark-bolt .38s ease-out forwards;
}
@keyframes hw-spark-ring{
  0%{ transform:scale(.55); opacity:1; stroke-width:5 }
  100%{ transform:scale(2.1); opacity:0; stroke-width:1 }
}
@keyframes hw-spark-bolt{
  0%{ opacity:1; stroke-dasharray:0 40; stroke-dashoffset:0 }
  35%{ opacity:1; stroke-dasharray:18 40 }
  100%{ opacity:0; stroke-dasharray:4 40; stroke-dashoffset:-30 }
}

.hw-phase-lost .hw-lattice-live{ animation:none; opacity:.35 }
.hw-phase-won .hw-lattice-live{ stroke:rgba(92,255,157,.22) }
`;
