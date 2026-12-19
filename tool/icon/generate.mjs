// Generates every platform's app icon from the vector design below.
//
//   node tool/icon/generate.mjs            write the icons into the platform folders
//   node tool/icon/generate.mjs --preview <out.png> [--no-write]
//                                          also (or only) write a preview sheet
//
// Renders with Playwright's Chromium (`npm i -g playwright` and
// `npx playwright install chromium`); PNG and ICO files are encoded here.

import { createRequire } from 'node:module';
import { execSync } from 'node:child_process';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import zlib from 'node:zlib';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const require = createRequire(import.meta.url);
const { chromium } = require(join(execSync('npm root -g').toString().trim(), 'playwright'));

// ---- Design (1024 x 1024 canvas) -------------------------------------------

const C = 512;
const COLORS = { from: '#3B1FA3', to: '#0E9AA7' };

const polar = (r, deg) => {
  const a = (deg * Math.PI) / 180;
  return [C + r * Math.cos(a), C + r * Math.sin(a)];
};
const f = (n) => n.toFixed(1);

// Two arrows chasing each other round a MIDI (5-pin DIN) socket: the interface
// handed from one device to the next. `bold` thickens it for 32 px and below;
// `tiny` keeps only the socket, for 24 px and below.
function glyph({ bold = false, tiny = false } = {}) {
  if (tiny) return socket({ disc: 430, pinR: 76, pinRing: 240, notchW: 124, notchH: 150 });
  const R = bold ? 360 : 372; // arrow ring radius
  const w = bold ? 88 : 60; // arrow stroke
  const head = bold ? 92 : 72; // arrowhead half width
  const headLen = bold ? 30 : 24; // arrowhead length, degrees
  const disc = bold ? 232 : 214; // socket radius
  const pinR = bold ? 40 : 30;
  const pinRing = bold ? 128 : 126;

  const arrow = (start, end) => {
    const [x1, y1] = polar(R, start);
    const [x2, y2] = polar(R, end);
    const [tx, ty] = polar(R, end + headLen);
    const [ox, oy] = polar(R + head, end - 1);
    const [ix, iy] = polar(R - head, end - 1);
    return (
      `<path d="M${f(x1)} ${f(y1)} A${R} ${R} 0 0 1 ${f(x2)} ${f(y2)}" fill="none" ` +
      `stroke="#fff" stroke-width="${w}" stroke-linecap="round"/>` +
      `<path d="M${f(ox)} ${f(oy)} L${f(tx)} ${f(ty)} L${f(ix)} ${f(iy)} Z" fill="#fff" ` +
      `stroke="#fff" stroke-width="${bold ? 14 : 10}" stroke-linejoin="round"/>`
    );
  };

  return (
    socket({ disc, pinR, pinRing, notchW: bold ? 76 : 64, notchH: bold ? 62 : 52 }) +
    arrow(208, 332 - 24) +
    arrow(28, 152 - 24)
  );
}

// The socket: pins on the upper half circle and a key notch at the bottom, as
// on a 5-pin DIN socket. Pins and notch are cut out so the background shows.
function socket({ disc, pinR, pinRing, notchW, notchH }) {
  const pins = [180, 225, 270, 315, 360]
    .map((a) => polar(pinRing, a))
    .map(([x, y]) => `<circle cx="${f(x)}" cy="${f(y)}" r="${pinR}" fill="#000"/>`)
    .join('');
  const notch =
    `<rect x="${f(C - notchW / 2)}" y="${f(C + disc - notchH)}" width="${notchW}" ` +
    `height="${notchH + 40}" rx="${f(notchW / 5)}" fill="#000"/>`;
  return (
    `<mask id="socket" maskUnits="userSpaceOnUse" x="0" y="0" width="1024" height="1024">` +
    `<circle cx="${C}" cy="${C}" r="${disc}" fill="#fff"/>${pins}${notch}</mask>` +
    `<circle cx="${C}" cy="${C}" r="${disc}" fill="#fff" mask="url(#socket)"/>`
  );
}

const gradient =
  `<linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">` +
  `<stop offset="0" stop-color="${COLORS.from}"/><stop offset="1" stop-color="${COLORS.to}"/>` +
  `</linearGradient>`;

const svg = (body, defs = '') =>
  `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">` +
  `<defs>${gradient}${defs}</defs>${body}</svg>`;

const scaled = (s, opts) =>
  `<g transform="translate(${C} ${C}) scale(${s}) translate(${-C} ${-C})">${glyph(opts)}</g>`;

