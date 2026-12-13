import assert from 'node:assert/strict';
import sharp from 'sharp';
import { fileURLToPath } from 'node:url';
import { directory, files } from './astra-inventory.mjs';

for (const file of files) {
  const meta = await sharp(fileURLToPath(new URL(file, directory))).metadata();
  assert.ok(meta.width > 0 && meta.height > 0, file);
}
console.log('Photograph dimensions verified');
