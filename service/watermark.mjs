// watermark.mjs — marca cada skill servida con la identidad del licenciatario.
// Marca visible (footer) + invisible (zero-width con el id). Trazabilidad, no prevencion.

const ZW = { "0": "\u200b", "1": "\u200c" };
const ZW_INV = { "\u200b": "0", "\u200c": "1" };

function enc(text) {
  return [...Buffer.from(text, "utf8")]
    .map((b) => b.toString(2).padStart(8, "0")).join("")
    .split("").map((bit) => ZW[bit]).join("");
}
export function decodeZeroWidth(stego) {
  const bits = [...stego].filter((c) => c in ZW_INV).map((c) => ZW_INV[c]).join("");
  const bytes = [];
  for (let i = 0; i + 8 <= bits.length; i += 8) bytes.push(parseInt(bits.slice(i, i + 8), 2));
  return Buffer.from(bytes).toString("utf8");
}
export function watermark(md, { licensee, sub }) {
  const ts = new Date().toISOString();
  const footer =
    `\n\n<!-- BOLTF | Licenciatario: ${licensee} | sub: ${sub} | servido: ${ts} -->\n` +
    `<!-- Servido en sesion bajo BUSL-1.1 + licencia comercial. Prohibida la redistribucion. -->\n`;
  const lines = md.split("\n");
  lines.splice(Math.min(lines.length, 3), 0, enc(sub));
  return lines.join("\n") + footer;
}
