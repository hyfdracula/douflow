import { sm3Bytes, sm3String } from './Sm3';

/**
 * 抖音 Web 端 2026 bdms.js (v1.0.1.19-fix.01) a_bogus 纯 ArkTS 签名引擎（零第三方依赖）。
 * Adapted from Evil0ctal/Douyin_TikTok_Download_API (Apache-2.0) and
 * JoeanAmier/TikTokDownloader (GPL-3.0).
 */

const ALPHABET_S3: string = 'ckdp1h4ZKsUB80/Mfvw36XIgR25+WQAlEi7NLboqYTOPuzmFjJnryx9HVGDaStCe';
const ALPHABET_S4: string = 'Dkdpgh2ZmsQB80/MfvV36XI1R45-WUAlEixNLwoqYTOPuzKFjJnry79HbGcaStCe';
const SALT: string = 'dhzx';
const HEADER_MAGIC_0: number = 3;
const HEADER_MAGIC_1: number = 82;
const SDK_VER_0: number = 1;
const SDK_VER_1: number = 0;
const SDK_VER_2: number = 1;
const SDK_VER_3: number = 0;
const PAYLOAD_KEY: number = 0xd3;
const FORTNIGHT_EPOCH_MS: number = 1721836800000;
const PAGE_ID: number = 6241;
const AID: number = 6383;
const NOISE_MASK_0: number = 0x91;
const NOISE_MASK_1: number = 0x42;
const NOISE_MASK_2: number = 0x2c;
const DATA_MASK_0: number = 0x6e;
const DATA_MASK_1: number = 0xbd;
const DATA_MASK_2: number = 0xd3;

const FIELD_ORDER: string[] = [
  'L34', 'L44', 'L56', 'L61', 'L73', 'L29', 'L70', 'L45', 'L35', 'L49',
  'L38', 'L66', 'L51', 'L68', 'L28', 'L48', 'L64', 'L47', 'L30', 'L71',
  'L26', 'L55', 'L31', 'L69', 'L59', 'L40', 'L62', 'L63', 'L27', 'L72',
  'L41', 'L74', 'L57', 'L52', 'L42', 'L39', 'L33', 'L67', 'L53', 'L43',
  'L65', 'L46', 'L36', 'L24', 'L60', 'L32', 'L79', 'L80', 'L84', 'L85'
];

const ENV_FLAGS: number = 1;
const DETECT_FLAGS: number = 14;
const NR_FLAGS: number = 0x21;
const TRIPWIRE_LOCKED: number = 3;
const CALL_BUCKET: number = 6;
const TRIPWIRE_SET: number = 0xb2;
const TRIPWIRE_FREE: number = 0x4d;

export const DEFAULT_BROWSER_INFO: string = '1536|742|1536|864|1536|864|1536|864|MacIntel';

function familyBandOf(userAgent: string): number {
  const ua: string = userAgent.toLowerCase();
  if (ua.indexOf('edg') >= 0) {
    return 125;
  }
  if (ua.indexOf('huawei') >= 0) {
    return 170;
  }
  if (ua.indexOf('firefox') >= 0) {
    return 40;
  }
  if (ua.indexOf('chrome') >= 0) {
    return 0;
  }
  if (ua.indexOf('safari') >= 0) {
    return 81;
  }
  return 210;
}

function headerNoise(userAgent: string): number {
  return (familyBandOf(userAgent) + Math.floor(Math.random() * 40)) & 0xff;
}

function probeNoise(): number {
  const v: number = Math.floor(Math.random() * 240);
  return v > 109 ? (v + (v % 2) + 1) : v;
}

function tripwireNoise(): number {
  return ((Math.floor(Math.random() * 255) & TRIPWIRE_FREE) | TRIPWIRE_SET) & 0xff;
}

function maskPair(p0: number, p1: number, lowOpt: number, highOpt: number): number[] {
  const noise: number = Math.floor(Math.random() * 65535);
  const low: number = (lowOpt >= 0 ? lowOpt : (noise & 0xff)) & 0xff;
  const high: number = (highOpt >= 0 ? highOpt : ((noise >>> 8) & 0xff)) & 0xff;
  return [
    (low & 0xaa) | (p0 & 0x55),
    (low & 0x55) | (p0 & 0xaa),
    (high & 0xaa) | (p1 & 0x55),
    (high & 0x55) | (p1 & 0xaa)
  ];
}

