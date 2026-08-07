import { useEffect, useRef } from 'react';
import type { NuiMessage } from '@/types';

export type NuiHandler<TData> = (data: TData) => void;

export function useNuiEvent<TData = unknown>(action: string, handler: NuiHandler<TData>): void {
  const handlerRef = useRef<NuiHandler<TData>>(handler);

  useEffect(() => {
    handlerRef.current = handler;
  }, [handler]);

  useEffect(() => {
    const listener = (event: MessageEvent<NuiMessage<TData>>): void => {
      const payload = event.data;

      if (payload === null || typeof payload !== 'object') return;
      if (typeof payload.action !== 'string' || payload.action !== action) return;
      handlerRef.current(payload.data);
    };

    window.addEventListener('message', listener as EventListener);
    return () => {
      window.removeEventListener('message', listener as EventListener);
    };
  }, [action]);
}
