import type { Payload, Reply } from './types';

declare global {
  interface Window {
    webkit?: { messageHandlers?: { trace?: { postMessage(message: { type: string; payload: Payload }): Promise<Reply> } } };
  }
}

let tail: Promise<unknown> = Promise.resolve();

/** Keep native mutations ordered, including across project changes and save ACKs. */
export function request(type: string, payload: Payload = {}): Promise<Reply> {
  const perform = async (): Promise<Reply> => {
    const handler = window.webkit?.messageHandlers?.trace;
    if (!handler) throw new Error('工作台尚未连接到 Trace。请从 Mac 应用中打开。');
    return handler.postMessage({ type, payload });
  };
  const result = tail.then(perform, perform);
  tail = result.catch(() => undefined);
  return result;
}
