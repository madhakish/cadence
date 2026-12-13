import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { JSDOM } from 'jsdom';
import { plateGeometry, barbellScene, plateTintMatrix, plateTintApply, plateTintLift, PLATE_TINT_GREY_MIX, plateTintTarget, plateTintMatrixForFill, PLATE_TINT_IDENTITY } from '../app/js/barbell-scene.js';
const dom = new JSDOM('<html><body></body></html>', { url:'http://localhost/' });
global.document = dom.window.document;
const C = await import('../app/js/core.js');
const B = await import('../app/js/barbell.js');
// Inline bars and the solid inspector must share physical proportions.
for (const bar of [C.BARS.bar45lb, C.BARS.bar20kg, C.BARS.bar35lb, C.BARS.bar15kg]) {
  const load = C.enteredPlateSolution(bar, [{ plate: { value: 20, unit: 'kg' }, count: 2 }]);
  const scene = barbellScene(load, 'steel', false);
  const near = scene.discs.filter(d => d.side === 1).sort((a, b) => a.index - b.index);
  const mm = near[0].radius / 225;
  assert.ok(Math.abs(scene.shoulder / mm - 685) < 1e-8, 'shaft matches the physical 1370 mm grip section');
  assert.ok(Math.abs((scene.end - scene.shoulder) / mm - (bar.value === 15 || bar.value === 35 ? 320 : 415)) < 1e-8,
    'sleeve length follows the selected bar, not an arbitrary shortened shaft');
  assert.ok(Math.abs(near[0].x / scene.axisX / mm - (705 + 11)) < 1e-8, 'first steel disc rests at the shoulder');
  assert.ok(Math.abs((near[1].x - near[0].x) / scene.axisX / mm - 22) < 1e-8, 'assembled plates do not float apart');
}
const fixtures = JSON.parse(readFileSync(new URL('./fixtures/barbell-scene.json', import.meta.url), 'utf8'));
for (const fixture of fixtures) {
  assert.deepEqual(barbellScene(fixture.loadout, fixture.style, fixture.exploded), fixture.scene,
    'production web geometry matches the fixture consumed by Swift');
}
const counts = [45, 10, 25, 2.5].map(value => ({ plate:{ value,unit:'lb' }, count:1 }));
const solution = C.enteredPlateSolution(C.BARS.bar45lb, counts, 5);
const before = JSON.stringify(solution);
const closed = barbellScene(solution, 'bumper', false);
const open = barbellScene(solution, 'bumper', true);
const compact = B.barbellSVG(solution, 'compact', 'bumper');
const assembled = B.barbellSVG(solution, 'full', 'bumper');
assert.deepEqual(compact.scene.discs, assembled.scene.discs, 'compact and full presentations share the photographed camera');
for (const target of compact.svg.querySelectorAll('.barbell-plate-target')) {
  const group = target.parentElement;
  const disc = compact.scene.discs.find(d => d.centerX === Number(group.dataset.centerX));
  assert.equal(Number(target.getAttribute('cx')), disc.x);
  assert.equal(Number(target.getAttribute('cy')), disc.y);
  assert.equal(Number(target.getAttribute('ry')), disc.ry);
  const face = compact.svg.querySelector(`image.barbell-plate-face[data-center-x="${disc.centerX}"]`);
  assert.equal(face.parentElement.parentElement.getAttribute('transform'), `translate(${disc.x} ${disc.y}) matrix(1 0 .04 1 0 0)`);
  assert.equal(face.parentElement.getAttribute('transform'), `scale(${disc.rx} ${disc.ry})`);
}
assert.equal(compact.svg.querySelectorAll('image.barbell-plate-face').length, closed.discs.length);
assert.equal(compact.svg.querySelectorAll('.barbell-plate-body[data-side="left"]').length, counts.length);
assert.equal(compact.svg.getAttribute('role'), 'group', 'the SVG does not hide its plate accessibility children');
assert.match(compact.svg.getAttribute('aria-label'), /Assembled loaded bar,.*per side/);
for (const plate of compact.svg.querySelectorAll('.barbell-plate-body')) {
  assert.equal(plate.getAttribute('tabindex'), '0');
  assert.equal(plate.getAttribute('role'), 'img');
  assert.equal(plate.getAttribute('aria-label'),
    `${plate.dataset.plateDenomination} plate, ${Number(plate.dataset.stackIndex)+1} from inside, ${plate.dataset.side} side`);
}
const tints = JSON.parse(readFileSync(new URL('./fixtures/plate-tints.json', import.meta.url), 'utf8'));
assert.equal(tints.length, 12, 'every token in both styles');
for (const {token, style, matrix} of tints) assert.deepEqual(plateTintMatrix(token, style), matrix);
const filters = compact.svg.querySelectorAll('feComponentTransfer');
assert.ok(filters.length > 0);
for (const transform of filters) {
  const fill = transform.parentNode.id.split('-').at(-1);
  for (const [index, channel] of ['R', 'G', 'B'].entries()) {
    const stops = transform.querySelector('feFunc' + channel).getAttribute('tableValues').split(' ').map(Number);
    assert.deepEqual(stops, [0, parseInt(fill.slice(index * 2, index * 2 + 2), 16) / 255, 1], 'neutral 50% grey maps to the exact equipment pigment');
  }
}
// Luminance-driven: shading survives, the median lands on the pigment's target
// share of the fill, and black iron is a dark tint rather than the raw texture.
const yellow = plateTintMatrix('yellow', 'steel');
const target = plateTintTarget('yellow');
const median = target / plateTintLift('steel', 'yellow');
const mid = plateTintApply(yellow, median);
const fill = [0xE8, 0xB0, 0x08].map((v) => v / 255);
for (let c = 0; c < 3; c++) {
  const expected = Math.min(1, target * fill[c] + target * PLATE_TINT_GREY_MIX * (1 - fill[c]));
  assert.ok(Math.abs(mid[c] - expected) < 0.01, `yellow steel median channel ${c} → ${mid[c]} vs ${expected}`);
}
const [bright, dark] = [plateTintApply(yellow, median * 1.3), plateTintApply(yellow, median * 0.75)];
assert.ok(bright.every((v, i) => v > dark[i]), 'brighter texels stay brighter');
const blueMid = plateTintApply(plateTintMatrix('blue', 'bumper'), plateTintTarget('blue') / plateTintLift('bumper', 'blue'));
assert.ok(Math.max(...blueMid) < 0.5, `blue bumpers read deep, not pastel (${blueMid})`);
assert.deepEqual(plateTintMatrix('black', 'bumper'), PLATE_TINT_IDENTITY, 'Custom black keeps the original texture');
const blackMid = plateTintApply(plateTintMatrixForFill(C.PLATE_COLOURS.black.fill, 'bumper'), 1 / plateTintLift('bumper', 'black'));
assert.ok(Math.max(...blackMid) < 0.25, `black iron reads black, not raw grey (${blackMid})`);
assert.equal(compact.svg.querySelectorAll('image.barbell-shaft').length, 1, 'one rendered shaft sprite');
assert.equal(compact.svg.querySelectorAll('image.barbell-sleeve, image.barbell-sleeve-near').length, 2, 'a far and a near sleeve sprite');
assert.ok([...compact.svg.querySelectorAll('.barbell-plate-hub')].every(hub=>!hub.hasAttribute('filter')),
  'the photographic hub keeps its original metal color');
