import * as React from 'react';
import Hotwire from './games/Hotwire/Hotwire';
import Lockpick from './games/Lockpick/Lockpick';
import { useKeyPress } from '@/hooks/useKeyPress';
import { useNuiEvent } from '@/hooks/useNuiEvent';
import { applyAccent } from '@/lib/accent';
import { debugData, isEnvBrowser, postNui } from '@/lib/nui';
import type {
  GameStats,
  HotwireConfig,
  LocaleStrings,
  LockpickConfig,
  NuiCloseData,
  NuiOpenData,
  UiOptions,
} from '@/types';

const DEFAULT_UI: UiOptions = {
  showTimer: true,
  showMistakes: true,
  allowEscToCancel: true,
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
    timeLimitMs: 25000,
    mistakesAllowed: 3,
    sweetSpotDeg: 18,
    rotationSpeed: 1,
    seed: 1337,
  },
  ui: DEFAULT_UI,
};

const DEMO_HOTWIRE: NuiOpenData = {
  game: 'hotwire',
  token: 'devdevdevdevdevdevdevdevdevdev02',
  config: {
    steps: 5,
    timeLimitMs: 4500,
    mistakesAllowed: 3,
    seed: 24601,
  },
  ui: DEFAULT_UI,
};

export default function App(): React.JSX.Element {
  const [session, setSession] = React.useState<Session | null>(null);

  const sessionRef = React.useRef<Session | null>(null);
  const settledRef = React.useRef(false);
  sessionRef.current = session;

  useNuiEvent<NuiOpenData>('open', (data) => {
    if (!data || typeof data.token !== 'string' || typeof data.config !== 'object') return;

    // The Lua side sends these top-level, and also nested under locale.ui for
    // backwards compatibility. Read both so neither shape gets ignored.
    const nested = (data.locale as { ui?: Partial<UiOptions> } | undefined)?.ui;
    const ui: UiOptions = { ...DEFAULT_UI, ...(nested ?? {}), ...(data.ui ?? {}) };
    const locale: LocaleStrings = data.locale ?? {};

    applyAccent(ui.accent);

    settledRef.current = false;
    if (data.game === 'lockpick') {
      setSession({ kind: 'lockpick', token: data.token, config: data.config as LockpickConfig, locale, ui });
    } else if (data.game === 'hotwire') {
      setSession({ kind: 'hotwire', token: data.token, config: data.config as HotwireConfig, locale, ui });
    }
  });

  useNuiEvent<NuiCloseData>('close', () => {
    settledRef.current = true;
    setSession(null);
  });

  React.useEffect(() => {
    postNui('nuiReady', {});
  }, []);

  const finish = React.useCallback((stats: GameStats, success: boolean): void => {
    const current = sessionRef.current;
    if (!current || settledRef.current) return;
    settledRef.current = true;
    setSession(null);
    postNui('nuiFinish', {
      token: current.token,
      success,
      stats: {
        durationMs: Math.max(0, Math.round(stats.durationMs)),
        mistakes: Math.max(0, Math.trunc(stats.mistakes)),
        progress: Math.min(1, Math.max(0, stats.progress)),
      },
    });
  }, []);

  const cancel = React.useCallback((): void => {
    const current = sessionRef.current;
    if (!current || settledRef.current) return;
    settledRef.current = true;
    setSession(null);
    postNui('nuiCancel', { token: current.token });
  }, []);

  useKeyPress('Escape', {
    onDown: cancel,
    preventDefault: true,
    disabled: session === null || !session.ui.allowEscToCancel,
  });

  return (
    <>
      {/*
       * Dev harness only. In game the page must paint nothing at all, so this
       * stand-in for the world behind the UI never renders inside FiveM.
       */}
      {isEnvBrowser() ? (
        <div className="pointer-events-none fixed inset-0 bg-neutral-900" style={{ zIndex: -1 }} />
      ) : null}

      {session ? (
        <div className="fixed inset-0 grid place-items-center">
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
        </div>
      ) : null}

      {isEnvBrowser() ? (
        <div className="fixed bottom-4 left-4 flex gap-2">
          <button
            type="button"
            onClick={() => debugData<NuiOpenData>([{ action: 'open', data: DEMO_LOCKPICK }])}
            className="rounded border border-white/15 bg-slate-900 px-2.5 py-1 text-xs text-slate-300"
          >
            Lockpick
          </button>
          <button
            type="button"
            onClick={() => debugData<NuiOpenData>([{ action: 'open', data: DEMO_HOTWIRE }])}
            className="rounded border border-white/15 bg-slate-900 px-2.5 py-1 text-xs text-slate-300"
          >
            Hotwire
          </button>
        </div>
      ) : null}
    </>
  );
}
