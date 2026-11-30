import { utf8EncodeBytes } from './Sm3';

/**
 * 纯 ArkTS MD5 实现（供 WebSign 计算 x-secsdk-web-signature，零第三方依赖）。
 */
const K: number[] = [
  0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
  0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be, 0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
  0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa, 0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
  0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, 0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
  0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c, 0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
  0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
  0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
  0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1, 0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391
];

const S: number[] = [
  7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
  5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
  4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
  6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21
];

function add32(a: number, b: number): number {
  return (a + b) >>> 0;
}

function rol32(x: number, n: number): number {
  return ((x << n) | (x >>> (32 - n))) >>> 0;
}

function toHexLe(val: number): string {
  const hex: string = '0123456789abcdef';
  let out: string = '';
  for (let i: number = 0; i < 4; i++) {
    const b: number = (val >>> (i * 8)) & 0xff;
    out += hex.charAt((b >>> 4) & 0x0f) + hex.charAt(b & 0x0f);
  }
  return out;
}

export function md5Hex(input: string): string {
  const msg: number[] = utf8EncodeBytes(input);
  const origBitLen: number = msg.length * 8;
  msg.push(0x80);
  while (msg.length % 64 !== 56) {
    msg.push(0x00);
  }
  const lo: number = origBitLen >>> 0;
  const hi: number = Math.floor(origBitLen / 4294967296) >>> 0;
  for (let i: number = 0; i < 4; i++) {
    msg.push((lo >>> (i * 8)) & 0xff);
  }
  for (let i: number = 0; i < 4; i++) {
    msg.push((hi >>> (i * 8)) & 0xff);
  }

  let a0: number = 0x67452301;
  let b0: number = 0xefcdab89;
  let c0: number = 0x98badcfe;
  let d0: number = 0x10325476;

  for (let offset: number = 0; offset < msg.length; offset += 64) {
    const m: number[] = new Array<number>(16);
    for (let i: number = 0; i < 16; i++) {
      const p: number = offset + i * 4;
      m[i] = ((msg[p]) | (msg[p + 1] << 8) | (msg[p + 2] << 16) | (msg[p + 3] << 24)) >>> 0;
    }

    let a: number = a0;
    let b: number = b0;
    let c: number = c0;
    let d: number = d0;

    for (let i: number = 0; i < 64; i++) {
      let f: number = 0;
      let g: number = 0;
      if (i < 16) {
        f = ((b & c) | ((~b) & d)) >>> 0;
        g = i;
      } else if (i < 32) {
        f = ((d & b) | ((~d) & c)) >>> 0;
        g = (5 * i + 1) % 16;
      } else if (i < 48) {
        f = (b ^ c ^ d) >>> 0;
        g = (3 * i + 5) % 16;
      } else {
        f = (c ^ (b | (~d))) >>> 0;
        g = (7 * i) % 16;
      }
      const temp: number = d;
      d = c;
      c = b;
      const sum: number = add32(add32(add32(a, f), K[i]), m[g]);
      b = add32(b, rol32(sum, S[i]));
      a = temp;
    }

    a0 = add32(a0, a);
    b0 = add32(b0, b);
    c0 = add32(c0, c);
    d0 = add32(d0, d);
  }

  return toHexLe(a0) + toHexLe(b0) + toHexLe(c0) + toHexLe(d0);
}
