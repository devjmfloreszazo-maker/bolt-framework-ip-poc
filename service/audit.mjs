// audit.mjs — registro append-only de cada decision de acceso (trazabilidad).
import fs from "node:fs";
import path from "node:path";

const FILE = path.join(process.cwd(), "state", "audit.jsonl");
export function audit(entry) {
  const row = JSON.stringify({ ts: new Date().toISOString(), ...entry });
  fs.mkdirSync(path.dirname(FILE), { recursive: true });
  fs.appendFileSync(FILE, row + "\n");
  console.error(`[audit] ${row}`);
}
