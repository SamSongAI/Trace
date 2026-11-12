import { useCallback, useEffect, useRef, useState, type CSSProperties, type ReactNode } from 'react';
import { Button } from '@base-ui/react/button';
import { Collapsible } from '@base-ui/react/collapsible';
import { ContextMenu } from '@base-ui/react/context-menu';
import { Dialog } from '@base-ui/react/dialog';
import { Menu } from '@base-ui/react/menu';
import { Popover } from '@base-ui/react/popover';
import { ArrowLeft, ArrowUp, Check, ChevronDown, ChevronRight, Copy, FileCode2, FileText, Folder as FolderIcon, FolderOpen, Inbox, Layers, MessageSquare, Plus, Search, MoreHorizontal, Square, X } from 'lucide-react';
import Markdown from 'react-markdown';
import remarkGfm from 'remark-gfm';
import { Editor, type EditorHandle } from './Editor';
import { request } from './bridge';
import { creationDirectory, documentPresentation, remainingDraft, routeKey, visibleDocumentBody, type FileItem, type Folder, type Payload, type RecordItem, type Reply, type Route, type Snapshot } from './types';

function IconButton({ label, children, onClick, disabled = false }: { label: string; children: ReactNode; onClick(): void; disabled?: boolean }) {
  return <Button className="icon-button" aria-label={label} title={label} onClick={onClick} disabled={disabled}>{children}</Button>;
}

type SelectedText = { recordID?: string; text: string; rect: DOMRect };
type PendingDraft = { text: string; routeID: string; scopeID: string; seq: number };
type EntryAction = { type: 'createDocument' | 'createFolder' | 'renameEntry'; parentID?: string; id?: string; targetName: string; initialName?: string; isFile?: boolean; requestID: string };
type OpenEntryAction = (action: Omit<EntryAction, 'requestID'>) => void;