assert.deepEqual(open.discs.filter(d=>d.side===1).map(d=>d.plate.value), [45,10,25,2.5]);
assert.deepEqual(open.discs.map(d=>d.radius), closed.discs.map(d=>d.radius));
assert.ok(open.width > closed.width);
for (let i = 1; i < open.discs.length; i++) {
  const left = open.discs[i-1], right = open.discs[i];
  assert.ok(right.x - right.faceRadius - right.depth/2 - (left.x + left.faceRadius + left.depth/2) >= 22 - 1e-8,
    'exploded change plates remain visible beside larger plates on either side');
}
for (const d of open.discs) {
  const mirror = open.discs.find(m => m.side === -d.side && m.index === d.index);
  assert.equal(mirror.x, -d.x);
  assert.equal(mirror.radius, d.radius);
  assert.ok(Math.abs(d.x)+d.faceRadius+d.depth < open.width/2);
}
const five = { value:5, unit:'kg' };
assert.equal(plateGeometry(five,'bumper').diameter,450);
assert.equal(plateGeometry(five,'steel').diameter,230);
const mixed = barbellScene(C.enteredPlateSolution(C.BARS.bar20kg,[{plate:five,count:1}]), 'bumper', true,
  { '5-kg': { diameter:230, thickness:20 } });
