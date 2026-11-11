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
export type Snapshot = {
  version: number;
  revision: number;
  workspaceName: string;
  hasLibrary: boolean;
  route: Route;
  query: string;
  draft: string;
  records: RecordItem[];
  recordCount: number;
  folders: Folder[];
  documents: FileItem[];
  documentResults?: FileItem[];
  document?: { id: string; name: string; text: string; hasChanges: boolean; conflict: boolean } | null;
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
