// Compare iPhone RenderLab's one-pair and two-pair photographs to the Astra camera.
import assert from "node:assert/strict";
import { readdir } from "node:fs/promises";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import sharp from "sharp";

const captures = process.argv[2];
assert(captures, "Pass the directory of native RenderLab PNGs");
// Check every exported frame before measuring selected material patches.
// Reading raw pixels also detects a PNG truncated after its header.
const dimensions = { diag: [1672, 941], row: [1170, 252], hero: [1170, 657], blowup: [1170, 900] };
const files = (await readdir(captures)).filter(name => name.endsWith(".png")).sort();
assert.equal(files.length, 25, "Expected the environment and 24 equipment views");
for (const [index, name] of files.entries()) {
  const [number, kind] = name.split("-");
  assert.equal(number, String(index).padStart(2, "0"), "Missing or duplicate studio image at " + name);
  const { info } = await sharp(join(captures, name), { failOn: "warning" }).raw().toBuffer({ resolveWithObject: true });
  assert.deepEqual([info.width, info.height], dimensions[kind], name);
}

const reference = fileURLToPath(new URL("../../docs/design-pass/astra-2026-11-01/03-platform-oak-blue.png", import.meta.url));
const regions = { near: [175, 110, 600, 710], far: [1110, 110, 1580, 710] };
const width = 1672, height = 941;

function pixels(path) {
  return sharp(path).resize(width, height, { fit: "fill" }).removeAlpha().toColourspace("srgb").raw().toBuffer();
}

function measure(rgb, label) {
  const bounds = {};
  for (const [name, [left, top, right, bottom]] of Object.entries(regions)) {
    let x0 = right, y0 = bottom, x1 = left, y1 = top, count = 0;
    for (let y = top; y < bottom; y++) {
      for (let x = left; x < right; x++) {
        const i = 3 * (y * width + x);
        const b = rgb[i + 2];
        if (b <= 1.36 * rgb[i] || b <= 1.15 * rgb[i + 1] || b <= 28) continue;
        x0 = Math.min(x0, x);
        y0 = Math.min(y0, y);
        x1 = Math.max(x1, x);
        y1 = Math.max(y1, y);
        count++;
      }
    }
    assert(count >= 100, `${label} has no visible ${name} blue bumper`);
    bounds[name] = { x: x0, y: y0, w: x1 - x0 + 1, h: y1 - y0 + 1 };
  }
  return bounds;
}

const [referencePixels, singlePixels, doublePixels, collaredPixels] = await Promise.all([
  pixels(reference),
  pixels(join(captures, "21-hero-135-lbColourBumpers.png")),
  pixels(join(captures, "03-hero-225-lbColourBumpers.png")),
  pixels(join(captures, "22-hero-136-lightweight-collars.png")),
]);
const source = measure(referencePixels, "Astra");
const single = measure(singlePixels, "135 lb");
const double = measure(doublePixels, "225 lb");
const errors = [];
for (const name of Object.keys(regions)) {
  const r = source[name], s = single[name], d = double[name];
  console.log(`${name}: Astra ${r.w}×${r.h} at ${r.x},${r.y}; 135 lb ${s.w}×${s.h} at ${s.x},${s.y}; 225 lb width ${d.w}`);
  // A missing sidewall leaves only the thin front plane. Tolerate small physical
  // differences between the reference and the gym's bumper, including bevels.
  if (Math.abs(s.w / s.h - r.w / r.h) > 0.085) errors.push(`${name} silhouette aspect differs from source`);
  if (Math.max(Math.abs(s.x - r.x), Math.abs(s.y - r.y), Math.abs(s.h - r.h)) > 0.09 * r.h) {
    errors.push(`${name} bumper missed its registered position or diameter`);
  }
  if (d.w <= s.w + 0.035 * s.h) errors.push(`${name} stack did not gain width with a second plate`);
}

