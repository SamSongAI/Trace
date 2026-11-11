import { describe, expect, it } from 'vitest';
import { creationDirectory, documentPresentation, remainingDraft, routeKey, visibleDocumentBody, type DocumentState } from './types';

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

describe('file tree creation targets', () => {
  it('creates beside the selected file rather than inside a file path', () => {
    expect(creationDirectory({ kind: 'document', id: '/notes/Trace/想法.md', title: '想法.md' }, '/notes', '我的笔记')).toEqual({ id: '/notes/Trace', name: 'Trace' });
    expect(creationDirectory({ kind: 'document', id: '/notes/想法.md', title: '想法.md' }, '/notes', '我的笔记')).toEqual({ id: '/notes', name: '笔记库' });
  });

  it('uses the actual selected folder or root independently from selected records', () => {
    expect(creationDirectory({ kind: 'project', id: '/notes/Trace/设计', title: '设计' }, '/notes', '我的笔记')).toEqual({ id: '/notes/Trace/设计', name: 'Trace/设计' });
    expect(creationDirectory({ kind: 'all', title: '全部记录' }, '/notes', '我的笔记')).toEqual({ id: '/notes', name: '笔记库' });
    expect(creationDirectory({ kind: 'inbox', title: '随手记' }, '/notes', '我的笔记')).toEqual({ id: '/notes', name: '笔记库' });
  });

  it('uses the native management target so daily files cannot create hidden tree entries', () => {
    expect(creationDirectory({ kind: 'document', id: '/notes/Daily/2026-11-11.md', title: '2026-11-11.md' }, '/notes', '我的笔记', '/notes')).toEqual({ id: '/notes', name: '笔记库' });
    expect(creationDirectory({ kind: 'document', id: '/notes/Trace/记录.md', title: '记录.md' }, '/notes', '我的笔记', '/notes/Trace')).toEqual({ id: '/notes/Trace', name: 'Trace' });
  });
});

describe('record container heading presentation', () => {
  const file = { name: '记录.md', relativePath: 'Trace/记录.md' };

  it('hides a lone filename or parent heading only when timed records exist', () => {
    expect(visibleDocumentBody('# Trace\n\n', file, 2)).toBe('');
    expect(visibleDocumentBody('# 记录', file, 1)).toBe('');
    expect(visibleDocumentBody('# Trace', file, 0)).toBe('# Trace');
    expect(visibleDocumentBody('# 不同的文章标题', file, 2)).toBe('# 不同的文章标题');
  });

  it('keeps article text and frontmatter intact even when records follow', () => {
    const article = '# Trace\n\n这是真实正文。';
    const frontmatter = '---\ntitle: Trace\n---\n# Trace';
    expect(visibleDocumentBody(article, file, 3)).toBe(article);
    expect(visibleDocumentBody(frontmatter, file, 3)).toBe(frontmatter);
    expect(visibleDocumentBody('#\nTrace', file, 3)).toBe('#\nTrace');
  });
});

describe('document record containers', () => {
  const file: DocumentState = { id: '/notes/项目/想法.md', name: '想法.md', text: '原文', hasChanges: false, conflict: false, viewMode: 'records' };

  it('opens a selected Markdown file in the record flow by default', () => {
    expect(documentPresentation(file)).toBe('records');
    expect(documentPresentation(undefined)).toBe('records');
    expect(routeKey({ kind: 'document', id: file.id, title: file.name })).toBe(file.id);
  });

  it('requires explicit source mode without changing the file or capture identity', () => {
    const source = { ...file, viewMode: 'source' as const };
    expect(documentPresentation(source)).toBe('source');
    expect(source.id).toBe(file.id);
    expect(documentPresentation({ ...source, viewMode: 'records' })).toBe('records');
  });
});