const VARIANTS = {
  // Square, opaque: iOS masks the corners itself.
  ios: (o) => svg(`<rect width="1024" height="1024" fill="url(#bg)"/>${scaled(0.8, o)}`),
  // Rounded tile: Windows (window, taskbar, tray) and Android before 8.0.
  tile: (o) =>
    svg(`<rect width="1024" height="1024" rx="${o.bold ? 160 : 224}" fill="url(#bg)"/>${scaled(o.bold ? 0.9 : 0.8, o)}`),
  // macOS Big Sur grid: 824 px rounded square with a soft shadow.
  macos: (o) =>
    svg(
      `<rect x="100" y="100" width="824" height="824" rx="185" fill="url(#bg)" filter="url(#shadow)"/>` +
        scaled(0.66, o),
      `<filter id="shadow" x="-20%" y="-20%" width="140%" height="140%">` +
        `<feDropShadow dx="0" dy="10" stdDeviation="12" flood-color="#000" flood-opacity="0.3"/></filter>`,
    ),
  // Android adaptive icon layers (108 dp, launcher masks to the inner 72 dp).
  androidBackground: () => svg(`<rect width="1024" height="1024" fill="url(#bg)"/>`),
  androidForeground: (o) => svg(scaled(0.58, o)),
};

// ---- Rendering ---------------------------------------------------------------

async function renderAll(jobs) {
  const browser = await chromium.launch();
  const page = await browser.newPage();
  const out = [];
  for (const { svg: source, size } of jobs) {
    const b64 = await page.evaluate(
      async ({ source, size }) => {
        const img = new Image();
        img.src = 'data:image/svg+xml;base64,' + btoa(source);
        await img.decode();
        const canvas = new OffscreenCanvas(size, size);
        const ctx = canvas.getContext('2d');
        ctx.imageSmoothingQuality = 'high';
        ctx.drawImage(img, 0, 0, size, size);
        const data = ctx.getImageData(0, 0, size, size).data;
        let s = '';
        for (let i = 0; i < data.length; i += 0x8000) {
          s += String.fromCharCode.apply(null, data.subarray(i, i + 0x8000));
        }
        return btoa(s);
      },
      { source, size },
    );
    out.push(Buffer.from(b64, 'base64'));
  }
  await browser.close();
  return out;
}

// ---- Encoders ----------------------------------------------------------------

