import { mkdir, copyFile, rm } from 'node:fs/promises';
import { dirname, resolve } from 'node:path';

const root = resolve(import.meta.dirname, '..');
const output = resolve(root, 'dist/web');
const files = [
  'index.html', 'src/app.js', 'src/layout.js', 'src/rules.js', 'src/scene.js', 'src/style.css',
  'shared/game-data.json', 'public/assets/club-crest.svg',
  ...['arena.jpg', 'backdrop.jpg', 'horse.bin', 'sand.jpg', 'wood.jpg'].map(name => 'public/assets/web/' + name),
];
await rm(output, { recursive: true, force: true });
for (const file of files) {
  const destination = resolve(output, file);
  await mkdir(dirname(destination), { recursive: true });
  await copyFile(resolve(root, file), destination);
}
console.log(`Web build ready in ${output} (${files.length} files)`);