function expandNoise(body: number[]): number[] {
  const out: number[] = [];
  for (let off: number = 0; off < body.length; off += 3) {
    const rem: number = body.length - off;
    if (rem < 3) {
      out.push(body[off] & 0xff);
      if (rem > 1 && body[off + 1] !== 0) {
        out.push(body[off + 1] & 0xff);
      }
      continue;
    }
    const g0: number = body[off] & 0xff;
    const g1: number = body[off + 1] & 0xff;
    const g2: number = body[off + 2] & 0xff;
    const noise: number = Math.floor(Math.random() * 1000) & 0xff;
    out.push((noise & NOISE_MASK_0) | (g0 & DATA_MASK_0));
    out.push((noise & NOISE_MASK_1) | (g1 & DATA_MASK_1));
    out.push((noise & NOISE_MASK_2) | (g2 & DATA_MASK_2));
    out.push((g0 & NOISE_MASK_0) | (g1 & NOISE_MASK_1) | (g2 & NOISE_MASK_2));
  }
  return out;
}

function jsBytes(text: string): number[] {
  const out: number[] = [];
  for (let i: number = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if ((code & 0xff00) !== 0) {
      out.push((code >>> 8) & 0xff);
    }
    out.push(code & 0xff);
  }
  return out;
}

function leBytes(value: number, count: number): number[] {
  const out: number[] = [];
  let v: number = Math.floor(value);
  for (let i: number = 0; i < count; i++) {
    out.push(v & 0xff);
    v = Math.floor(v / 256);
  }
  return out;
}

function canary(digest: number[], offset: number, sentinel: number, fallback: number): number {
  for (let i: number = offset; i < digest.length; i++) {
    if (digest[i] !== sentinel) {
      return digest[i];
    }
  }
  return fallback;
}

function digestOf(text: string): number[] {
  return sm3Bytes(sm3String(text + SALT));
}

function rc4(key: number[], data: number[]): number[] {
  const box: number[] = new Array<number>(256);
  for (let i: number = 0; i < 256; i++) {
    box[255 - i] = i;
  }
  let j: number = 0;
  for (let i: number = 0; i < 256; i++) {
    j = (j * box[i] + j + key[i % key.length]) % 256;
    const tmp: number = box[i];
    box[i] = box[j];
    box[j] = tmp;
  }
  const out: number[] = new Array<number>(data.length);
  let i: number = 0;
  j = 0;
  for (let idx: number = 0; idx < data.length; idx++) {
    i = (i + 1) % 256;
    j = (j + box[i]) % 256;
    const tmp: number = box[i];
    box[i] = box[j];
    box[j] = tmp;
    out[idx] = (data[idx] ^ box[(box[i] + box[j]) % 256]) & 0xff;
  }
  return out;
}

function encodeBase64(data: number[], useS3: boolean): string {
  const table: string = useS3 ? ALPHABET_S3 : ALPHABET_S4;
  let out: string = '';
  for (let off: number = 0; off < data.length; off += 3) {
    const rem: number = data.length - off;
    const b0: number = data[off] & 0xff;
    const b1: number = rem > 1 ? (data[off + 1] & 0xff) : 0;
    const b2: number = rem > 2 ? (data[off + 2] & 0xff) : 0;
    const block: number = (b0 << 16) | (b1 << 8) | b2;
    out += table.charAt((block >>> 18) & 0x3f);
    out += table.charAt((block >>> 12) & 0x3f);
    if (rem > 1) {
      out += table.charAt((block >>> 6) & 0x3f);
    }
    if (rem > 2) {
      out += table.charAt(block & 0x3f);
    }
  }
  const pad: number = (4 - (out.length % 4)) % 4;
  for (let i: number = 0; i < pad; i++) {
    out += '=';
  }
  return out;
}

function userAgentDigest(userAgent: string): number[] {
  const key: number[] = [Math.floor(ENV_FLAGS / 256), ENV_FLAGS % 256, DETECT_FLAGS % 256];
  const raw: number[] = jsBytes(userAgent.trim());
  const sealed: number[] = rc4(key, raw);
  return sm3String(encodeBase64(sealed, true));
}

export class ABogus {
  private readonly userAgent: string;
  private readonly browserInfo: string;
  private readonly uaDigestCache: number[];

  constructor(userAgent: string, browserInfo: string = DEFAULT_BROWSER_INFO) {
    this.userAgent = userAgent;
    this.browserInfo = browserInfo;
    this.uaDigestCache = userAgentDigest(userAgent);
  }

