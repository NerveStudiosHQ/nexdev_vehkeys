import * as React from 'react';
import { AnimatePresence, motion } from 'framer-motion';
import Hotwire from './games/Hotwire/Hotwire';
import Lockpick from './games/Lockpick/Lockpick';
import { useKeyPress } from '@/hooks/useKeyPress';
import { useNuiEvent } from '@/hooks/useNuiEvent';
import { debugData, isEnvBrowser, postNui } from '@/lib/nui';
import type {
  GameStats,
  HotwireConfig,
  LocaleStrings,
  LockpickConfig,
  NuiCloseData,
  NuiMessage,
  NuiOpenData,
  UiOptions,
} from '@/types';

const DEFAULT_UI: UiOptions = {
  showTimer: true,
  showMistakes: true,
  allowEscToCancel: true,
  blurBackground: false,
  soundEnabled: true,
  soundVolume: 0.4,
};

const DEFAULT_LOCALE: LocaleStrings = {
  ui_lockpick_title: 'Lockpick',
  ui_lockpick_subtitle: 'Set every pin before the tension slips',
  ui_lockpick_hint: 'Press SPACE when the pointer crosses the lit arc',
  ui_lockpick_jammed: 'Pick slipped — reset the tension',
  ui_hotwire_title: 'Hotwire',
  ui_hotwire_subtitle: 'Repeat the ignition sequence',
  ui_hotwire_hint: 'Click the nodes, or press the key shown on each one',
  ui_hotwire_hint_preview: 'Trace the current — memorise the wire path',
  ui_cancel: 'Cancel',
  ui_progress: 'Progress',
  ui_mistakes: 'Mistakes',
  ui_time: 'Time',
  ui_success: 'Success',
  ui_failed: 'Failed',
  ui_pins: 'Pins',
  ui_sequence: 'Sequence',
  ui_esc_to_cancel: 'ESC to abort',
};

interface SessionBase {
  token: string;
  locale: LocaleStrings;
  ui: UiOptions;
}

type Session =
  | (SessionBase & { kind: 'lockpick'; config: LockpickConfig })
  | (SessionBase & { kind: 'hotwire'; config: HotwireConfig });

const DEMO_LOCKPICK: NuiOpenData = {
  game: 'lockpick',
  token: 'devdevdevdevdevdevdevdevdevdev01',
  config: {
    pins: 5,
    timeLimitMs: 22000,
    mistakesAllowed: 3,
    sweetSpotDeg: 18,
    rotationSpeed: 1.15,
    seed: 1337,
    jitter: true,
  },
  locale: DEFAULT_LOCALE,
  ui: DEFAULT_UI,
};

const DEMO_HOTWIRE: NuiOpenData = {
  game: 'hotwire',
  token: 'devdevdevdevdevdevdevdevdevdev02',
  config: {
    rows: 4,
    columns: 4,
    sequenceLength: 5,
    timeLimitMs: 26000,
    mistakesAllowed: 3,
    flowSpeed: 1.1,
    seed: 24601,
    decoys: 3,
  },
  locale: DEFAULT_LOCALE,
  ui: DEFAULT_UI,
};

const DEV_AUTO_OPEN_MS = 300;

const DEV_REPLAY_MS = 900;

function openDemo(payload: NuiOpenData): void {
  debugData<NuiOpenData>([{ action: 'open', data: payload }]);
}

function extractUi(data: NuiOpenData): UiOptions {
  const nested = data.locale as Record<string, unknown> | undefined;
  const nestedUi = nested?.['ui'];
  const merged: Partial<UiOptions> = {
    ...(typeof nestedUi === 'object' && nestedUi !== null ? (nestedUi as Partial<UiOptions>) : {}),
    ...(data.ui ?? {}),
  };
  return { ...DEFAULT_UI, ...merged };
}