assert.equal(mixed.discs[0].radius,230*.18);
let calls=0;
const stage = B.barbellStage(B.barbellSVG(solution,'full','bumper'), {onExpand:()=>calls++,containerWidth:390});
assert.equal(stage.querySelector('.barbell-stage-footer').textContent, 'Larger view ↗', 'one inspection prompt');
assert.equal(stage.querySelector('.barbell-stage-footer').childElementCount, 1);
assert.equal(stage.querySelector('.barbell-expand').getAttribute('aria-label'), 'Inspect loaded bar and explode plates');
assert.equal(stage.querySelector('.barbell-expand').textContent, 'Larger view ↗');
stage.querySelector('.barbell-expand').click();
assert.equal(calls,1);
const inspector = B.barbellStage(B.barbellSVG(solution,'full','bumper'), {emphasis:'expanded'});
// The inspection opens straight ahead, assembled; the tap explodes it.
assert.equal(inspector.querySelector('svg.realistic').dataset.exploded,'false', 'the inspection opens assembled');
assert.equal(inspector.querySelector('.barbell-inspection-surface').style.minWidth, '0px');
const toggle = inspector.querySelector('.barbell-explode');
assert.equal(toggle.getAttribute('aria-pressed'),'false');
assert.match(toggle.getAttribute('aria-label'), /Explode plates/);
toggle.click();
assert.equal(inspector.querySelector('svg.realistic').dataset.exploded,'true');
assert.equal(toggle.getAttribute('aria-pressed'),'true');
assert.equal(inspector.querySelectorAll('svg.realistic .barbell-plate-face').length, counts.length, 'exploded inspection isolates the near sleeve');
assert.equal(inspector.querySelectorAll('.barbell-plate-body[data-side="right"]').length, 0);
assert.deepEqual([...inspector.querySelectorAll('.barbell-disc-caption')].map(n => n.textContent),
  counts.map(({plate}) => C.plateLabel(plate)), 'each photo has an exact, legible caption');
assert.equal(inspector.querySelectorAll('.barbell-stack-list li').length,4);
assert.equal(JSON.stringify(solution), before);
// A focusable plate can be activated to hear its name without flipping the
// view, and the toggle's accessible name carries its visible text.
{
  const plate = inspector.querySelector('.barbell-disc-caption[tabindex="0"]');
  plate.dispatchEvent(new plate.ownerDocument.defaultView.Event('click', { bubbles: true }));
}
assert.equal(inspector.querySelector('svg.realistic').dataset.exploded,'true', 'activating a plate does not flip the inspection');
assert.ok(toggle.getAttribute('aria-label').includes(toggle.textContent), 'the toggle is named by its visible text');
assert.match(toggle.getAttribute('aria-label'), /Assemble bar/);
toggle.click();
assert.equal(inspector.querySelector('svg.realistic').dataset.exploded,'false');
const firstIDs=[...inspector.querySelectorAll('[id]')].map(x=>x.id);
const secondIDs=[...B.barbellSVG(solution,'full').svg.querySelectorAll('[id]')].map(x=>x.id);
assert.ok(!secondIDs.some(id=>firstIDs.includes(id)), 'multiple views never collide in SVG paint-server IDs');
assert.equal(inspector.querySelectorAll('image.barbell-collar, image.barbell-collar-near').length,2);
// Inspection captions represent individual discs, with exact custom values
// and units, independently of the projected/foreshortened artwork text.
const customSolution = C.enteredPlateSolution(C.BARS.bar45lb, [
  { plate: { value: 20, unit: 'kg' }, count: 2 },
  { plate: { value: 0.625, unit: 'kg' }, count: 1 },
]);
const customBefore = JSON.stringify(customSolution);
const customInspector = B.barbellStage(B.barbellSVG(customSolution, 'full', 'bumper'), { emphasis: 'expanded' });
customInspector.querySelector('.barbell-explode').click();
assert.deepEqual([...customInspector.querySelectorAll('.barbell-disc-caption')].map(n => n.textContent),
  ['20 kg', '20 kg', '0.625 kg'], 'each disc has its own exact, unscaled caption');
assert.equal(customInspector.querySelector('.barbell-inspection-surface').style.minWidth, '368px', 'three discs retain fixed-size, nonoverlapping captions');
assert.match(customInspector.querySelector('.barbell-stack-list').textContent, /0\.625 kg × 1 per side/, 'inspection list retains exact custom precision');
assert.equal(customInspector.querySelectorAll('.barbell-backdrop, .barbell-reset-view').length, 0);
customInspector.querySelector('.barbell-explode').click();
assert.ok(customInspector.querySelector('.barbell-disc-captions').hidden, 'assembled view keeps captions quiet');
const dialog = document.createElement('div');
dialog.tabIndex = -1;
dialog.append(customInspector);
document.body.append(dialog);
customInspector.querySelector('.barbell-stage-track').click();
assert.equal(customInspector.querySelector('.barbell-explode').getAttribute('aria-pressed'), 'true',
  'tapping artwork inside the focusable app dialog still opens inspection');
assert.equal(JSON.stringify(customSolution), customBefore, 'inspection never edits the loadout');
const worker=readFileSync(new URL('../app/sw.js',import.meta.url),'utf8');
for (const asset of ['js/barbell-scene.js','js/plate-art.js']) assert.ok(worker.includes(`"${asset}"`));
for (const file of readdirSync(new URL('../app/assets/astra/', import.meta.url))) {
  assert.ok(worker.includes(`"assets/astra/${file}"`), `${file} precached`);
}
console.log('Barbell inspection geometry, identity, controls, and offline assets passed');
