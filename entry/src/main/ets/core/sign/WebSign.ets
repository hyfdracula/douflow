import { md5Hex } from './Md5';

/**
 * 抖音 secsdk (@byted/secsdk-strategy) x-secsdk-web-signature 签名算法。
 * Adapted from Evil0ctal/Douyin_TikTok_Download_API (Apache-2.0) and
 * JoeanAmier/TikTokDownloader (GPL-3.0).
 */

const WEB_SIGN_SALT: string = 'A96D855A08C0A9707F8BEF0D9A527E4E';

interface QueryPair {
  name: string;
  value: string;
}

function decodePercent(raw: string): string {
  try {
    return decodeURIComponent(raw);
  } catch (_e) {
    return raw;
  }
}

function encodeWebSignComponent(raw: string): string {
  return encodeURIComponent(raw)
    .replace(/!/g, '%21')
    .replace(/'/g, '%27')
    .replace(/\(/g, '%28')
    .replace(/\)/g, '%29')
    .replace(/~/g, '%7E');
}

export function webSignQuery(query: string, uifid: string): string {
  if (uifid === '') {
    return query;
  }
  const stamp: string = String(Math.floor(Date.now() / 1000));
  const pairs: QueryPair[] = [];
  let hasUifid: boolean = false;
  const parts: string[] = query.split('&');
  for (let i: number = 0; i < parts.length; i++) {
    const part: string = parts[i];
    if (part === '') {
      continue;
    }
    const eq: number = part.indexOf('=');
    const name: string = eq >= 0 ? decodePercent(part.substring(0, eq)) : decodePercent(part);
    const val: string = eq >= 0 ? decodePercent(part.substring(eq + 1)) : '';
    if (name === 'uifid') {
      hasUifid = true;
      pairs.push({ name: name, value: val !== '' ? val : uifid });
    } else {
      pairs.push({ name: name, value: val });
    }
  }
  if (!hasUifid) {
    pairs.push({ name: 'uifid', value: uifid });
  }
  pairs.push({ name: 'timestamp', value: stamp });

  const encodedParts: string[] = [];
  for (let i: number = 0; i < pairs.length; i++) {
    encodedParts.push(encodeWebSignComponent(pairs[i].name) + '=' + encodeWebSignComponent(pairs[i].value));
  }
  const hashed: string = encodedParts.join('&');
  const sig: string = md5Hex(uifid + '_' + stamp + '_' + WEB_SIGN_SALT + '_' + hashed);
  return hashed + '&x-secsdk-web-signature=' + sig;
}
