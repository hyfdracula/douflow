/**
 * 纯 ArkTS 国密 SM3 摘要算法实现（零第三方依赖，严格模式）。
 * Adapted from Evil0ctal/Douyin_TikTok_Download_API (Apache-2.0) and
 * JoeanAmier/TikTokDownloader (GPL-3.0).
 */

const SM3_IV: number[] = [
  0x7380166f,
  0x4914b2b9,
  0x172442d7,
  0xda8a0600,
  0xa96f30bc,
  0x163138aa,
  0xe38dee4d,
  0xb0fb0e4e
];

const T0: number = 0x79cc4519;
const T1: number = 0x7a879d8a;

function rotl(value: number, bits: number): number {
  const b: number = bits % 32;
  if (b === 0) {
    return value >>> 0;
  }
  return (((value << b) | (value >>> (32 - b))) >>> 0);
}

function ff(index: number, x: number, y: number, z: number): number {
  if (index < 16) {
    return (x ^ y ^ z) >>> 0;
  }
  return ((x & y) | (x & z) | (y & z)) >>> 0;
}

function gg(index: number, x: number, y: number, z: number): number {
  if (index < 16) {
    return (x ^ y ^ z) >>> 0;
  }
  return ((x & y) | ((~x) & z)) >>> 0;
}

export function utf8EncodeBytes(text: string): number[] {
  const out: number[] = [];
  for (let i: number = 0; i < text.length; i++) {
    let code: number = text.charCodeAt(i);
    if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.length) {
      const low: number = text.charCodeAt(i + 1);
      if (low >= 0xdc00 && low <= 0xdfff) {
        code = ((code - 0xd800) << 10) + (low - 0xdc00) + 0x10000;
        i += 1;
      }
    }
    if (code < 0x80) {
      out.push(code);
    } else if (code < 0x800) {
      out.push(0xc0 | (code >>> 6));
      out.push(0x80 | (code & 0x3f));
    } else if (code < 0x10000) {
      out.push(0xe0 | (code >>> 12));
      out.push(0x80 | ((code >>> 6) & 0x3f));
      out.push(0x80 | (code & 0x3f));
    } else {
      out.push(0xf0 | (code >>> 18));
      out.push(0x80 | ((code >>> 12) & 0x3f));
      out.push(0x80 | ((code >>> 6) & 0x3f));
      out.push(0x80 | (code & 0x3f));
    }
  }
  return out;
}

function compress(state: number[], block: number[], offset: number): number[] {
  const w: number[] = new Array<number>(68);
  const w1: number[] = new Array<number>(64);
  for (let i: number = 0; i < 16; i++) {
    const p: number = offset + i * 4;
    w[i] = (((block[p] << 24) | (block[p + 1] << 16) | (block[p + 2] << 8) | block[p + 3]) >>> 0);
  }
  for (let i: number = 16; i < 68; i++) {
    const x: number = (w[i - 16] ^ w[i - 9] ^ rotl(w[i - 3], 15)) >>> 0;
    const p1: number = (x ^ rotl(x, 15) ^ rotl(x, 23)) >>> 0;
    w[i] = (p1 ^ rotl(w[i - 13], 7) ^ w[i - 6]) >>> 0;
  }
  for (let i: number = 0; i < 64; i++) {
    w1[i] = (w[i] ^ w[i + 4]) >>> 0;
  }

  let a: number = state[0];
  let b: number = state[1];
  let c: number = state[2];
  let d: number = state[3];
  let e: number = state[4];
  let f: number = state[5];
  let g: number = state[6];
  let h: number = state[7];

  for (let j: number = 0; j < 64; j++) {
    const t: number = j < 16 ? T0 : T1;
    const a12: number = rotl(a, 12);
    const ss1: number = rotl((a12 + e + rotl(t, j)) >>> 0, 7);
    const ss2: number = (ss1 ^ a12) >>> 0;
    const tt1: number = (ff(j, a, b, c) + d + ss2 + w1[j]) >>> 0;
    const tt2: number = (gg(j, e, f, g) + h + ss1 + w[j]) >>> 0;
    d = c;
    c = rotl(b, 9);
    b = a;
    a = tt1;
    h = g;
    g = rotl(f, 19);
    f = e;
    e = (tt2 ^ rotl(tt2, 9) ^ rotl(tt2, 17)) >>> 0;
  }

  return [
    (state[0] ^ a) >>> 0,
    (state[1] ^ b) >>> 0,
    (state[2] ^ c) >>> 0,
    (state[3] ^ d) >>> 0,
    (state[4] ^ e) >>> 0,
    (state[5] ^ f) >>> 0,
    (state[6] ^ g) >>> 0,
    (state[7] ^ h) >>> 0
  ];
}

export function sm3Bytes(input: number[]): number[] {
  const padded: number[] = [];
  for (let i: number = 0; i < input.length; i++) {
    padded.push(input[i] & 0xff);
  }
  const bitLenHi: number = Math.floor((input.length * 8) / 4294967296);
  const bitLenLo: number = (input.length * 8) >>> 0;
  padded.push(0x80);
  while (padded.length % 64 !== 56) {
    padded.push(0x00);
  }
  padded.push((bitLenHi >>> 24) & 0xff);
  padded.push((bitLenHi >>> 16) & 0xff);
  padded.push((bitLenHi >>> 8) & 0xff);
  padded.push(bitLenHi & 0xff);
  padded.push((bitLenLo >>> 24) & 0xff);
  padded.push((bitLenLo >>> 16) & 0xff);
  padded.push((bitLenLo >>> 8) & 0xff);
  padded.push(bitLenLo & 0xff);

  let state: number[] = [
    SM3_IV[0], SM3_IV[1], SM3_IV[2], SM3_IV[3],
    SM3_IV[4], SM3_IV[5], SM3_IV[6], SM3_IV[7]
  ];
  for (let off: number = 0; off < padded.length; off += 64) {
    state = compress(state, padded, off);
  }
  const digest: number[] = [];
  for (let i: number = 0; i < 8; i++) {
    const word: number = state[i];
    digest.push((word >>> 24) & 0xff);
    digest.push((word >>> 16) & 0xff);
    digest.push((word >>> 8) & 0xff);
    digest.push(word & 0xff);
  }
  return digest;
}

export function sm3String(text: string): number[] {
  return sm3Bytes(utf8EncodeBytes(text));
}
