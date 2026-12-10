import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { runInNewContext } from 'node:vm';

const [flag, outputFile] = process.argv.slice(2);
if (flag && (!['--board', '--figma', '--plugin'].includes(flag) || !outputFile)) {
  throw new Error('Usage: node export.mjs [--board output.svg | --figma output.js | --plugin plugin-directory]');
}

const target = new URL('./', import.meta.url);
const keys = ['offer', 'merchant', 'history', 'reminder', 'privacy', 'study'];
const assets = await Promise.all(keys.map(async key => {
  const bytes = await readFile(new URL('art/' + key + '.png', target));
  return [key, 'data:image/png;base64,' + bytes.toString('base64')];
}));
const screens = await readFile(new URL('screen-kit.js', target), 'utf8');
const source = 'const MolterraArt = ' + JSON.stringify(Object.fromEntries(assets)) + ';\n' + screens;
if (flag === '--figma' || flag === '--plugin') {
  const renderer = await readFile(new URL('figma-render.js', target), 'utf8');
  const bundle = source + '\n' + renderer;
  if (flag === '--figma') {
    await writeFile(outputFile, bundle);
  } else {
    // Compile modern JS for Figma's development-plugin sandbox.
    const { default: ts } = await import('typescript');
    const code = ts.transpileModule(bundle + '\nimportMolterraParticipantPage();', {
      compilerOptions: { target: ts.ScriptTarget.ES2017, module: ts.ModuleKind.None }
    }).outputText;
    const manifest = {
      name: 'Molterra participant prototype',
      id: 'molterra-participant-prototype-dev',
      api: '1.0.0', editorType: ['figma'], main: 'code.js',
      documentAccess: 'dynamic-page', networkAccess: { allowedDomains: ['none'] },
      menu: [
        { name: 'Refresh the participant page', command: 'refresh' },
        { name: 'Create on a new page', command: 'new' }
      ]
    };
    await mkdir(outputFile, { recursive: true });
    await writeFile(join(outputFile, 'code.js'), code);
    await writeFile(join(outputFile, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n');
  }
  process.exit(0);
}
const html = await readFile(new URL('prototype.html', target), 'utf8');
const kit = runInNewContext(source + '\nMolterraKit');

function withLicense(svg, license) {
  const escaped = license.replaceAll('&', '&amp;').replaceAll('<', '&lt;');
  return svg.replace(/^(<svg\b[^>]*>)/, (_, tag) => tag + '<metadata>' + escaped + '</metadata>');
}

for (const [index, key] of kit.order.entries()) {
  const file = String(index + 1).padStart(2, '0') + '-' + key + '.svg';
  await writeFile(new URL('screens/' + file, target), kit.svg(key, kit.previewState(key)));
}

const script = /(<script id="screen-kit">)[\s\S]*?(<\/script>)/;
if (!script.test(html)) throw new Error('Embedded screen kit is missing.');
const prototype = html.replace(script, (_, head, tail) => head + source + tail);
await writeFile(new URL('prototype.html', target), prototype);

if (flag === '--board') {
  const cols = 4;
  const width = 1840;
  const height = 2960;
  const screenWidth = kit.W;
  const screenHeight = kit.H;
  const keys = ['start', 'verify', 'inbox', 'review', 'receipt', 'history', 'privacy', 'reminders', 'linkage', 'handoff', 'exception', 'remove'];
  const frames = keys.map((key, index) => {
    const x = 64 + (index % cols) * 440;
    const y = 178 + Math.floor(index / cols) * 930;
    const svg = kit.svg(key, kit.previewState(key));
    return `<g transform="translate(${x} ${y})">
      <text y="-18" font-size="21" font-weight="650" letter-spacing="-.6">${kit.names[key]}</text>
      <rect x="-1" y="-1" width="${screenWidth + 2}" height="${screenHeight + 2}" fill="#d5d5d5"/>
      ${svg}
    </g>`;
  });
  const fontFace = html.match(/@font-face\s*\{[^}]+\}/)?.[0];
  if (!fontFace) throw new Error('Embedded preview font is missing.');
  const board = `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}" font-family="DM Sans, Arial, sans-serif" fill="#111">
    <style>${fontFace}</style>
    <rect width="100%" height="100%" fill="#f2f2f2"/>
    <text x="64" y="83" font-size="54" font-weight="750" letter-spacing="-2.2">Molterra participant app</text>
    ${frames.join('\n')}
  </svg>`;
  const fontLicense = html.match(/<!-- DM Sans,([\s\S]*?)-->/)?.[1] || '';
  await writeFile(outputFile, withLicense(board, 'DM Sans,' + fontLicense));
}