export function App() {
  const [snapshot, setSnapshot] = useState<Snapshot | null>(null);
  const stateRef = useRef<Snapshot | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [draft, setDraft] = useState('');
  const draftRef = useRef('');
  const [documentText, setDocumentText] = useState('');
  const documentRef = useRef('');
  const [piDraft, setPiDraft] = useState('');
  const piRef = useRef('');
  const [query, setQuery] = useState('');
  const [saving, setSaving] = useState(false);
  const [navigating, setNavigating] = useState(false);
  const navigationRef = useRef(false);
  const sequence = useRef(0);
  const [trashOpen, setTrashOpen] = useState(false);
  const [undoID, setUndoID] = useState<string | null>(null);
  const [expandedRecords, setExpandedRecords] = useState<Set<string>>(new Set());
  const [scrollTarget, setScrollTarget] = useState<string | null>(null);
  const [searchReturn, setSearchReturn] = useState<{ query: string; route: Route; top: number; limit: number } | null>(null);
  const [saved, setSaved] = useState(false);
  const [editing, setEditing] = useState<RecordItem | null>(null);
  const [editText, setEditText] = useState('');
  const [selection, setSelection] = useState<SelectedText | null>(null);
  const [entryAction, setEntryAction] = useState<EntryAction | null>(null);
  const [entryName, setEntryName] = useState('');
  const [entryError, setEntryError] = useState<string | null>(null);
  const entryInput = useRef<HTMLInputElement>(null);
  const [expanded, setExpanded] = useState<Set<string>>(new Set());
  const [limit, setLimit] = useState(40);
  const [sidebarVisible, setSidebarVisible] = useState(true);
  const [piVisible, setPiVisible] = useState(false);
  const composer = useRef<EditorHandle>(null);
  const documentEditor = useRef<EditorHandle>(null);
  const piEditor = useRef<EditorHandle>(null);
  const search = useRef<HTMLInputElement>(null);
  const pendingDraft = useRef<PendingDraft | null>(null);
  const draftTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const scopeRef = useRef('');
  const documentIDRef = useRef<string | undefined>(undefined);
  const piScopeRef = useRef('');
  const contentScroll = useRef<HTMLDivElement>(null);
  const piScroll = useRef<HTMLDivElement>(null);
  const queryTimer = useRef<ReturnType<typeof setTimeout> | null>(null);

  const accept = useCallback((next: Snapshot) => {
    if (stateRef.current && next.revision < stateRef.current.revision) return;
    const identity = `${next.scopeID ?? next.workspaceName}|${routeKey(next.route)}`;
    if (scopeRef.current !== identity) {
      scopeRef.current = identity;
      draftRef.current = next.draft;
      setDraft(next.draft);
      setEditing(null); setSelection(null); setLimit(40);
      setQuery(next.query);
      contentScroll.current?.scrollTo({ top: 0 });
    }
    if (documentIDRef.current !== next.document?.id) {
      documentIDRef.current = next.document?.id;
      documentRef.current = next.document?.text ?? '';
      setDocumentText(next.document?.text ?? '');
    }
    const piScope = `${next.scopeID ?? ''}|${next.pi?.conversationID ?? ''}`;
    if (piScopeRef.current !== piScope) {
      piScopeRef.current = piScope;
      piRef.current = next.pi?.draft ?? '';
      setPiDraft(next.pi?.draft ?? '');
    }
    stateRef.current = next;
    setSnapshot(next);
    setSidebarVisible(next.sidebarVisible ?? true);
    setPiVisible(next.piVisible ?? false);
    if (next.expandedFolders) setExpanded(new Set(next.expandedFolders));
  }, []);

  const invoke = useCallback(async (type: string, payload: Payload = {}): Promise<Reply> => {
    try {
      const current = stateRef.current;
      const reply = await request(type, {
        routeID: current ? routeKey(current.route) : undefined,
        scopeID: current?.scopeID,
        conversationID: current?.pi?.conversationID,
        seq: ++sequence.current,
        ...payload,
      });
      if (reply.state) accept(reply.state);
      if (!reply.ok) setError(reply.error ?? '操作未完成，请重试。');
      return reply;
    } catch (failure) {
      const message = failure instanceof Error ? failure.message : '连接中断，请重新打开工作台。';
      setError(message);
      return { ok: false, error: message };
    }
  }, [accept]);

  useEffect(() => {
    const receive = (event: Event) => accept((event as CustomEvent<Snapshot>).detail);
    window.addEventListener('trace:state', receive);
    void invoke('bootstrap');
    return () => window.removeEventListener('trace:state', receive);
  }, [accept, invoke]);

  const flushDraft = useCallback(async () => {
    if (draftTimer.current) clearTimeout(draftTimer.current);
    draftTimer.current = null;
    const pending = pendingDraft.current;
    pendingDraft.current = null;
    return pending ? invoke('updateDraft', pending) : { ok: true };
  }, [invoke]);

  const changeDraft = (text: string) => {
    draftRef.current = text; setDraft(text); setSaved(false); setError(null);
    const state = stateRef.current;
    if (!state) return;
    pendingDraft.current = { text, routeID: routeKey(state.route), scopeID: state.scopeID, seq: ++sequence.current };
    if (draftTimer.current) clearTimeout(draftTimer.current);
    draftTimer.current = setTimeout(() => { void flushDraft(); }, 150);
  };

  const navigate = async (route: Pick<Route, 'kind' | 'id'>) => {
    if (navigationRef.current) return;
    navigationRef.current = true; setNavigating(true);
    if (queryTimer.current) clearTimeout(queryTimer.current);
    try {
      const flushed = await flushDraft();
      if (!flushed.ok) return;
      setError(null); setQuery('');
      return await invoke('navigate', route);
    } finally { navigationRef.current = false; setNavigating(false); }
  };

  const saveRecord = async () => {
    const state = stateRef.current;
    if (!state || saving || navigationRef.current || !draftRef.current.trim()) return;
    const submitted = draftRef.current;
    const identity = scopeRef.current;
    const routeID = routeKey(state.route);
    setSaving(true); setError(null);
    const flushed = await flushDraft();
    if (!flushed.ok) { setSaving(false); return; }
    const reply = await invoke('createRecord', { text: submitted, routeID, scopeID: state.scopeID, requestID: makeRequestID() });
    if (reply.ok && scopeRef.current === identity) {
      const next = remainingDraft(draftRef.current, submitted);
      draftRef.current = next; setDraft(next);
      pendingDraft.current = { text: next, routeID, scopeID: state.scopeID, seq: ++sequence.current };
      await flushDraft();
      setSaved(true);
      setTimeout(() => setSaved(false), 1600);
      contentScroll.current?.scrollTo({ top: 0, behavior: 'smooth' });
    }
    setSaving(false);
    composer.current?.focus();
  };

  const openDocument = async (id: string) => {
    if (navigationRef.current) return;
    navigationRef.current = true; setNavigating(true);
    if (queryTimer.current) clearTimeout(queryTimer.current);
    try {
      if (!(await flushDraft()).ok) return;
      setError(null); setQuery('');
      const reply = await invoke('openDocument', { id });
      if (reply.ok && reply.state?.document) {
        documentRef.current = reply.state.document.text;
        setDocumentText(reply.state.document.text);
      }
      return reply;
    } finally { navigationRef.current = false; setNavigating(false); }
  };

  const transition = async (type: string, payload: Payload = {}): Promise<Reply> => {
    if (navigationRef.current) return { ok: false };
    navigationRef.current = true; setNavigating(true);
    if (queryTimer.current) clearTimeout(queryTimer.current);
    try {
      const flushed = await flushDraft();
      if (!flushed.ok) return flushed;
      return await invoke(type, payload);
    } finally { navigationRef.current = false; setNavigating(false); }
  };

  const removeRecord = async (record: RecordItem) => {
    const previous = new Set(stateRef.current?.trash?.map(item => item.id));
    const reply = await transition('deleteRecord', { id: record.id });
    if (reply.ok) { setUndoID(reply.state?.trash?.find(item => !previous.has(item.id))?.id ?? null); setSelection(null); }
  };
  const restoreRecord = async (id: string) => {
    const reply = await transition('restoreRecord', { id });
    if (reply.ok) setUndoID(null);
  };
  const locateRecord = async (record: RecordItem) => {
    if (!snapshot) return;
    const back = { query, route: snapshot.route, top: contentScroll.current?.scrollTop ?? 0, limit };
    const reply = await transition('locateRecord', { id: record.id });
    if (reply.ok) {
      setSearchReturn(back); setQuery(''); setLimit(reply.state?.records.length ?? 40);
      const id = reply.state?.selectedRecordID;
      if (id) { setExpandedRecords(current => new Set(current).add(id)); setScrollTarget(id); }
    }
  };
  const returnToSearch = async () => {
    if (!searchReturn) return;
    const back = searchReturn;
    const navigation = back.route.kind === 'document' && back.route.id ? await openDocument(back.route.id) : await navigate(back.route);
    if (!navigation?.ok) return;
    const reply = await invoke('search', { query: back.query, limit: back.limit });
    if (reply.ok) { setQuery(back.query); setLimit(back.limit); setSearchReturn(null); requestAnimationFrame(() => contentScroll.current?.scrollTo({ top: back.top })); }
  };
  useEffect(() => {
    if (!scrollTarget) return;
    const frame = requestAnimationFrame(() => {
      const element = contentScroll.current?.querySelector(`[data-record-id="${CSS.escape(scrollTarget)}"]`);
      if (element) { element.scrollIntoView({ block: 'center' }); setScrollTarget(null); }
    });
    return () => cancelAnimationFrame(frame);
  }, [scrollTarget, snapshot, limit]);

  const setDocumentView = async (mode: 'records' | 'source') => {
    setSelection(null);
    const reply = await transition('setDocumentView', { mode });
    if (reply.ok && reply.state?.document && mode === 'source') {
      documentRef.current = reply.state.document.text;
      setDocumentText(reply.state.document.text);
      requestAnimationFrame(() => documentEditor.current?.focus());
    }
  };

  const openEntryDialog: OpenEntryAction = action => {
    if (navigationRef.current) return;
    setEntryName(action.initialName ?? ''); setEntryError(null); setError(null);
    setEntryAction({ ...action, requestID: makeRequestID() });
    setSelection(null);
  };

  const submitEntry = async () => {
    if (!entryAction || navigationRef.current || !entryName.trim()) return;
    setEntryError(null);
    const reply = await transition(entryAction.type, {
      parentID: entryAction.parentID,
      id: entryAction.id,
      name: entryName,
      requestID: entryAction.requestID,
    });
    if (reply.ok) setEntryAction(null);
    else { setEntryError(reply.error ?? '未能完成，请重试。'); setError(null); }
  };

  const changeDocument = (text: string) => {
    documentRef.current = text; setDocumentText(text); setError(null);
    if (stateRef.current?.document) void invoke('updateDocument', { id: stateRef.current.document.id, text });
  };

  const saveDocument = async () => {
    const doc = stateRef.current?.document;
    if (!doc || saving || navigationRef.current) return;
    setSaving(true); setError(null);
    await invoke('saveDocument', { id: doc.id, text: documentRef.current });
    setSaving(false);
  };

  const setVisibility = (part: 'sidebarVisible' | 'piVisible', visible: boolean) => {
    if (part === 'sidebarVisible') setSidebarVisible(visible); else setPiVisible(visible);
    void invoke('setVisibility', { [part]: visible });
  };

  const changeExpanded: React.Dispatch<React.SetStateAction<Set<string>>> = value => {
    const next = typeof value === 'function' ? value(expanded) : value;
    setExpanded(next);
    void invoke('setExpandedFolders', { ids: [...next] });
  };

  useEffect(() => {
    const onCommand = (event: Event) => {
      const type = (event as CustomEvent<{ type: string }>).detail.type;
      if (type === 'focusSearch') { setVisibility('sidebarVisible', true); requestAnimationFrame(() => search.current?.focus()); }
      if (type === 'toggleSidebar') setVisibility('sidebarVisible', !stateRef.current?.sidebarVisible);
      if (type === 'togglePi') setVisibility('piVisible', !stateRef.current?.piVisible);
    };
    window.addEventListener('trace:command', onCommand);
    return () => window.removeEventListener('trace:command', onCommand);
  });

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.isComposing || event.keyCode === 229) return;
      if ((event.metaKey || event.ctrlKey) && ['k', 'f'].includes(event.key.toLowerCase())) {
        event.preventDefault(); setVisibility('sidebarVisible', true);
        requestAnimationFrame(() => search.current?.focus());
      }
      if (event.key === 'Escape') setSelection(null);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  });

  const sendPi = async () => {
    if (!piRef.current.trim() || stateRef.current?.pi?.isRunning || navigationRef.current) return;
    const text = piRef.current;
    const scope = piScopeRef.current;
    const reply = await invoke('sendPi', { text, scopeID: stateRef.current?.scopeID });
    if (reply.ok && piScopeRef.current === scope) {
      const next = remainingDraft(piRef.current, text);
      piRef.current = next; setPiDraft(next);
    }
    piEditor.current?.focus();
  };

  useEffect(() => {
    if (piScroll.current) piScroll.current.scrollTop = piScroll.current.scrollHeight;
  }, [snapshot?.pi?.messages, snapshot?.pi?.activity]);

  useEffect(() => {
    for (const [name, value] of Object.entries(snapshot?.theme ?? {})) document.documentElement.style.setProperty(name, value);
  }, [snapshot?.theme]);

  const captureSelection = (recordID?: string) => {
    const selected = window.getSelection();
    const text = selected?.toString().trim();
    if (!selected || !text || !selected.rangeCount) { setSelection(null); return; }
    const range = selected.getRangeAt(0);
    const start = range.startContainer.parentElement?.closest('[data-record-id]');
    const end = range.endContainer.parentElement?.closest('[data-record-id]');
    if (recordID && (start?.getAttribute('data-record-id') !== recordID || end !== start)) return;
    setSelection({ recordID, text, rect: range.getBoundingClientRect() });
  };

  const addSelectedContext = async () => {
    if (!selection) return;
    const reply = await invoke('addContext', { recordID: selection.recordID, text: selection.text });
    if (reply.ok) {
      setVisibility('piVisible', true); setSelection(null); window.getSelection()?.removeAllRanges();
      requestAnimationFrame(() => piEditor.current?.focus());
    }
  };

  const startEdit = (record: RecordItem) => {
    if (!record.editable || navigationRef.current || saving) return;
    setEditing(record); setEditText(record.draftText ?? record.text); setSelection(null); setError(null);
    window.getSelection()?.removeAllRanges();
  };
  const saveEdit = async () => {
    if (!editing || saving) return;
    setSaving(true);
    const reply = await invoke('editRecord', { id: editing.id, text: editText });
    if (reply.ok) setEditing(null);
    setSaving(false);
  };

  if (!snapshot) return <div className="connection-screen">{error ? <><p role="alert">{error}</p><Button className="button secondary" onClick={() => { setError(null); void invoke('bootstrap'); }}>重新连接</Button></> : <span className="loading-dot" aria-label="正在打开笔记库" />}</div>;

  const theme = snapshot.theme as CSSProperties | undefined;
  const shownError = error ?? snapshot.error;
  const route = snapshot.route;
  const pi = snapshot.pi ?? { draft: '', messages: [], context: [], isRunning: false };
  const isDocument = !!snapshot.document;
  const isSource = documentPresentation(snapshot.document) === 'source';
  const documentBody = visibleDocumentBody(snapshot.documentBody, snapshot.document, snapshot.recordCount);
  const creationTarget = creationDirectory(snapshot.rootDirectoryID);
  const entryTitle = entryAction?.type === 'renameEntry' ? '重命名' : entryAction?.type === 'createDocument' ? '新建文档' : entryAction?.parentID === snapshot.rootDirectoryID ? '新建项目' : '新建子文件夹';

  return <div className={`workspace ${sidebarVisible ? '' : 'sidebar-hidden'} ${piVisible ? 'pi-open' : ''}`} style={theme}>
    {sidebarVisible && <aside className="sidebar" aria-label="笔记库导航">
      <Menu.Root><Menu.Trigger className="library-button" disabled={navigating}>
        <FolderOpen size={17} /><span>{snapshot.workspaceName || '选择笔记库'}</span><ChevronDown size={13} />
      </Menu.Trigger><Menu.Portal><Menu.Positioner className="menu-positioner" align="start"><Menu.Popup className="menu-popup">
        <Menu.Item className="menu-item" onClick={() => void transition('chooseLibrary')}>打开其他笔记库…</Menu.Item>
        <Menu.Item className="menu-item" disabled={!snapshot.hasLibrary} onClick={() => void invoke('revealInFinder', { id: snapshot.rootDirectoryID })}>在 Finder 中显示</Menu.Item>
      </Menu.Popup></Menu.Positioner></Menu.Portal></Menu.Root>
      <div className="search-field"><Search size={15} /><input ref={search} value={query} placeholder="搜索" aria-label="搜索整个笔记库" onChange={event => {
        const value = event.target.value; setQuery(value); setLimit(40);
        if (queryTimer.current) clearTimeout(queryTimer.current);
        queryTimer.current = setTimeout(() => { void invoke('search', { query: value }); }, 160);
      }} />{query ? <IconButton label="清除搜索" onClick={() => { if (queryTimer.current) clearTimeout(queryTimer.current); setQuery(''); void invoke('search', { query: '' }); }}><X size={12} /></IconButton> : <kbd>⌘K</kbd>}</div>
      <nav className="primary-nav">
        <Button className={`nav-row ${route.kind === 'all' && !isDocument ? 'active' : ''}`} onClick={() => void navigate({ kind: 'all' })}><Layers size={16} /><span>全部记录</span></Button>
        <Button className={`nav-row ${route.kind === 'inbox' && !isDocument ? 'active' : ''}`} onClick={() => void navigate({ kind: 'inbox' })}><Inbox size={16} /><span>随手记</span></Button>
      </nav>
      <div className="section-title"><span>项目</span><Menu.Root>
        <Menu.Trigger className="icon-button" aria-label="在根目录新建" title="在根目录新建" disabled={navigating || !snapshot.hasLibrary}><Plus size={15} /></Menu.Trigger>
        <Menu.Portal><Menu.Positioner className="menu-positioner" side="bottom" align="start" sideOffset={5}><Menu.Popup className="menu-popup">
          <Menu.Item className="menu-item" onClick={() => openEntryDialog({ type: 'createDocument', parentID: creationTarget.id, targetName: creationTarget.name, isFile: true })}><FileText size={14} />新建文档</Menu.Item>
          <Menu.Item className="menu-item" onClick={() => openEntryDialog({ type: 'createFolder', parentID: creationTarget.id, targetName: creationTarget.name })}><FolderIcon size={14} />新建项目</Menu.Item>
        </Menu.Popup></Menu.Positioner></Menu.Portal>
      </Menu.Root></div>
      <div className="folder-scroll">
        {snapshot.folders.map(folder => <FolderRow key={folder.id} folder={folder} route={route} originID={snapshot.originFolderID} expanded={expanded} setExpanded={changeExpanded} onNavigate={id => void navigate({ kind: 'project', id })} onDocument={id => void openDocument(id)} onReveal={id => void invoke('revealInFinder', { id })} onEntryAction={openEntryDialog} />)}
        {snapshot.documents.map(file => <FileRow key={file.id} file={file} route={route} onDocument={id => void openDocument(id)} onReveal={id => void invoke('revealInFinder', { id })} onEntryAction={openEntryDialog} />)}
      </div>
      <Button className="nav-row" onClick={() => void invoke('loadTrash').then(reply => { if (reply.ok) setTrashOpen(true); })}>回收站</Button>
    </aside>}

    <main className="main-column">
      <header className="content-header">
        <div className="breadcrumb"><span>{snapshot.workspaceName}</span><span className="slash">/</span><span>{query ? '搜索' : snapshot.document?.relativePath ?? snapshot.document?.name ?? route.title}</span></div>
        <div className="header-actions">
          {isSource && <><IconButton label="返回记录" disabled={navigating} onClick={() => void setDocumentView('records')}><ArrowLeft size={16} /></IconButton><Button className="button small primary" disabled={saving || navigating || !snapshot.document?.hasChanges} onClick={() => void saveDocument()}>保存 <kbd>⌘↵</kbd></Button></>}
          {isDocument && !isSource && <IconButton label="编辑 Markdown 源文件" disabled={navigating} onClick={() => void setDocumentView('source')}><FileCode2 size={17} /></IconButton>}
        </div>
      </header>
      {undoID && <div className="undo-note" role="status">已删除记录<Button className="text-button" onClick={() => void restoreRecord(undoID)}>撤销</Button><IconButton label="关闭撤销提示" onClick={() => setUndoID(null)}><X size={14} /></IconButton></div>}
      {searchReturn && !query && <Button className="text-button search-back" onClick={() => void returnToSearch()}><ArrowLeft size={14} />返回搜索</Button>}
      {shownError && <div className="error-banner" role="alert"><span>{shownError}</span><IconButton label="关闭提示" onClick={() => { setError(null); }}><X size={14} /></IconButton></div>}
      {!snapshot.hasLibrary ? <div className="empty-state"><FolderOpen size={26} /><p>选择一个文件夹，开始记录。</p><Button className="button primary" disabled={navigating} onClick={() => void transition('chooseLibrary')}>选择笔记库</Button></div> : isSource ? <div className="document-container" onMouseUp={() => {
        const text = documentEditor.current?.selection();
        if (text) { const selected = window.getSelection(); const rect = selected?.rangeCount ? selected.getRangeAt(0).getBoundingClientRect() : new DOMRect(360, 180, 1, 1); setSelection({ text, rect }); }
      }}>
        {snapshot.document?.conflict && <div className="conflict-note">文件已在其他地方修改，当前草稿已保留。<Button className="text-button" onClick={() => void invoke('saveDocumentCopy', { text: documentRef.current })}>另存副本</Button><Button className="text-button" onClick={() => void invoke('discardDocumentDraft').then(reply => { if (reply.ok && reply.state?.document) { documentRef.current = reply.state.document.text; setDocumentText(reply.state.document.text); } })}>载入磁盘版本</Button></div>}
        <Editor ref={documentEditor} key={snapshot.document!.id} value={documentText} onChange={changeDocument} onSubmit={() => void saveDocument()} label="Markdown 文档" document readOnly={navigating} />
      </div> : <div className="content-scroll" ref={contentScroll} onScroll={() => setSelection(null)}>
        <div className="recording-content">
          {isDocument && snapshot.document?.hasChanges && !snapshot.document.conflict && <div className="conflict-note">源文件有未保存的修改，新增记录前请先处理。<Button className="text-button" onClick={() => void setDocumentView('source')}>查看源码草稿</Button></div>}
          <section className="composer" aria-label="新记录">
            <Editor ref={composer} key={`composer-${scopeRef.current}`} value={draft} onChange={changeDraft} onSubmit={() => void saveRecord()} placeholder="记下此刻的想法…" label="记录输入框" readOnly={navigating} />
            <div className="composer-toolbar"><span className="composer-spacer" /><Button className="button primary save-button" disabled={saving || navigating || !draft.trim()} onClick={() => void saveRecord()}>{saving ? '保存中…' : saved ? <><Check size={14} />已保存</> : <>保存 <kbd>⌘↵</kbd></>}</Button></div>
          </section>
          {!!query && !!snapshot.documentResults?.length && <div className="document-results">{snapshot.documentResults.map(file => <Button key={file.id} className="nav-row" onClick={() => void openDocument(file.id)}><FileText size={14} /><span>{file.name}</span></Button>)}</div>}
          <div className="record-list" aria-label="记录">
            {isDocument && !query && !!documentBody.trim() && <article className="record-card document-body" data-document-body onMouseUp={event => { if (event.detail < 2) captureSelection(); }}>
              <div className="markdown" onDoubleClick={event => { if (!(event.target as Element).closest('a, button, input, textarea, [role="menuitem"]')) void setDocumentView('source'); }}><Markdown remarkPlugins={[remarkGfm]} components={{ a: ({ children, href }) => <a href={href} onClick={event => event.stopPropagation()} target="_blank" rel="noreferrer">{children}</a> }}>{documentBody}</Markdown></div>
            </article>}
            {snapshot.records.slice(0, limit).map(record => editing?.id === record.id ? <article key={record.id} className="record-card editing-card">
              <time className="record-time">{record.timestamp}</time>
              <Editor key={`edit-${record.id}`} value={editText} onChange={text => { setEditText(text); void invoke('updateRecordDraft', { id: record.id, text }); }} onSubmit={() => void saveEdit()} label="修改记录" autofocus readOnly={navigating || saving} />
              <div className="edit-actions"><Button className="button secondary small" disabled={saving} onClick={() => { void invoke('updateRecordDraft', { id: record.id, text: record.text }); setEditing(null); }}>取消</Button><Button className="button primary small" disabled={saving || !editText.trim()} onClick={() => void saveEdit()}>保存修改</Button></div>
            </article> : <ContextMenu.Root key={record.id}>
              <ContextMenu.Trigger render={<article />} className={`record-card ${snapshot.selectedRecordID === record.id ? 'selected' : ''}`} data-record-id={record.id} tabIndex={query ? 0 : undefined} role={query ? 'button' : undefined} aria-label={query ? `打开原记录：${record.text.slice(0, 60)}` : undefined} onKeyDown={event => { if (query && event.target === event.currentTarget && (event.key === 'Enter' || event.key === ' ')) { event.preventDefault(); void locateRecord(record); } }} onClick={() => {
                if (!window.getSelection()?.toString()) { if (query) void locateRecord(record); else void invoke('selectRecord', { id: record.id }); }
              }} onMouseUp={event => { if (event.detail < 2) captureSelection(record.id); }}>
                <time className="record-time">{record.timestamp}</time>
                <div className={`markdown ${!query && !expandedRecords.has(record.id) && (record.text.length > 600 || record.text.split('\n').length > 10) ? 'record-collapsed' : ''}`} onDoubleClick={event => { if (!query && !(event.target as Element).closest('a, button, input, textarea, [role="menuitem"]')) startEdit(record); }}>{query ? <SearchExcerpt text={record.text} query={query} /> : <Markdown remarkPlugins={[remarkGfm]} components={{ a: ({ children, href }) => <a href={href} onClick={event => { event.stopPropagation(); }} target="_blank" rel="noreferrer">{children}</a> }}>{record.text}</Markdown>}</div>
                {!query && (record.text.length > 600 || record.text.split('\n').length > 10) && <Button className="text-button record-expand" onClick={event => { event.stopPropagation(); if (window.getSelection()?.toString()) return; if (expandedRecords.has(record.id)) { const card = event.currentTarget.closest('[data-record-id]'); if (card && card.getBoundingClientRect().top < 0) card.scrollIntoView({ block: 'start' }); } setExpandedRecords(current => { const next = new Set(current); if (next.has(record.id)) next.delete(record.id); else next.add(record.id); return next; }); }}>{expandedRecords.has(record.id) ? '收起' : '展开全文'}</Button>}
              </ContextMenu.Trigger>
              <ContextMenu.Portal><ContextMenu.Positioner className="menu-positioner"><ContextMenu.Popup className="menu-popup">
                <ContextMenu.Item className="menu-item" onClick={() => void invoke('copyText', { text: record.text })}><Copy size={14} />复制</ContextMenu.Item>
                {record.editable && <ContextMenu.Item className="menu-item" onClick={() => startEdit(record)}>修改记录</ContextMenu.Item>}
                <ContextMenu.Item className="menu-item" onClick={() => void invoke('addContext', { recordID: record.id, text: record.text }).then(reply => { if (reply.ok) setVisibility('piVisible', true); })}>加入 Pi 上下文</ContextMenu.Item>
                <ContextMenu.Separator className="menu-separator" />
                {record.editable && <ContextMenu.Item className="menu-item" onClick={() => void removeRecord(record)}>删除记录</ContextMenu.Item>}
                <ContextMenu.Item className="menu-item" onClick={() => void openDocument(record.sourceFileID).then(reply => { if (reply?.ok) void setDocumentView('source'); })}>编辑源文件</ContextMenu.Item>
              </ContextMenu.Popup></ContextMenu.Positioner></ContextMenu.Portal>
            </ContextMenu.Root>)}
            {snapshot.records.length === 0 && (!!query || !documentBody.trim()) && <div className="list-empty">{snapshot.loading ? '正在读取…' : query ? '没有找到相关记录' : '从上面记下第一条想法。'}</div>}
            {snapshot.recordCount > Math.min(limit, snapshot.records.length) && <Button className="load-more" onClick={() => { setLimit(value => value + 40); if (limit + 40 > snapshot.records.length) void invoke('loadMore'); }}>加载更多</Button>}
          </div>
        </div>
      </div>}
    </main>

    {piVisible && <aside className="pi-column" aria-label="Pi 助手">
      <header className="pi-header"><span className="pi-scope">{snapshot.document?.relativePath?.split('/').slice(0, -1).join('/') || (route.kind === 'project' ? route.title : snapshot.workspaceName)}</span><Menu.Root><Menu.Trigger className="icon-button" aria-label="Pi 菜单"><MoreHorizontal size={17} /></Menu.Trigger><Menu.Portal><Menu.Positioner className="menu-positioner"><Menu.Popup className="menu-popup"><Menu.Item className="menu-item" onClick={() => void invoke('configurePi')}>Pi 连接…</Menu.Item></Menu.Popup></Menu.Positioner></Menu.Portal></Menu.Root><IconButton label="新对话" disabled={navigating} onClick={() => void transition('newConversation')}><Plus size={17} /></IconButton><IconButton label="收起 Pi" onClick={() => setVisibility('piVisible', false)}><X size={16} /></IconButton></header>
      <div className="pi-messages" ref={piScroll}>
        {pi.messages.map(message => <div key={message.id} className={`pi-message ${message.role === 'user' ? 'user-message' : ''}`}><div className="markdown"><Markdown remarkPlugins={[remarkGfm]}>{message.text}</Markdown></div></div>)}
        {pi.isRunning && <div className="pi-activity"><span className="loading-dot" />{pi.activity || '正在思考…'}</div>}
      </div>
      {pi.error && <div className="pi-error" role="alert">{pi.error}</div>}
      <div className="pi-bottom">
        {pi.context.length > 0 && <div className="context-list">{pi.context.map(item => <div className="context-card" key={item.id}>
          <div className="context-header"><FileText size={13} /><Button className="source-link" onClick={() => item.fileID && void openDocument(item.fileID)}>{item.fileName ?? item.sourceName ?? '选中文本'}</Button><IconButton label="移除上下文" onClick={() => void invoke('removeContext', { id: item.id })}><X size={12} /></IconButton></div>
          <div className="context-excerpt">{item.text}</div>
        </div>)}</div>}
        <div className="pi-composer">
          <Editor ref={piEditor} key={`pi-${piScopeRef.current}`} value={piDraft} onChange={text => { piRef.current = text; setPiDraft(text); void invoke('updatePiDraft', { text }); }} onSubmit={() => void sendPi()} placeholder="和 Pi 一起继续…" label="Pi 对话输入框" readOnly={navigating} />
          <div className="pi-toolbar"><span /><IconButton label={pi.isRunning ? '停止生成' : '发送给 Pi'} disabled={navigating || (!pi.isRunning && !piDraft.trim())} onClick={() => pi.isRunning ? void invoke('stopPi') : void sendPi()}>{pi.isRunning ? <Square size={14} /> : <ArrowUp size={17} />}</IconButton></div>
        </div>
      </div>
    </aside>}

    <Dialog.Root open={trashOpen} onOpenChange={setTrashOpen}>
      <Dialog.Portal><Dialog.Backdrop className="dialog-backdrop" /><Dialog.Popup className="dialog-popup trash-popup">
        <Dialog.Title className="dialog-title">回收站</Dialog.Title>
        <Dialog.Description className="dialog-description">恢复到原文档，保留之后的修改。</Dialog.Description>
        {shownError && <p role="alert" className="dialog-error">{shownError}</p>}
        <div className="trash-list">{snapshot.trash?.length ? snapshot.trash.map(item => <article key={item.id} className="trash-item"><small>{item.fileName} · {item.deletedAt}</small><p>{item.text}</p><Button className="text-button" disabled={navigating} onClick={() => void restoreRecord(item.id)}>恢复</Button></article>) : <p>没有已删除的记录</p>}</div>
        <Dialog.Close className="button secondary">关闭</Dialog.Close>
      </Dialog.Popup></Dialog.Portal>
    </Dialog.Root>

    <Dialog.Root open={!!entryAction} onOpenChange={open => { if (!open && !navigating) setEntryAction(null); }}>
      <Dialog.Portal><Dialog.Backdrop className="dialog-backdrop" /><Dialog.Popup className="dialog-popup" initialFocus={entryInput}>
        <Dialog.Title className="dialog-title">{entryTitle}</Dialog.Title>
        <Dialog.Description className="dialog-description">{entryAction?.type === 'renameEntry' ? entryAction.targetName : `位置：${entryAction?.parentID ? creationDirectory(snapshot.rootDirectoryID, entryAction.parentID).name : ''}`}</Dialog.Description>
        <form onSubmit={event => { event.preventDefault(); void submitEntry(); }}>
          <input ref={entryInput} onKeyDown={event => { if (event.key === 'Enter' && (event.nativeEvent.isComposing || event.nativeEvent.keyCode === 229)) { event.preventDefault(); event.stopPropagation(); } }} className="project-input" value={entryName} onChange={event => { setEntryName(event.target.value); setEntryError(null); }} onFocus={event => {
            const value = event.currentTarget.value;
            const end = entryAction?.isFile && /\.md$/i.test(value) ? value.length - 3 : value.length;
            event.currentTarget.setSelectionRange(0, end);
          }} placeholder={entryAction?.isFile ? '文档名称' : '文件夹名称'} aria-label="名称" disabled={navigating} />
          {entryError && <p className="dialog-error" role="alert">{entryError}</p>}
          <div className="dialog-actions"><Dialog.Close className="button secondary" disabled={navigating}>取消</Dialog.Close><Button className="button primary" type="submit" disabled={navigating || !entryName.trim()}>{navigating ? '处理中…' : entryAction?.type === 'renameEntry' ? '重命名' : '创建'}</Button></div>
        </form>
      </Dialog.Popup></Dialog.Portal>
    </Dialog.Root>

    <Popover.Root open={!!selection} onOpenChange={open => { if (!open) setSelection(null); }}>
      <Popover.Portal><Popover.Positioner className="selection-positioner" side="top" sideOffset={8} anchor={selection ? { getBoundingClientRect: () => selection.rect } : undefined}>
        <Popover.Popup className="selection-popup" initialFocus={false} aria-label="选中文本操作" onMouseDown={event => event.preventDefault()}>
          <Button className="selection-action" onClick={() => { if (selection) void invoke('copyText', { text: selection.text }); setSelection(null); }}><Copy size={13} />复制</Button><span className="selection-divider" /><Button className="selection-action" onClick={() => void addSelectedContext()}><MessageSquare size={13} />加入 Pi</Button>
        </Popover.Popup>
      </Popover.Positioner></Popover.Portal>
    </Popover.Root>
  </div>;
}

