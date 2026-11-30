import { crc32 } from 'node:zlib';

// Shipout positions from the final XeTeX page, expressed in the solution column's coordinate system.
export function readFigureBounds(log) {
  const figures = new Map();
  for (const match of log.matchAll(/^YGGFIG:(\d+):([slre]):(-?\d+)\s*$/gm)) {
    const id = Number(match[1]);
    const edges = figures.get(id) || {};
    const edge = match[2];
    edges[edge] = edge in edges ? NaN : Number(match[3]);
    figures.set(id, edges);
  }
  const bounds = [];
  for (const [id, { s, l, r, e }] of figures) {
    if (!(s <= l && l < r && r <= e)) continue;
    const relative = (x) => Math.round(1000 * (x - s) / (e - s));
    bounds.push([id, relative(l), relative(r)]);
  }
  return bounds;
}

// Keep the measurements with the exact raster that the student and reviewer receive.
export function attachFigureBounds(png, bounds) {
  if (!bounds?.length) return png;
  const iend = png.length - 12;
  if (iend < 8 || png.toString('ascii', iend + 4, iend + 8) !== 'IEND') throw Error('Invalid PNG trailer');
  const payload = Buffer.from('tEXtygg.figure.bounds\0' + JSON.stringify(bounds), 'ascii');
  const chunk = Buffer.alloc(payload.length + 8);
  chunk.writeUInt32BE(payload.length - 4);
  payload.copy(chunk, 4);
  chunk.writeUInt32BE(crc32(payload), chunk.length - 4);
  return Buffer.concat([png.subarray(0, iend), chunk, png.subarray(iend)]);
}
