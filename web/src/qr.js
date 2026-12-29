// Self-contained QR Code encoder (byte mode, ECC level L, versions 1-9).
// No third-party services: share links never leave the browser.
// Reference: ISO/IEC 18004.

const GF_EXP = new Uint8Array(512);
const GF_LOG = new Uint8Array(256);
(() => {
  let x = 1;
  for (let i = 0; i < 255; i++) {
    GF_EXP[i] = x;
    GF_LOG[x] = i;
    x <<= 1;
    if (x & 0x100) x ^= 0x11d;
  }
  for (let i = 255; i < 512; i++) GF_EXP[i] = GF_EXP[i - 255];
})();

function gfMul(a, b) {
  return (a === 0 || b === 0) ? 0 : GF_EXP[GF_LOG[a] + GF_LOG[b]];
}

function rsGenerator(degree) {
  let poly = [1];
  for (let i = 0; i < degree; i++) {
    const next = new Array(poly.length + 1).fill(0);
    for (let j = 0; j < poly.length; j++) {
      next[j] ^= poly[j];
      next[j + 1] ^= gfMul(poly[j], GF_EXP[i]);
    }
    poly = next;
  }
  return poly;
}

function rsRemainder(data, ecLen) {
  const gen = rsGenerator(ecLen);
  const rem = new Uint8Array(ecLen);
  for (const b of data) {
    const factor = b ^ rem[0];
    rem.copyWithin(0, 1);
    rem[ecLen - 1] = 0;
    for (let j = 0; j < ecLen; j++) rem[j] ^= gfMul(gen[j + 1], factor);
  }
  return Array.from(rem);
}

// [totalCodewords, ecCodewordsPerBlock, blockCount] for ECC level L
const VERSIONS = [
  null,
  [26, 7, 1], [44, 10, 1], [70, 15, 1], [100, 20, 1], [134, 26, 1],
  [172, 18, 2], [196, 20, 2], [242, 24, 2], [292, 30, 2],
];
const ALIGN = [
  null, [], [6, 18], [6, 22], [6, 26], [6, 30],
  [6, 34], [6, 22, 38], [6, 24, 42], [6, 26, 46],
];

function formatBits(mask) {
  const data = (1 << 3) | mask; // ECC L = 01
  let rem = data;
  for (let i = 0; i < 10; i++) rem = (rem << 1) ^ ((rem >>> 9) * 0x537);
  return ((data << 10) | rem) ^ 0x5412;
}

function versionBits(version) {
  let rem = version;
  for (let i = 0; i < 12; i++) rem = (rem << 1) ^ ((rem >>> 11) * 0x1f25);
  return (version << 12) | rem;
}

function getBit(n, i) { return ((n >>> i) & 1) !== 0; }

function maskBit(mask, x, y) {
  switch (mask) {
    case 0: return (x + y) % 2 === 0;
    case 1: return y % 2 === 0;
    case 2: return x % 3 === 0;
    case 3: return (x + y) % 3 === 0;
    case 4: return (Math.floor(y / 2) + Math.floor(x / 3)) % 2 === 0;
    case 5: return (x * y) % 2 + (x * y) % 3 === 0;
    case 6: return ((x * y) % 2 + (x * y) % 3) % 2 === 0;
    default: return ((x + y) % 2 + (x * y) % 3) % 2 === 0;
  }
}

function encodeBytes(text) {
  return Array.from(new TextEncoder().encode(text));
}

function buildCodewords(bytes, version) {
  const [total, ecPerBlock, blocks] = VERSIONS[version];
  const dataCapacity = total - ecPerBlock * blocks;
  const bits = [];
  const push = (val, len) => { for (let i = len - 1; i >= 0; i--) bits.push(getBit(val, i)); };
  push(0b0100, 4); // byte mode
  push(bytes.length, 8);
  for (const b of bytes) push(b, 8);
  const capacityBits = dataCapacity * 8;
  for (let i = 0; i < 4 && bits.length < capacityBits; i++) bits.push(false);
  while (bits.length % 8 !== 0) bits.push(false);
  const data = [];
  for (let i = 0; i < bits.length; i += 8) {
    let v = 0;
    for (let j = 0; j < 8; j++) v = (v << 1) | (bits[i + j] ? 1 : 0);
    data.push(v);
  }
  const pads = [0xec, 0x11];
  let p = 0;
  while (data.length < dataCapacity) data.push(pads[p++ % 2]);

  const blockSize = dataCapacity / blocks;
  const dataBlocks = [];
  const ecBlocks = [];
  for (let b = 0; b < blocks; b++) {
    const chunk = data.slice(b * blockSize, (b + 1) * blockSize);
    dataBlocks.push(chunk);
    ecBlocks.push(rsRemainder(chunk, ecPerBlock));
  }
  const out = [];
  for (let i = 0; i < blockSize; i++) {
    for (let b = 0; b < blocks; b++) out.push(dataBlocks[b][i]);
  }
  for (let i = 0; i < ecPerBlock; i++) {
    for (let b = 0; b < blocks; b++) out.push(ecBlocks[b][i]);
  }
  return out;
}

