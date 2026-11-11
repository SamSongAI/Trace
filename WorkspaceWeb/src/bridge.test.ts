import { beforeEach, describe, expect, it, vi } from 'vitest';

function deferred<T>() {
  let resolve!: (value: T) => void;
  let reject!: (error: Error) => void;
  const promise = new Promise<T>((yes, no) => { resolve = yes; reject = no; });
  return { promise, resolve, reject };
}

beforeEach(() => { vi.resetModules(); });

describe('native command ordering', () => {
  it('does not navigate until the pending draft write is acknowledged', async () => {
    const draft = deferred<{ ok: boolean }>();
    const calls: string[] = [];
    vi.stubGlobal('window', { webkit: { messageHandlers: { trace: { postMessage: ({ type }: { type: string }) => {
      calls.push(type);
      return type === 'updateDraft' ? draft.promise : Promise.resolve({ ok: true });
    } } } } });
    const { request } = await import('./bridge');
    const pending = request('updateDraft', { text: '尚未确认的草稿', routeID: '/notes/项目A' });
    const navigation = request('navigate', { kind: 'project', id: '/notes/项目B' });
    await Promise.resolve(); await Promise.resolve();
    expect(calls).toEqual(['updateDraft']);
    draft.resolve({ ok: true });
    await pending; await navigation;
    expect(calls).toEqual(['updateDraft', 'navigate']);
  });

  it('allows retry after the bridge rejects a command', async () => {
    const postMessage = vi.fn().mockRejectedValueOnce(new Error('Web 进程中断')).mockResolvedValueOnce({ ok: true });
    vi.stubGlobal('window', { webkit: { messageHandlers: { trace: { postMessage } } } });
    const { request } = await import('./bridge');
    await expect(request('createRecord', { text: '保留这条记录' })).rejects.toThrow('Web 进程中断');
    await expect(request('bootstrap')).resolves.toEqual({ ok: true });
    expect(postMessage).toHaveBeenCalledTimes(2);
  });

  it('never reports success when opened outside the Mac app', async () => {
    vi.stubGlobal('window', {});
    const { request } = await import('./bridge');
    await expect(request('createRecord', { text: '没有原生连接' })).rejects.toThrow('尚未连接');
  });
});