function FolderRow({ folder, route, originID, expanded, setExpanded, onNavigate, onDocument, onReveal, onEntryAction }: {
  folder: Folder; route: Route; originID?: string | null; expanded: Set<string>; setExpanded: React.Dispatch<React.SetStateAction<Set<string>>>; onNavigate(id: string): void; onDocument(id: string): void; onReveal(id: string): void; onEntryAction: OpenEntryAction;
}) {
  const open = expanded.has(folder.id);
  const active = route.kind === 'project' && route.id === folder.id;
  return <Collapsible.Root open={open} onOpenChange={value => setExpanded(current => { const next = new Set(current); if (value) next.add(folder.id); else next.delete(folder.id); return next; })}>
    <ContextMenu.Root>
      <ContextMenu.Trigger render={<div />} className={`folder-row ${active ? 'active' : ''} ${originID === folder.id && !active ? 'origin' : ''}`} aria-keyshortcuts="F2" onKeyDown={event => {
        if (event.key === 'F2') { event.preventDefault(); event.stopPropagation(); onEntryAction({ type: 'renameEntry', id: folder.id, targetName: folder.name, initialName: folder.name }); }
      }}>
        <Collapsible.Trigger className="folder-toggle" aria-label={`${open ? '收起' : '展开'}${folder.name}`}>{open ? <ChevronDown size={12} /> : <ChevronRight size={12} />}</Collapsible.Trigger>
        <Button className="folder-name" onClick={() => onNavigate(folder.id)}><FolderIcon size={16} /><span>{folder.name}</span></Button>
      </ContextMenu.Trigger>
      <ContextMenu.Portal><ContextMenu.Positioner className="menu-positioner"><ContextMenu.Popup className="menu-popup">
        <ContextMenu.Item className="menu-item" onClick={() => onEntryAction({ type: 'createDocument', parentID: folder.id, targetName: folder.name, isFile: true })}><FileText size={14} />新建文档</ContextMenu.Item>
        <ContextMenu.Item className="menu-item" onClick={() => onEntryAction({ type: 'createFolder', parentID: folder.id, targetName: folder.name })}><FolderIcon size={14} />新建子文件夹</ContextMenu.Item>
        <ContextMenu.Separator className="menu-separator" />
        <ContextMenu.Item className="menu-item" onClick={() => onReveal(folder.id)}>在 Finder 中显示</ContextMenu.Item>
        <ContextMenu.Item className="menu-item" onClick={() => onEntryAction({ type: 'renameEntry', id: folder.id, targetName: folder.name, initialName: folder.name })}>重命名</ContextMenu.Item>
      </ContextMenu.Popup></ContextMenu.Positioner></ContextMenu.Portal>
    </ContextMenu.Root>
    <Collapsible.Panel className="folder-children">
      {folder.children.map(child => <FolderRow key={child.id} folder={child} route={route} originID={originID} expanded={expanded} setExpanded={setExpanded} onNavigate={onNavigate} onDocument={onDocument} onReveal={onReveal} onEntryAction={onEntryAction} />)}
      {folder.files.map(file => <FileRow key={file.id} file={file} route={route} onDocument={onDocument} onReveal={onReveal} onEntryAction={onEntryAction} />)}
    </Collapsible.Panel>
  </Collapsible.Root>;
}