// Compare fixed floor patches clear of the equipment and panel edges. The
// empty stage is registered to Astra 03. The patches cover both the contact
// core and the softer part of each shadow, in display-space luminance.
function patchLight(rgb, x, y) {
  let sum = 0;
  for (let dy = -4; dy <= 4; dy++) {
    for (let dx = -4; dx <= 4; dx++) {
      const i = 3 * ((y + dy) * width + x + dx);
      sum += .2126 * rgb[i] + .7152 * rgb[i + 1] + .0722 * rgb[i + 2];
    }
  }
  return sum / 81;
}

for (const [name, patches, limit] of [
  ["near", [[235, 625], [260, 640], [280, 652], [350, 660], [372, 659]], 7.5],
  ["far", [[1250, 524], [1300, 506], [1335, 501], [1362, 505], [1400, 512]], 12],
]) {
  const meanError = patches.reduce((sum, [x, y]) => sum +
    Math.abs(patchLight(collaredPixels, x, y) - patchLight(referencePixels, x, y)), 0) / patches.length;
  console.log(`${name} shadow: mean Astra luminance error ${meanError.toFixed(1)} / 255 (limit ${limit})`);
  if (meanError > limit) errors.push(`${name} floor shadow no longer matches the Astra light`);
}
// Judge highlights and material contrast after the 3x image is reduced to
// its display size. A solid blue disc can pass every silhouette check.
const phone = rgb => sharp(rgb, { raw: { width, height, channels: 3 } })
  .resize(390, 219, { fit: "fill" }).raw().toBuffer();
function exposure(rgb, [left, top, right, bottom]) {
  const light = [];
  for (let y = top; y < bottom; y++) {
    for (let x = left; x < right; x++) {
      const i = 3 * (y * 390 + x);
      light.push(.2126 * rgb[i] + .7152 * rgb[i + 1] + .0722 * rgb[i + 2]);
    }
  }
  light.sort((a, b) => a - b);
  const percentile = p => light[Math.floor(p * light.length)];
  return { middle: percentile(.50), contrast: percentile(.95) - percentile(.05) };
}
const [astra, one, two, locks] = await Promise.all([referencePixels, singlePixels, doublePixels, collaredPixels].map(phone));
for (const [material, area] of Object.entries({
  sleeve: [26, 101, 56, 120], shaft: [138, 84, 256, 105],
  tread: [114, 76, 118, 127], oak: [215, 167, 278, 189],
})) {
  const target = exposure(astra, area);
  for (const [load, frame] of [["135 lb", one], ["225 lb", two], ["136 lb with collars", locks]]) {
    const actual = exposure(frame, area);
    const ratio = actual.contrast / target.contrast;
    console.log(`${load} ${material}: median ${actual.middle.toFixed(1)}, contrast ${ratio.toFixed(2)}x Astra`);
    if (Math.abs(actual.middle - target.middle) > 26 || ratio < .60 || ratio > 1.55) {
      errors.push(`${load} ${material} lost the Astra exposure at 390 pt`);
    }
  }
}
// Mixed units, 390 × 300 pt. These are the luma median and 95th minus
// 5th percentile measured on the approved #422 native capture. Geometry
// alone cannot tell whether the clamp and both fractionals were painted.
const mixed = await sharp(join(captures, "23-blowup-collared-mixed.png"))
  .resize(390, 300, { fit: "fill" }).removeAlpha().toColourspace("srgb").raw().toBuffer();
for (const [part, area, median, contrast] of [
  ["collar", [77, 134, 104, 162], 114, 135],
  ["1.125 lb", [115, 116, 150, 169], 27, 138],
  ["1.125 kg", [211, 105, 247, 158], 28, 148],
  ["sleeve", [282, 115, 315, 132], 89, 221],
  ["20 kg tread", [351, 85, 368, 148], 79, 90],
  ["oak", [160, 203, 230, 233], 152, 108],
]) {
  const actual = exposure(mixed, area);
  const ratio = actual.contrast / contrast;
  console.log(`Mixed inspection ${part}: median ${actual.middle.toFixed(1)}, contrast ${ratio.toFixed(2)}x baseline`);
  if (Math.abs(actual.middle - median) > 26 || ratio < .60 || ratio > 1.55) {
    errors.push(`Mixed inspection lost the ${part} exposure at 390 pt`);
  }
}
assert.equal(errors.length, 0, errors.join("\n"));