export default function App(): React.JSX.Element {
  const [session, setSession] = React.useState<Session | null>(null);
  const [open, setOpen] = React.useState(false);

  const sessionRef = React.useRef<Session | null>(null);
  const settledRef = React.useRef(false);
  const lastDemoRef = React.useRef<NuiOpenData>(DEMO_LOCKPICK);
  const replayTimerRef = React.useRef<number | null>(null);

  sessionRef.current = session;

  const scheduleDevReplay = React.useCallback((): void => {
    if (!isEnvBrowser()) return;
    if (replayTimerRef.current !== null) window.clearTimeout(replayTimerRef.current);
    replayTimerRef.current = window.setTimeout(() => {
      replayTimerRef.current = null;
      openDemo(lastDemoRef.current);
    }, DEV_REPLAY_MS);
  }, []);

  useNuiEvent<NuiOpenData>('open', (data) => {

    if (!data || typeof data.token !== 'string' || typeof data.config !== 'object') return;

    const ui = extractUi(data);
    const locale: LocaleStrings = { ...DEFAULT_LOCALE, ...(data.locale ?? {}) };

    settledRef.current = false;
    if (data.game === 'lockpick') {
      setSession({
        kind: 'lockpick',
        token: data.token,
        config: data.config as LockpickConfig,
        locale,
        ui,
      });
    } else if (data.game === 'hotwire') {
      setSession({
        kind: 'hotwire',
        token: data.token,
        config: data.config as HotwireConfig,
        locale,
        ui,
      });
    } else {
      return;
    }
    setOpen(true);
  });

  useNuiEvent<NuiCloseData>('close', () => {

    settledRef.current = true;
    setOpen(false);
    scheduleDevReplay();
  });

  React.useEffect(() => {
    postNui('nuiReady', {});
  }, []);

  React.useEffect(() => {
    if (!isEnvBrowser()) return undefined;
    const id = window.setTimeout(() => openDemo(lastDemoRef.current), DEV_AUTO_OPEN_MS);
    return () => window.clearTimeout(id);
  }, []);

  React.useEffect(
    () => () => {
      if (replayTimerRef.current !== null) window.clearTimeout(replayTimerRef.current);
    },
    [],
  );

  const finish = React.useCallback(
    (stats: GameStats, success: boolean): void => {
      const current = sessionRef.current;
      if (!current || settledRef.current) return;
      settledRef.current = true;
      setOpen(false);
      postNui('nuiFinish', {
        token: current.token,
        success,
        stats: {
          durationMs: Math.max(0, Math.round(stats.durationMs)),
          mistakes: Math.max(0, Math.trunc(stats.mistakes)),
          progress: Math.min(1, Math.max(0, stats.progress)),
        },
      });
      scheduleDevReplay();
    },
    [scheduleDevReplay],
  );

  const cancel = React.useCallback((): void => {
    const current = sessionRef.current;
    if (!current || settledRef.current) return;
    settledRef.current = true;
    setOpen(false);
    postNui('nuiCancel', { token: current.token });
    scheduleDevReplay();
  }, [scheduleDevReplay]);

  const escapeDisabled = !open || session === null || !session.ui.allowEscToCancel;
  useKeyPress('Escape', { onDown: cancel, preventDefault: true, disabled: escapeDisabled });

  const showDevBar = isEnvBrowser();

  return (
    <>
      <AnimatePresence>
        {open && session ? (
          <motion.div
            key="nex-overlay"
            className="nex-scrim pointer-events-none fixed inset-0 z-10 grid place-items-center"
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={{ duration: 0.2, ease: 'easeOut' }}
          >
            {session.kind === 'lockpick' ? (
              <Lockpick
                key={session.token}
                config={session.config}
                locale={session.locale}
                ui={session.ui}
                onFinish={finish}
                onCancel={cancel}
              />
            ) : (
              <Hotwire
                key={session.token}
                config={session.config}
                locale={session.locale}
                ui={session.ui}
                onFinish={finish}
                onCancel={cancel}
              />
            )}
          </motion.div>
        ) : null}
      </AnimatePresence>

      {showDevBar ? (
        <DevBar
          onLockpick={() => {
            lastDemoRef.current = DEMO_LOCKPICK;
            openDemo(DEMO_LOCKPICK);
          }}
          onHotwire={() => {
            lastDemoRef.current = DEMO_HOTWIRE;
            openDemo(DEMO_HOTWIRE);
          }}
        />
      ) : null}
    </>
  );
}

function DevBar({
  onLockpick,
  onHotwire,
}: {
  onLockpick: () => void;
  onHotwire: () => void;
}): React.JSX.Element {
  return (
    <div className="fixed bottom-4 left-4 z-50 flex items-center gap-2 rounded-md border border-rim/[0.08] bg-card/90 p-2 shadow-panel">
      <span className="nex-label px-1">Dev</span>
      <button
        type="button"
        onClick={onLockpick}
        className="nex-raised rounded-sm px-2.5 py-1 text-xs font-medium text-foreground transition-colors hover:text-neon"
      >
        Lockpick
      </button>
      <button
        type="button"
        onClick={onHotwire}
        className="nex-raised rounded-sm px-2.5 py-1 text-xs font-medium text-foreground transition-colors hover:text-neon"
      >
        Hotwire
      </button>
    </div>
  );
}

export type { Session };
export { DEFAULT_LOCALE, DEFAULT_UI };
export type AppNuiMessage = NuiMessage<NuiOpenData | NuiCloseData>;
