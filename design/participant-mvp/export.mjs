import { readFile, writeFile } from 'node:fs/promises';
import { runInNewContext } from 'node:vm';

const target = new URL('./', import.meta.url);
const source = await readFile(new URL('screen-kit.js', target), 'utf8');
const kit = runInNewContext(source + '\nMolterraKit');
for (const [index, key] of kit.order.entries()) {
  const file = String(index + 1).padStart(2, '0') + '-' + key + '.svg';
  await writeFile(new URL('screens/' + file, target), kit.svg(key, kit.previewState(key)));
}
const prototype = new URL('prototype.html', target);
const html = await readFile(prototype, 'utf8');
const script = /(<script id="screen-kit">)[\s\S]*?(<\/script>)/;
if (!script.test(html)) throw new Error('Embedded screen-kit script was not found.');
await writeFile(prototype, html.replace(script, (_, head, tail) => head + source + tail));

const [flag, boardFile] = process.argv.slice(2);
if (flag === '--board' && boardFile) {
  const keys = ['start','inbox','review','receipt','history','reminders','verify','privacy','linkage','handoff','exception','remove'];
  const screens = keys.map((key, index) => {
    const x = 60 + (index % 4) * 440;
    const y = 170 + Math.floor(index / 4) * 940;
    const screen = kit.svg(key, kit.previewState(key));
    return `<g transform="translate(${x} ${y})"><text y="-20" font-weight="600" fill="#21302B" font-size="21">${kit.names[key]}</text><rect x="-1" y="-1" width="392" height="846" fill="#D8DBD2"/>${screen}</g>`;
  });
  const board = `<svg xmlns="http://www.w3.org/2000/svg" width="1830" height="2974" viewBox="0 0 1830 2974" font-family="Inter,Arial,sans-serif"><rect width="1830" height="2974" fill="#EAECE5"/><text x="60" y="64" fill="#1F4A3D" font-size="42" font-weight="600">Molterra · Participant MVP</text><text x="60" y="102" fill="#55605A" font-size="20">Design review · Synthetic checkout, simulated USD credit, proposed study-scoped linkage.</text>${screens.join('')}</svg>`;
  await writeFile(boardFile, board);
}
