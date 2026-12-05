// Minimal MessagePack encoder/decoder for JSON-like balance sheets (maps, arrays, strings, numbers, bools, null).
const textEncoder = new TextEncoder();
const textDecoder = new TextDecoder();

function encodeValue(value: unknown, out: number[]): void {
  if (value === null) {
    out.push(0xc0);
    return;
  }
  if (value === false) {
    out.push(0xc2);
    return;
  }
  if (value === true) {
    out.push(0xc3);
    return;
  }
  if (typeof value === "number") {
    const bytes = new Uint8Array(9);
    const view = new DataView(bytes.buffer);
    bytes[0] = 0xcb;
    view.setFloat64(1, value);
    out.push(...bytes);
    return;
  }
  if (typeof value === "string") {
    const utf8 = textEncoder.encode(value);
    if (utf8.length < 32) {
      out.push(0xa0 + utf8.length, ...utf8);
    } else if (utf8.length < 256) {
      out.push(0xd9, utf8.length, ...utf8);
    } else {
      out.push(0xda, (utf8.length >> 8) & 0xff, utf8.length & 0xff, ...utf8);
    }
    return;
  }
  if (Array.isArray(value)) {
    if (value.length < 16) out.push(0x90 + value.length);
    else out.push(0xdc, (value.length >> 8) & 0xff, value.length & 0xff);
    for (const item of value) encodeValue(item, out);
    return;
  }
  if (typeof value === "object") {
    const entries = Object.entries(value as Record<string, unknown>);
    if (entries.length < 16) out.push(0x80 + entries.length);
    else out.push(0xde, (entries.length >> 8) & 0xff, entries.length & 0xff);
    for (const [key, item] of entries) {
      encodeValue(key, out);
      encodeValue(item, out);
    }
  }
}

export function encodeMsgpack(value: unknown): Uint8Array {
  const out: number[] = [];
  encodeValue(value, out);
  return Uint8Array.from(out);
}

const MAX_DEPTH = 64;

function malformed(reason: string): Error {
  return new Error(`Malformed MessagePack: ${reason}`);
}

/** Bounds-checked cursor: every read verifies the bytes exist, so truncated input fails instead of decoding garbage. */
function take(buf: Uint8Array, cursor: { i: number }, length: number): number {
  if (cursor.i + length > buf.length) throw malformed(`truncated at byte ${cursor.i}`);
  const start = cursor.i;
  cursor.i += length;
  return start;
}

function u8(buf: Uint8Array, cursor: { i: number }): number {
  return buf[take(buf, cursor, 1)];
}

function u16(buf: Uint8Array, cursor: { i: number }): number {
  const at = take(buf, cursor, 2);
  return (buf[at] << 8) | buf[at + 1];
}

function str(buf: Uint8Array, cursor: { i: number }, length: number): string {
  const at = take(buf, cursor, length);
  return textDecoder.decode(buf.subarray(at, at + length));
}

function map(buf: Uint8Array, cursor: { i: number }, length: number, depth: number): Record<string, unknown> {
  const object: Record<string, unknown> = {};
  for (let i = 0; i < length; i += 1) {
    const key = read(buf, cursor, depth + 1);
    if (typeof key !== "string") throw malformed("map key is not a string");
    // Define as an own data property so a "__proto__" key cannot replace the prototype.
    Object.defineProperty(object, key, { value: read(buf, cursor, depth + 1), enumerable: true, writable: true, configurable: true });
  }
  return object;
}

function read(buf: Uint8Array, cursor: { i: number }, depth = 0): unknown {
  if (depth > MAX_DEPTH) throw malformed("nesting too deep");
  const byte = u8(buf, cursor);
  if (byte === 0xc0) return null;
  if (byte === 0xc2) return false;
  if (byte === 0xc3) return true;
  if (byte === 0xcb) {
    const at = take(buf, cursor, 8);
    return new DataView(buf.buffer, buf.byteOffset + at, 8).getFloat64(0);
  }
  if (byte >= 0xa0 && byte <= 0xbf) return str(buf, cursor, byte - 0xa0);
  if (byte === 0xd9) return str(buf, cursor, u8(buf, cursor));
  if (byte === 0xda) return str(buf, cursor, u16(buf, cursor));
  if (byte >= 0x90 && byte <= 0x9f) {
    const length = byte - 0x90;
    return Array.from({ length }, () => read(buf, cursor, depth + 1));
  }
  if (byte === 0xdc) {
    const length = u16(buf, cursor);
    // Each element needs at least one byte; reject impossible lengths before allocating.
    if (length > buf.length - cursor.i) throw malformed("array length exceeds input");
    return Array.from({ length }, () => read(buf, cursor, depth + 1));
  }
  if (byte >= 0x80 && byte <= 0x8f) return map(buf, cursor, byte - 0x80, depth);
  if (byte === 0xde) {
    const length = u16(buf, cursor);
    if (length * 2 > buf.length - cursor.i) throw malformed("map length exceeds input");
    return map(buf, cursor, length, depth);
  }
  throw new Error(`Unsupported MessagePack byte 0x${byte.toString(16)}`);
}

export function decodeMsgpack(buffer: Uint8Array): unknown {
  const cursor = { i: 0 };
  const value = read(buffer, cursor);
  if (cursor.i !== buffer.length) throw malformed(`${buffer.length - cursor.i} trailing bytes`);
  return value;
}