function penalty(modules, size) {
  let score = 0;
  const at = (x, y) => modules[y][x];
  const lineScore = (get, length) => {
    let run = 1;
    for (let i = 1; i < length; i++) {
      const cur = get(i);
      if (cur === get(i - 1)) {
        run++;
      } else {
        if (run >= 5) score += 3 + (run - 5);
        run = 1;
      }
    }
    if (run >= 5) score += 3 + (run - 5);
  };
  for (let y = 0; y < size; y++) lineScore(x => at(x, y), size);
  for (let x = 0; x < size; x++) lineScore(y => at(x, y), size);
  for (let y = 0; y < size - 1; y++) {
    for (let x = 0; x < size - 1; x++) {
      const c = at(x, y);
      if (c === at(x + 1, y) && c === at(x, y + 1) && c === at(x + 1, y + 1)) score += 3;
    }
  }
  const finderLike = [true, false, true, true, true, false, true, false, false, false, false];
  const finderLikeRev = finderLike.slice().reverse();
  const scanPatterns = (get, length) => {
    for (let i = 0; i + 11 <= length; i++) {
      let a = true, b = true;
      for (let k = 0; k < 11; k++) {
        if (get(i + k) !== finderLike[k]) a = false;
        if (get(i + k) !== finderLikeRev[k]) b = false;
      }
      if (a || b) score += 40;
    }
  };
  for (let y = 0; y < size; y++) scanPatterns(x => at(x, y), size);
  for (let x = 0; x < size; x++) scanPatterns(y => at(x, y), size);
  return score;
}

function drawnMatrix(version, codewords, mask) {
  const size = 17 + 4 * version;
  const modules = Array.from({ length: size }, () => new Array(size).fill(false));
  const fn = Array.from({ length: size }, () => new Array(size).fill(false));
  const setFn = (x, y, dark) => {
    if (x >= 0 && x < size && y >= 0 && y < size) { modules[y][x] = dark; fn[y][x] = true; }
  };

  for (const [cx, cy] of [[3, 3], [size - 4, 3], [3, size - 4]]) {
    for (let dy = -4; dy <= 4; dy++) {
      for (let dx = -4; dx <= 4; dx++) {
        const d = Math.max(Math.abs(dx), Math.abs(dy));
        setFn(cx + dx, cy + dy, d !== 2 && d !== 4);
      }
    }
  }
  for (let i = 8; i < size - 8; i++) {
    setFn(i, 6, i % 2 === 0);
    setFn(6, i, i % 2 === 0);
  }
  const centers = ALIGN[version];
  for (const ax of centers) {
    for (const ay of centers) {
      if ((ax === 6 && ay === 6) || (ax === 6 && ay === size - 7) || (ax === size - 7 && ay === 6)) continue;
      for (let dy = -2; dy <= 2; dy++) {
        for (let dx = -2; dx <= 2; dx++) setFn(ax + dx, ay + dy, Math.max(Math.abs(dx), Math.abs(dy)) !== 1);
      }
    }
  }
  setFn(8, size - 8, true);

  const fmt = formatBits(mask);
  for (let i = 0; i <= 5; i++) setFn(8, i, getBit(fmt, i));
  setFn(8, 7, getBit(fmt, 6));
  setFn(8, 8, getBit(fmt, 7));
  setFn(7, 8, getBit(fmt, 8));
  for (let i = 9; i < 15; i++) setFn(14 - i, 8, getBit(fmt, i));
  for (let i = 0; i < 8; i++) setFn(size - 1 - i, 8, getBit(fmt, i));
  for (let i = 8; i < 15; i++) setFn(8, size - 15 + i, getBit(fmt, i));

  if (version >= 7) {
    const ver = versionBits(version);
    for (let i = 0; i < 18; i++) {
      const a = size - 11 + (i % 3);
      const b = Math.floor(i / 3);
      setFn(a, b, getBit(ver, i));
      setFn(b, a, getBit(ver, i));
    }
  }

  let bitIndex = 0;
  const totalBits = codewords.length * 8;
  const bitAt = (i) => i < totalBits ? getBit(codewords[i >>> 3], 7 - (i & 7)) : false;
  for (let right = size - 1; right >= 1; right -= 2) {
    if (right === 6) right = 5;
    for (let vert = 0; vert < size; vert++) {
      const upward = ((right + 1) & 2) === 0;
      const y = upward ? size - 1 - vert : vert;
      for (let j = 0; j < 2; j++) {
        const x = right - j;
        if (!fn[y][x]) {
          const dark = bitAt(bitIndex++) !== maskBit(mask, x, y);
          modules[y][x] = dark;
        }
      }
    }
  }
  return modules;
}

export function qrSvgPath(text) {
  const bytes = encodeBytes(text);
  let version = 0;
  for (let v = 1; v <= 9; v++) {
    const [total, ec, blocks] = VERSIONS[v];
    if (bytes.length + 2 <= (total - ec * blocks)) { version = v; break; }
  }
  if (!version) return null;
  const codewords = buildCodewords(bytes, version);
  let best = null, bestScore = Infinity;
  for (let mask = 0; mask < 8; mask++) {
    const m = drawnMatrix(version, codewords, mask);
    const s = penalty(m, m.length);
    if (s < bestScore) { bestScore = s; best = m; }
  }
  const size = best.length;
  const q = 4;
  let d = '';
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      if (best[y][x]) d += `M${x + q},${y + q}h1v1h-1z`;
    }
  }
  return { path: d, viewBox: `0 0 ${size + 2 * q} ${size + 2 * q}` };
}
