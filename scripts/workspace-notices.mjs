import { readFile, readdir, writeFile } from 'node:fs/promises'
import { resolve, dirname } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../WorkspaceWeb')
const lock = JSON.parse(await readFile(resolve(root, 'package-lock.json'), 'utf8'))
const notices = ['Trace workspace — third-party package notices', 'Generated from the locked production dependencies.']

for (const [path, entry] of Object.entries(lock.packages).sort(([a], [b]) => a.localeCompare(b))) {
  if (!path || entry.dev) continue
  const directory = resolve(root, path)
  const metadata = JSON.parse(await readFile(resolve(directory, 'package.json'), 'utf8'))
  notices.push(`\n${metadata.name} ${metadata.version}\nLicense: ${metadata.license ?? entry.license ?? 'See package notice'}`)
  const files = (await readdir(directory)).filter(name => /^(licen[cs]e|copying|notice)(\.|$)/i.test(name)).sort()
  for (const name of files) notices.push(await readFile(resolve(directory, name), 'utf8'))
}

await writeFile(resolve(root, 'dist/THIRD_PARTY_NOTICES.txt'), notices.join('\n\n'))
