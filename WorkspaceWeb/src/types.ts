export type Route = { kind: 'all' | 'inbox' | 'project' | 'document'; id?: string; title: string };
export type FileItem = { id: string; name: string };
export type Folder = FileItem & { children: Folder[]; files: FileItem[] };
export type RecordItem = {
  id: string;
  text: string;
  timestamp: string;
  sourceFileID: string;
  sourceName: string;
  editable: boolean;
  draftText?: string;
};
export type ContextItem = { id: string; text: string; fileID?: string; fileName?: string; sourceName?: string };
export type DocumentState = { id: string; name: string; relativePath?: string; text: string; hasChanges: boolean; conflict: boolean; viewMode: 'records' | 'source' };
export type Snapshot = {
  version: number;
  revision: number;
  workspaceName: string;
  rootDirectoryID: string;
  managementParentID?: string;
  hasLibrary: boolean;
  route: Route;
  query: string;
  draft: string;
  records: RecordItem[];
  recordCount: number;
  trash?: { id: string; text: string; fileName: string; deletedAt: string }[];
  folders: Folder[];
  documents: FileItem[];
  documentResults?: FileItem[];
  document?: DocumentState | null;
  documentBody?: string;
  selectedRecordID?: string | null;
  originFolderID?: string | null;
  expandedFolders?: string[];
  loading: boolean;
  error?: string | null;
  theme?: Record<string, string>;
  sidebarVisible: boolean;
  piVisible: boolean;
  scopeID: string;
  pi: {
    draft: string;
    messages: { id: string; role: string; text: string; context?: ContextItem[] }[];
    context: ContextItem[];
    isRunning: boolean;
    error?: string | null;
    activity?: string | null;
    conversationID?: string;
  };
};
export type Reply = { ok: boolean; state?: Snapshot; error?: string };
export type Payload = Record<string, unknown>;

export function routeKey(route: Route): string { return route.id ?? route.kind; }

/** A save response must never erase text entered while the write was in flight. */
export function remainingDraft(current: string, submitted: string): string {
  return current === submitted ? '' : current;
}

/** A selected file is a record container unless the user explicitly opens source. */
export function documentPresentation(document: DocumentState | null | undefined): 'records' | 'source' {
  return document?.viewMode === 'source' ? 'source' : 'records';
}

/** Hide only a redundant container heading in the record view; never change source text. */
export function visibleDocumentBody(body: string | undefined, document: Pick<DocumentState, 'name' | 'relativePath'> | null | undefined, recordCount: number): string {
  const original = body ?? '';
  if (!document || recordCount <= 0) return original;
  const heading = /^#[ \t]+([^\r\n]+)$/.exec(original.trim());
  if (!heading) return original;
  const title = heading[1].trim();
  const filename = document.name.replace(/\.md$/i, '');
  const parts = document.relativePath?.split('/').filter(Boolean) ?? [];
  const parent = parts.length > 1 ? parts[parts.length - 2] : undefined;
  return title === filename || title === parent ? '' : original;
}

/** Creation targets the current file's directory, a project folder, or the library root. */
export function creationDirectory(route: Route, rootDirectoryID: string, workspaceName: string, managementParentID?: string): { id: string; name: string } {
  let id = managementParentID || rootDirectoryID;
  if (!managementParentID) {
    if (route.kind === 'document' && route.id) id = route.id.slice(0, route.id.lastIndexOf('/')) || '/';
    else if (route.kind === 'project' && route.id) id = route.id;
  }
  const relative = id.startsWith(rootDirectoryID + '/') ? id.slice(rootDirectoryID.length + 1) : id.split('/').filter(Boolean).at(-1);
  return { id, name: id === rootDirectoryID ? '笔记库' : relative || workspaceName };
}
