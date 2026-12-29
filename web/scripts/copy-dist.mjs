import { cp, mkdir, readdir, rm } from 'node:fs/promises';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const webRoot = fileURLToPath(new URL('..', import.meta.url));
const dist = join(webRoot, 'dist');
const wwwroot = join(webRoot, '..', 'src', 'SocksDeck.Api', 'wwwroot');
const assets = join(wwwroot, 'assets');

await mkdir(assets, { recursive: true });
for (const name of await readdir(assets)) await rm(join(assets, name), { recursive: true, force: true });
for (const name of await readdir(dist)) {
  await cp(join(dist, name), join(wwwroot, name), { recursive: true, force: true });
}
console.log('Synced web/dist to src/SocksDeck.Api/wwwroot');
