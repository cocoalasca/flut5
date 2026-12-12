#!/usr/bin/env node
// Pure Node.js PNG decoder and exact per-pixel RGBA diff verifier (zero deps).
import fs from 'node:fs';
import zlib from 'node:zlib';

const PNG_SIG = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);

function paethPredictor(a, b, c) {
  const p = a + b - c;
  const pa = Math.abs(p - a);
  const pb = Math.abs(p - b);
  const pc = Math.abs(p - c);
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

/**
 * Decodes a non-interlaced PNG (colorType 0, 2, 4, or 6) into RGBA samples.
 *
 * It may have 8 or 16 bits per channel: macOS stores what it shows on a screen
 * with wide colours in 16.
 * @param {Buffer} buf
 * @returns {{ width: number, height: number, rgba: Uint8Array | Uint16Array, opaque: number }}
 */
export function decodePng(buf) {
  if (buf.length < 8 || !buf.subarray(0, 8).equals(PNG_SIG)) {
    throw new Error('Invalid PNG signature');
  }
  let width = 0;
  let height = 0;
  let bitDepth = 0;
  let colorType = 0;
  let interlace = 0;
  const idatChunks = [];

  let offset = 8;
  while (offset + 8 <= buf.length) {
    const length = buf.readUInt32BE(offset);
    const type = buf.subarray(offset + 4, offset + 8).toString('ascii');
    const dataStart = offset + 8;
    const dataEnd = dataStart + length;
    if (dataEnd + 4 > buf.length) break;

    if (type === 'IHDR') {
      width = buf.readUInt32BE(dataStart);
      height = buf.readUInt32BE(dataStart + 4);
      bitDepth = buf[dataStart + 8];
      colorType = buf[dataStart + 9];
      interlace = buf[dataStart + 12];
    } else if (type === 'IDAT') {
      idatChunks.push(buf.subarray(dataStart, dataEnd));
    } else if (type === 'IEND') {
      break;
    }
    offset = dataEnd + 4;
  }

  if (width <= 0 || height <= 0) {
    throw new Error('Missing IHDR chunk');
  }
  if ((bitDepth !== 8 && bitDepth !== 16) || interlace !== 0) {
    throw new Error(`Unsupported PNG format: bitDepth=${bitDepth}, interlace=${interlace}`);
  }
  const sampleBytes = bitDepth / 8;
  const channels = colorType === 6 ? 4 : colorType === 2 ? 3 : colorType === 4 ? 2 : colorType === 0 ? 1 : 0;
  if (channels === 0) {
    throw new Error(`Unsupported PNG colorType=${colorType}`);
  }

  const raw = zlib.inflateSync(Buffer.concat(idatChunks));
  const stride = width * channels * sampleBytes;
  const bpp = channels * sampleBytes;
  const recon = new Uint8Array(height * stride);

  let inPos = 0;
  for (let y = 0; y < height; y++) {
    const filter = raw[inPos++];
    const rowStart = y * stride;
    const prevStart = (y - 1) * stride;
    for (let x = 0; x < stride; x++) {
      const byte = raw[inPos++];
      const a = x >= bpp ? recon[rowStart + x - bpp] : 0;
      const b = y > 0 ? recon[prevStart + x] : 0;
      const c = (x >= bpp && y > 0) ? recon[prevStart + x - bpp] : 0;
      let val;
      if (filter === 0) val = byte;
      else if (filter === 1) val = (byte + a) & 0xff;
      else if (filter === 2) val = (byte + b) & 0xff;
      else if (filter === 3) val = (byte + ((a + b) >> 1)) & 0xff;
      else if (filter === 4) val = (byte + paethPredictor(a, b, c)) & 0xff;
      else throw new Error(`Unknown PNG filter type ${filter}`);
      recon[rowStart + x] = val;
    }
  }

  const opaque = 2 ** bitDepth - 1;
  const samples = bitDepth === 8 ? recon : bigEndianSamples(recon);
  if (colorType === 6) {
    return { width, height, rgba: samples, opaque };
  }
  const rgba = new samples.constructor(width * height * 4);
  for (let i = 0, p = 0; i < width * height; i++, p += 4) {
    if (colorType === 2) {
      const s = i * 3;
      rgba[p] = samples[s];
      rgba[p + 1] = samples[s + 1];
      rgba[p + 2] = samples[s + 2];
      rgba[p + 3] = opaque;
    } else if (colorType === 4) {
      const s = i * 2;
      rgba[p] = samples[s];
      rgba[p + 1] = samples[s];
      rgba[p + 2] = samples[s];
      rgba[p + 3] = samples[s + 1];
    } else {
      const v = samples[i];
      rgba[p] = v;
      rgba[p + 1] = v;
      rgba[p + 2] = v;
      rgba[p + 3] = opaque;
    }
  }
  return { width, height, rgba, opaque };
}

function bigEndianSamples(bytes) {
  const samples = new Uint16Array(bytes.length / 2);
  for (let i = 0; i < samples.length; i++) samples[i] = (bytes[2 * i] << 8) | bytes[2 * i + 1];
  return samples;
}

/**
 * Compares two PNGs pixel by pixel. Every difference counts, however small;
 * its size is given in steps of 1/255.
 */
export function diffPngBuffers(bufA, bufB) {
  const a = decodePng(bufA);
  const b = decodePng(bufB);
  if (a.opaque !== b.opaque) {
    throw new Error(`Can't compare ${a.opaque + 1} with ${b.opaque + 1} steps per channel`);
  }
  if (a.width !== b.width || a.height !== b.height) {
    return {
      width: a.width,
      height: a.height,
      ref_width: b.width,
      ref_height: b.height,
      size_mismatch: true,
      total_pixels: a.width * a.height,
      differing_pixels: a.width * a.height,
      max_channel_diff: 255,
      mean_abs_error: 255,
      psnr_db: 0,
    };
  }
  const totalPixels = a.width * a.height;
  let differingPixels = 0;
  let maxDiff = 0;
  let sumAbs = 0;
  let sumSq = 0;
  const da = a.rgba;
  const db = b.rgba;
  for (let i = 0; i < da.length; i += 4) {
    const dr = Math.abs(da[i] - db[i]);
    const dg = Math.abs(da[i + 1] - db[i + 1]);
    const dd = Math.abs(da[i + 2] - db[i + 2]);
    const dal = Math.abs(da[i + 3] - db[i + 3]);
    if (dr !== 0 || dg !== 0 || dd !== 0 || dal !== 0) {
      differingPixels++;
      const m = Math.max(dr, dg, dd, dal);
      if (m > maxDiff) maxDiff = m;
    }
    sumAbs += dr + dg + dd + dal;
    sumSq += dr * dr + dg * dg + dd * dd + dal * dal;
  }
  const channels = totalPixels * 4;
  const step = 255 / a.opaque;
  const mae = channels > 0 ? (sumAbs * step) / channels : 0;
  const mse = channels > 0 ? (sumSq * step * step) / channels : 0;
  const psnr = mse === 0 ? Infinity : 10 * Math.log10((255 * 255) / mse);
  return {
    width: a.width,
    height: a.height,
    total_pixels: totalPixels,
    differing_pixels: differingPixels,
    max_channel_diff: Number((maxDiff * step).toFixed(2)),
    mean_abs_error: Number(mae.toFixed(6)),
    psnr_db: mse === 0 ? null : Number(psnr.toFixed(2)),
    exact_match: differingPixels === 0,
  };
}

export function diffPngFiles(fileA, fileB) {
  return diffPngBuffers(fs.readFileSync(fileA), fs.readFileSync(fileB));
}

// CLI mode: node bench/pixel_diff.mjs <candidate.png> <reference.png>
if (import.meta.url === `file://${process.argv[1]}`) {
  const [fileA, fileB] = process.argv.slice(2);
  if (!fileA || !fileB) {
    console.error('Usage: node bench/pixel_diff.mjs <candidate.png> <reference.png>');
    process.exit(2);
  }
  const result = diffPngFiles(fileA, fileB);
  console.log(JSON.stringify(result, null, 2));
  process.exit(result.exact_match ? 0 : 1);
}