function FileRow({ file, route, onDocument, onReveal, onEntryAction }: { file: FileItem; route: Route; onDocument(id: string): void; onReveal(id: string): void; onEntryAction: OpenEntryAction }) {
  return <ContextMenu.Root>
    <ContextMenu.Trigger render={<Button />} className={`nav-row file-row ${route.kind === 'document' && route.id === file.id ? 'active' : ''}`} onClick={() => onDocument(file.id)} aria-keyshortcuts="F2" onKeyDown={event => {
      if (event.key === 'F2') { event.preventDefault(); event.stopPropagation(); onEntryAction({ type: 'renameEntry', id: file.id, targetName: file.name, initialName: file.name, isFile: true }); }
    }}><FileText size={14} /><span>{file.name}</span></ContextMenu.Trigger>
    <ContextMenu.Portal><ContextMenu.Positioner className="menu-positioner"><ContextMenu.Popup className="menu-popup">
      <ContextMenu.Item className="menu-item" onClick={() => onReveal(file.id)}>在 Finder 中显示</ContextMenu.Item>
      <ContextMenu.Item className="menu-item" onClick={() => onEntryAction({ type: 'renameEntry', id: file.id, targetName: file.name, initialName: file.name, isFile: true })}>重命名</ContextMenu.Item>
    </ContextMenu.Popup></ContextMenu.Positioner></ContextMenu.Portal>
  </ContextMenu.Root>;
}

function makeRequestID(): string {
  if (typeof crypto.randomUUID === 'function') return crypto.randomUUID();
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  bytes[6] = (bytes[6] & 0x0f) | 0x40; bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = Array.from(bytes, value => value.toString(16).padStart(2, '0')).join('');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}

function SearchExcerpt({ text, query }: { text: string; query: string }) {
  text = text.replace(/\s+/g, ' ');
  const words = query.trim().split(/\s+/).filter(Boolean);
  const first = Math.min(...words.map(word => text.toLocaleLowerCase().indexOf(word.toLocaleLowerCase())).filter(index => index >= 0));
  const start = Number.isFinite(first) ? Math.max(0, first - 80) : 0;
  const excerpt = text.slice(start, start + 220);
  const escaped = words.map(word => word.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'));
  const pattern = escaped.length ? new RegExp(`(${escaped.join('|')})`, 'gi') : null;
  return <p className="search-excerpt">{start > 0 ? '…' : ''}{pattern ? excerpt.split(pattern).map((part, index) => words.some(word => word.toLocaleLowerCase() === part.toLocaleLowerCase()) ? <mark key={index}>{part}</mark> : part) : excerpt}{start + 220 < text.length ? '…' : ''}</p>;
}
