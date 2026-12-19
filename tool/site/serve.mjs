// Serves the website as GitHub Pages does: site/ under /midibt-home/, with
// docs/screenshots/ as screenshots/ (see .github/workflows/pages.yml).
//
//   node tool/site/serve.mjs [port]

import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { dirname, extname, join, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const base = '/midibt-home/';
const port = Number(process.argv[2] ?? process.env.PORT ?? 4173);
const types = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css',
  '.js': 'text/javascript',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
};

createServer(async (req, res) => {
  const path = decodeURIComponent(new URL(req.url, 'http://localhost').pathname);
  if (!path.startsWith(base)) {
    res.writeHead(302, { location: base }).end();
    return;
  }
  const rel = path.slice(base.length) || 'index.html';
  const shots = rel.startsWith('screenshots/');
  const dir = join(root, shots ? 'docs/screenshots' : 'site');
  const file = join(dir, shots ? rel.slice('screenshots/'.length) : rel);
  try {
    if (!file.startsWith(dir + sep)) throw new Error('outside the site');
    const data = await readFile(file);
    res.writeHead(200, { 'content-type': types[extname(file)] ?? 'application/octet-stream' }).end(data);
  } catch {
    res.writeHead(404).end('Not found');
  }
}).listen(port, '127.0.0.1', () => console.log(`http://localhost:${port}${base}`));
