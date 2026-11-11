import { describe, expect, it } from 'vitest';
import { remainingDraft, routeKey } from './types';

describe('save acknowledgements', () => {
  it('clears only the exact submitted draft', () => {
    expect(remainingDraft('已提交', '已提交')).toBe('');
    expect(remainingDraft('已提交，继续写的新内容', '已提交')).toBe('已提交，继续写的新内容');
  });
  it('keeps project identity distinct from the global capture scope', () => {
    expect(routeKey({ kind: 'project', id: '/notes/项目', title: '项目' })).toBe('/notes/项目');
    expect(routeKey({ kind: 'all', title: '全部记录' })).toBe('all');
  });
});
