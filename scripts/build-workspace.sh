#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
WEB_DIR="${ROOT_DIR}/WorkspaceWeb"
DEST_DIR="${ROOT_DIR}/Sources/Trace/Resources/WorkspaceWeb"

command -v npm >/dev/null 2>&1 || { printf 'Building the workspace requires Node.js and npm.\n' >&2; exit 1; }

cd "${WEB_DIR}"
npm ci --no-audit --no-fund
npm run build
node "${ROOT_DIR}/scripts/workspace-notices.mjs"

[[ -f "${WEB_DIR}/dist/index.html" ]] || { printf 'Workspace build did not produce index.html.\n' >&2; exit 1; }
mkdir -p "${DEST_DIR}"
# Only this generated subtree is replaced; its tracked build instructions remain.
find "${DEST_DIR}" -mindepth 1 -maxdepth 1 ! -name README.txt -exec rm -rf {} +
cp -R "${WEB_DIR}/dist/." "${DEST_DIR}/"
printf 'Built and bundled the React workspace.\n'
