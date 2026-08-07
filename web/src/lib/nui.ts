import type { NuiMessage } from '@/types';

declare global {
  interface Window {

    invokeNative?: unknown;

    GetParentResourceName?: () => string;
  }
}

export const RESOURCE_NAME = 'nexdev_vehkeys';

export function isEnvBrowser(): boolean {
  return typeof window === 'undefined' || window.invokeNative === undefined;
}

const DEV_MOCKS: Readonly<Record<string, unknown>> = {
  nuiReady: true,
  nuiFinish: true,
  nuiCancel: true,
};

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => {
    window.setTimeout(resolve, ms);
  });
}

export async function fetchNui<TResponse = void>(
  event: string,
  data?: unknown,
  mock?: TResponse,
): Promise<TResponse> {
  if (isEnvBrowser()) {

    await sleep(50);
    // eslint-disable-next-line no-console -- dev-only transport tracing
    console.info(`[nui:mock] ${event}`, data ?? {});
    if (mock !== undefined) return mock;
    return (DEV_MOCKS[event] as TResponse | undefined) ?? (undefined as TResponse);
  }

  const response = await fetch(`https://${RESOURCE_NAME}/${event}`, {
    method: 'post',
    headers: { 'Content-Type': 'application/json; charset=UTF-8' },
    body: JSON.stringify(data ?? {}),
  });

  if (!response.ok) {
    throw new Error(`[nui] ${event} failed: ${response.status} ${response.statusText}`);
  }

  const text = await response.text();
  if (text.length === 0) return undefined as TResponse;

  try {
    return JSON.parse(text) as TResponse;
  } catch {

    return undefined as TResponse;
  }
}

export function postNui(event: string, data?: unknown): void {
  void fetchNui(event, data).catch((error: unknown) => {
    // eslint-disable-next-line no-console -- surfacing a broken callback name
    console.error(`[nui] ${event} rejected`, error);
  });
}

export function debugData<TData = unknown>(
  events: ReadonlyArray<NuiMessage<TData>>,
  delayMs = 0,
): void {
  if (!isEnvBrowser()) return;
  for (const event of events) {
    window.setTimeout(() => {
      window.dispatchEvent(new MessageEvent('message', { data: event }));
    }, delayMs);
  }
}
