import { mkdir, writeFile } from 'node:fs/promises';
import { join } from 'node:path';

const api = new URL(process.env.NIDO_API_BASE_URL);
if (api.protocol !== 'https:' || api.username || api.password) {
  throw new Error('Pages requires a public HTTPS API URL without credentials');
}
const target = new URL('/nido-finanzas/', api.origin).href;
const output = process.argv[2] || 'build/pages';
const attribute = target.replaceAll('&', '&amp;').replaceAll('"', '&quot;');
await mkdir(output, { recursive: true });
await writeFile(join(output, 'index.html'), `<!doctype html>
<html lang="es"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex"><title>Nido Finanzas</title>
<script src="redirect-to-nido.js" defer></script>
</head><body><main><h1>Nido Finanzas</h1>
<p>Tu familia tiene un nuevo espacio.</p>
<p><a href="${attribute}">Abrir Nido Finanzas</a></p>
</main></body></html>\n`);
await writeFile(join(output, 'redirect-to-nido.js'),
  `window.location.replace(${JSON.stringify(target)} + (window.location.hash || '#/login'));\n`);
console.log('Pages entry prepared for the public Nido service');
