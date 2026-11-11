import { useEffect, useRef, forwardRef, useImperativeHandle } from 'react';
import { Compartment, EditorState, Transaction } from '@codemirror/state';
import { EditorView, keymap, placeholder as editorPlaceholder, drawSelection } from '@codemirror/view';
import { history, historyKeymap, defaultKeymap } from '@codemirror/commands';
import { markdown } from '@codemirror/lang-markdown';

export type EditorHandle = { focus(): void; selection(): string };
type Props = {
  value: string;
  onChange(value: string): void;
  onSubmit?(): void;
  placeholder?: string;
  label: string;
  document?: boolean;
  autofocus?: boolean;
  readOnly?: boolean;
};

export const Editor = forwardRef<EditorHandle, Props>(function Editor(props, ref) {
  const host = useRef<HTMLDivElement>(null);
  const view = useRef<EditorView | null>(null);
  const callbacks = useRef(props);
  callbacks.current = props;
  const externalUpdate = useRef(false);
  const placeholderConfig = useRef(new Compartment());
  const editableConfig = useRef(new Compartment());

  useImperativeHandle(ref, () => ({
    focus() { view.current?.focus(); },
    selection() {
      const editor = view.current;
      return editor ? editor.state.sliceDoc(editor.state.selection.main.from, editor.state.selection.main.to) : '';
    },
  }), []);

  useEffect(() => {
    if (!host.current) return;
    const editor = new EditorView({
      parent: host.current,
      state: EditorState.create({
        doc: callbacks.current.value,
        extensions: [
          history(), markdown(), drawSelection(), EditorView.lineWrapping,
          editableConfig.current.of([EditorState.readOnly.of(!!callbacks.current.readOnly), EditorView.editable.of(!callbacks.current.readOnly)]),
          EditorView.contentAttributes.of({ 'aria-label': callbacks.current.label, spellcheck: 'true', autocapitalize: 'sentences' }),
          placeholderConfig.current.of(editorPlaceholder(callbacks.current.placeholder ?? '')),
          keymap.of([
            { key: 'Mod-Enter', run: (editor) => {
              if (editor.composing) return false;
              callbacks.current.onSubmit?.();
              return !!callbacks.current.onSubmit;
            } },
            ...defaultKeymap, ...historyKeymap,
          ]),
          EditorView.updateListener.of((update) => {
            if (update.docChanged && !externalUpdate.current) callbacks.current.onChange(update.state.doc.toString());
          }),
        ],
      }),
    });
    view.current = editor;
    if (callbacks.current.autofocus) editor.focus();
    return () => { editor.destroy(); view.current = null; };
  }, []);

  useEffect(() => {
    const editor = view.current;
    if (!editor || editor.state.doc.toString() === props.value) return;
    externalUpdate.current = true;
    editor.dispatch({ changes: { from: 0, to: editor.state.doc.length, insert: props.value }, annotations: Transaction.addToHistory.of(false) });
    externalUpdate.current = false;
  }, [props.value]);

  useEffect(() => {
    view.current?.dispatch({ effects: placeholderConfig.current.reconfigure(editorPlaceholder(props.placeholder ?? '')) });
  }, [props.placeholder]);

  useEffect(() => {
    view.current?.dispatch({ effects: editableConfig.current.reconfigure([EditorState.readOnly.of(!!props.readOnly), EditorView.editable.of(!props.readOnly)]) });
  }, [props.readOnly]);

  return <div ref={host} className={props.document ? 'editor document-editor' : 'editor'} />;
});