function png(rgba, size, { alpha = true } = {}) {
  const channels = alpha ? 4 : 3;
  const raw = Buffer.alloc((size * channels + 1) * size);
  for (let y = 0, o = 0; y < size; y++) {
    raw[o++] = 0;
    for (let x = 0; x < size; x++) {
      const i = (y * size + x) * 4;
      raw[o++] = rgba[i];
      raw[o++] = rgba[i + 1];
      raw[o++] = rgba[i + 2];
      if (alpha) raw[o++] = rgba[i + 3];
    }
  }
  const chunk = (type, data) => {
    const len = Buffer.alloc(4);
    len.writeUInt32BE(data.length);
    const body = Buffer.concat([Buffer.from(type, 'ascii'), data]);
    const crc = Buffer.alloc(4);
    crc.writeUInt32BE(zlib.crc32(body));
    return Buffer.concat([len, body, crc]);
  };
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(size, 0);
  ihdr.writeUInt32BE(size, 4);
  ihdr[8] = 8;
  ihdr[9] = alpha ? 6 : 2;
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', ihdr),
    chunk('IDAT', zlib.deflateSync(raw, { level: 9 })),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

function ico(images) {
  const header = Buffer.alloc(6 + 16 * images.length);
  header.writeUInt16LE(1, 2);
  header.writeUInt16LE(images.length, 4);
  let offset = header.length;
  images.forEach(({ size, data }, i) => {
    const e = 6 + 16 * i;
    header[e] = size >= 256 ? 0 : size;
    header[e + 1] = size >= 256 ? 0 : size;
    header.writeUInt16LE(1, e + 4);
    header.writeUInt16LE(32, e + 6);
    header.writeUInt32LE(data.length, e + 8);
    header.writeUInt32LE(offset, e + 12);
    offset += data.length;
  });
  return Buffer.concat([header, ...images.map((i) => i.data)]);
}

// ---- Targets -----------------------------------------------------------------

// Small sizes get a heavier glyph; the smallest only the socket.
const opts = (size) => ({ bold: size <= 32, tiny: size <= 24 });

const jobs = [];
const add = (variant, size, write) => jobs.push({ svg: VARIANTS[variant](opts(size)), size, write });
const file = (rel) => (data) => {
  const p = join(root, rel);
  mkdirSync(dirname(p), { recursive: true });
  writeFileSync(p, data);
};

// iOS: sizes from the asset catalog; no alpha (App Store requirement).
const iosSet = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
for (const { filename } of JSON.parse(readFileSync(join(root, iosSet, 'Contents.json'))).images) {
  const [, pt, scale] = filename.match(/(\d+(?:\.\d+)?)x\1@(\d)x/);
  const size = Math.round(pt * scale);
  add('ios', size, (rgba) => file(`${iosSet}/${filename}`)(png(rgba, size, { alpha: false })));
}

// macOS.
for (const size of [16, 32, 64, 128, 256, 512, 1024]) {
  add('macos', size, (rgba) =>
    file(`macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_${size}.png`)(png(rgba, size)),
  );
}

// Android: legacy icon plus adaptive layers; `mipmap-anydpi-v26/ic_launcher.xml`
// stacks them and reuses the foreground as the themed (monochrome) icon.
const res = 'android/app/src/main/res';
for (const [dpi, scale] of Object.entries({ mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 })) {
  const legacy = 48 * scale;
  const layer = 108 * scale;
  add('tile', legacy, (rgba) => file(`${res}/mipmap-${dpi}/ic_launcher.png`)(png(rgba, legacy)));
  add('androidBackground', layer, (rgba) =>
    file(`${res}/mipmap-${dpi}/ic_launcher_background.png`)(png(rgba, layer)),
  );
  add('androidForeground', layer, (rgba) =>
    file(`${res}/mipmap-${dpi}/ic_launcher_foreground.png`)(png(rgba, layer)),
  );
}

// Windows: one .ico for the window, taskbar and tray.
const icoSizes = [16, 20, 24, 32, 40, 48, 64, 128, 256];
const icoImages = [];
for (const size of icoSizes) {
  add('tile', size, (rgba) => {
    icoImages.push({ size, data: png(rgba, size) });
    if (icoImages.length === icoSizes.length) {
      file('windows/runner/resources/app_icon.ico')(ico(icoImages));
    }
  });
}

// ---- Main --------------------------------------------------------------------

const args = process.argv.slice(2);
const previewAt = args.indexOf('--preview');

if (previewAt >= 0) {
  // Every variant at real pixel size, enlarged without smoothing beside it.
  const masked =
    `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024"><defs>${gradient}</defs>` +
    `<clipPath id="m"><circle cx="512" cy="512" r="341"/></clipPath><g clip-path="url(#m)">` +
    `<rect width="1024" height="1024" fill="url(#bg)"/>${scaled(0.58, {})}</g></svg>`;
  const cells = [
    { svg: VARIANTS.ios(opts(180)), size: 180, zoom: 1 },
    { svg: VARIANTS.macos(opts(256)), size: 256, zoom: 1 },
    { svg: masked, size: 160, zoom: 1 },
    ...[64, 48, 32, 24, 16].map((size) => ({ svg: VARIANTS.tile(opts(size)), size, zoom: 1 })),
    ...[32, 24, 16].map((size) => ({ svg: VARIANTS.tile(opts(size)), size, zoom: 5 })),
  ];
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1500, height: 300 } });
  await page.setContent('<body style="margin:0;background:#e8e8ec;display:flex;gap:24px;align-items:center;padding:24px"></body>');
  await page.evaluate(async (cells) => {
    for (const { svg, size, zoom } of cells) {
      const img = new Image();
      img.src = 'data:image/svg+xml;base64,' + btoa(svg);
      await img.decode();
      const canvas = document.createElement('canvas');
      canvas.width = canvas.height = size;
      canvas.style.cssText = `width:${size * zoom}px;height:${size * zoom}px;image-rendering:pixelated`;
      canvas.getContext('2d').drawImage(img, 0, 0, size, size);
      document.body.append(canvas);
    }
  }, cells);
  await page.screenshot({ path: args[previewAt + 1] });
  await browser.close();
}

if (!args.includes('--no-write')) {
  const pixels = await renderAll(jobs);
  jobs.forEach((job, i) => job.write(pixels[i]));
  // The website (site/): the same tile as a vector, for its favicon and header.
  file('site/icon.svg')(VARIANTS.tile({}) + '\n');
  console.log(`wrote ${jobs.length} images`);
}
