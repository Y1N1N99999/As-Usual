// 支付和短信用到的签名、验签、解密工具，全部基于 Web Crypto。
const enc = new TextEncoder();

export function b64(bytes: ArrayBuffer | Uint8Array): string {
  const u = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  let s = '';
  for (let i = 0; i < u.length; i += 0x8000) s += String.fromCharCode(...u.subarray(i, i + 0x8000));
  return btoa(s);
}
export const b64url = (bytes: ArrayBuffer | Uint8Array) => b64(bytes).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
export function fromB64(s: string): Uint8Array {
  const bin = atob(s.replace(/-/g, '+').replace(/_/g, '/').padEnd(Math.ceil(s.length / 4) * 4, '='));
  return Uint8Array.from(bin, (c) => c.charCodeAt(0));
}

/** PEM 或纯 base64 都可以；私钥须为 PKCS#8（BEGIN PRIVATE KEY），公钥为 SPKI（BEGIN PUBLIC KEY）。 */
function der(pem: string): Uint8Array {
  return fromB64(pem.replace(/-----[^-]+-----/g, '').replace(/\s+/g, ''));
}
export const rsaPrivate = (pem: string) =>
  crypto.subtle.importKey('pkcs8', der(pem), { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
export const rsaPublic = (pem: string) =>
  crypto.subtle.importKey('spki', der(pem), { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['verify']);

export async function rsaSign(pem: string, text: string): Promise<string> {
  return b64(await crypto.subtle.sign('RSASSA-PKCS1-v1_5', await rsaPrivate(pem), enc.encode(text)));
}
export async function rsaVerify(pem: string, text: string, signatureB64: string): Promise<boolean> {
  try {
    return await crypto.subtle.verify('RSASSA-PKCS1-v1_5', await rsaPublic(pem), fromB64(signatureB64), enc.encode(text));
  } catch (_) {
    return false;
  }
}

/** 微信支付回调的 AEAD_AES_256_GCM 解密；ciphertext 末尾 16 字节是认证标签。 */
export async function aesGcmDecrypt(key: string, nonce: string, associated: string, ciphertextB64: string): Promise<string> {
  const k = await crypto.subtle.importKey('raw', enc.encode(key), 'AES-GCM', false, ['decrypt']);
  const plain = await crypto.subtle.decrypt(
    { name: 'AES-GCM', iv: enc.encode(nonce), additionalData: enc.encode(associated), tagLength: 128 },
    k,
    fromB64(ciphertextB64),
  );
  return new TextDecoder().decode(plain);
}

/** 苹果 App Store Server API 用的 ES256 JWT；私钥是下载的 .p8 文件内容。 */
export async function es256Jwt(p8: string, header: Record<string, unknown>, payload: Record<string, unknown>): Promise<string> {
  const key = await crypto.subtle.importKey('pkcs8', der(p8), { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const body = `${b64url(enc.encode(JSON.stringify(header)))}.${b64url(enc.encode(JSON.stringify(payload)))}`;
  const sig = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, enc.encode(body));
  return `${body}.${b64url(sig)}`;
}

/** 只解码 JWS 的内容部分（数据直接来自苹果接口的 HTTPS 响应）。 */
export function jwsPayload<T = Record<string, unknown>>(jws: string): T {
  const part = jws.split('.')[1] ?? '';
  return JSON.parse(new TextDecoder().decode(fromB64(part))) as T;
}

export async function hmacSha1(secret: string, text: string): Promise<string> {
  const k = await crypto.subtle.importKey('raw', enc.encode(secret), { name: 'HMAC', hash: 'SHA-1' }, false, ['sign']);
  return b64(await crypto.subtle.sign('HMAC', k, enc.encode(text)));
}

export function nonce(len = 32): string {
  const a = new Uint8Array(len);
  crypto.getRandomValues(a);
  return Array.from(a, (x) => 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789'[x % 56]).join('');
}