  getValue(query: string, body: string = ''): string {
    const now: number = Date.now();
    const ink: number = now - 1;
    const fortnights: number = Math.max(0, Math.floor((now - FORTNIGHT_EPOCH_MS) / 1209600000));
    const infoBytes: number[] = jsBytes(this.browserInfo);
    const tailBytes: number[] = jsBytes(String((now + 3) & 0xff) + ',');

    const qDigest: number[] = digestOf(query);
    const bDigest: number[] = digestOf(body);
    const uDigest: number[] = this.uaDigestCache;

    const fields: Map<string, number> = new Map<string, number>();
    fields.set('L24', 41);
    fields.set('L26', fortnights & 0xff);
    fields.set('L27', CALL_BUCKET);
    fields.set('L28', 3);
    fields.set('L35', ENV_FLAGS & 0xff);
    fields.set('L36', Math.floor(ENV_FLAGS / 256) & 0xff);
    fields.set('L38', NR_FLAGS & 0xff);
    fields.set('L39', (NR_FLAGS >>> 8) & 0xff);
    fields.set('L66', TRIPWIRE_LOCKED);
    fields.set('L79', infoBytes.length & 0xff);
    fields.set('L80', (infoBytes.length >>> 8) & 0xff);
    fields.set('L84', tailBytes.length & 0xff);
    fields.set('L85', (tailBytes.length >>> 8) & 0xff);

    const nowLe: number[] = leBytes(now, 6);
    for (let i: number = 0; i < 6; i++) {
      fields.set('L' + (29 + i), nowLe[i]);
    }
    const detLe: number[] = leBytes(DETECT_FLAGS, 4);
    for (let i: number = 0; i < 4; i++) {
      fields.set('L' + (44 + i), detLe[i]);
    }
    for (let i: number = 0; i < 4; i++) {
      fields.set('L' + (40 + i), 0);
    }
    const inkLe: number[] = leBytes(ink, 6);
    for (let i: number = 0; i < 6; i++) {
      fields.set('L' + (60 + i), inkLe[i]);
    }
    const pageLe: number[] = leBytes(PAGE_ID, 4);
    for (let i: number = 0; i < 4; i++) {
      fields.set('L' + (67 + i), pageLe[i]);
    }
    const aidLe: number[] = leBytes(AID, 4);
    for (let i: number = 0; i < 4; i++) {
      fields.set('L' + (71 + i), aidLe[i]);
    }

    fields.set('L48', qDigest[9]);
    fields.set('L49', qDigest[18]);
    fields.set('L51', canary(qDigest, 3, 11, 12));

    fields.set('L52', bDigest[10]);
    fields.set('L53', bDigest[19]);
    fields.set('L55', canary(bDigest, 4, 8, 9));

    fields.set('L56', uDigest[11]);
    fields.set('L57', uDigest[21]);
    fields.set('L59', canary(uDigest, 5, 12, 13));

    const vHead: number[] = maskPair(SDK_VER_0, SDK_VER_1, -1, -1);
    const vTail: number[] = maskPair(SDK_VER_2, SDK_VER_3, probeNoise(), tripwireNoise());
    const version: number[] = [
      vHead[0], vHead[1], vHead[2], vHead[3],
      vTail[0], vTail[1], vTail[2], vTail[3]
    ];

    let checksum: number = 0;
    for (let i: number = 0; i < version.length; i++) {
      checksum = (checksum ^ version[i]) & 0xff;
    }

    const bodyBytes: number[] = [];
    for (let i: number = 0; i < FIELD_ORDER.length; i++) {
      const val: number = (fields.get(FIELD_ORDER[i]) ?? 0) & 0xff;
      checksum = (checksum ^ val) & 0xff;
      bodyBytes.push(val);
    }
    for (let i: number = 0; i < infoBytes.length; i++) {
      bodyBytes.push(infoBytes[i]);
    }
    for (let i: number = 0; i < tailBytes.length; i++) {
      bodyBytes.push(tailBytes[i]);
    }
    bodyBytes.push(checksum & 0xff);

    const header: number[] = maskPair(HEADER_MAGIC_0, HEADER_MAGIC_1, -1, headerNoise(this.userAgent));
    const frame: number[] = expandNoise(bodyBytes);
    const plain: number[] = [];
    for (let i: number = 0; i < version.length; i++) {
      plain.push(version[i]);
    }
    for (let i: number = 0; i < frame.length; i++) {
      plain.push(frame[i]);
    }
    const sealed: number[] = rc4([PAYLOAD_KEY], plain);
    const full: number[] = [header[0], header[1], header[2], header[3]];
    for (let i: number = 0; i < sealed.length; i++) {
      full.push(sealed[i]);
    }
    return encodeBase64(full, false);
  }
}
