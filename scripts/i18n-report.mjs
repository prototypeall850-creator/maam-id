#!/usr/bin/env node
/**
 * i18n coverage report for the Indonesian (id) locale.
 *
 * Usage:
 *   node scripts/i18n-report.mjs            # print summary + write worklists
 *   node scripts/i18n-report.mjs --check    # exit 1 if anything is missing/mismatched (CI)
 *   node scripts/i18n-report.mjs --out DIR  # choose worklist directory (default: i18n-worklist)
 */
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";

const ROOT = resolve(new URL("..", import.meta.url).pathname);
const EN_FILE = resolve(ROOT, "src/locales/en.ts");
const ID_FILE = resolve(ROOT, "src/locales/id.ts");
const I18N_FILE = resolve(ROOT, "src/i18n.ts");

function parseStringMap(source, marker) {
  const start = source.indexOf(marker);
  if (start < 0) throw new Error(`Marker not found: ${marker}`);
  const open = source.indexOf("{", start);
  const close = source.indexOf("\n}", open);
  if (open < 0 || close < 0) throw new Error(`Object block not found for: ${marker}`);
  const body = source.slice(open + 1, close);
  const entries = new Map();
  const lineRe = /^\s*"((?:[^"\\]|\\.)*)"\s*:\s*"((?:[^"\\]|\\.)*)"\s*,?\s*$/gm;
  let m;
  while ((m = lineRe.exec(body)) !== null) {
    entries.set(m[1], m[2]);
  }
  return entries;
}

function unescapeKey(key) {
  return key.replace(/\\(.)/g, "$1");
}

function placeholders(value) {
  return [...new Set((value.match(/\{\d+\}/g) ?? []))].sort();
}

const en = parseStringMap(readFileSync(EN_FILE, "utf8"), "export const english");
const id = parseStringMap(readFileSync(ID_FILE, "utf8"), "export const indonesian");
const i18nSource = readFileSync(I18N_FILE, "utf8");
const backendEn = parseStringMap(i18nSource, "const BACKEND_EXACT_EN");
const backendId = parseStringMap(i18nSource, "const BACKEND_EXACT_ID");

const missingUi = [];
const placeholderMismatches = [];
for (const [key, enValue] of en) {
  if (!id.has(key)) {
    missingUi.push({ key, en: enValue });
    continue;
  }
  const idValue = id.get(key);
  const a = placeholders(enValue).join(",");
  const b = placeholders(idValue).join(",");
  if (a !== b) placeholderMismatches.push({ key, en: enValue, id: idValue, enPlaceholders: a, idPlaceholders: b });
}
const obsoleteUi = [...id.keys()].filter((key) => !en.has(key));

const missingBackend = [...backendEn.entries()]
  .filter(([key]) => !backendId.has(key))
  .map(([key, enValue]) => ({ key, en: enValue }));

// Backend placeholders use regex captures; just sanity-check non-empty translations.
const emptyBackend = [...backendId.entries()].filter(([, value]) => value.trim() === "");

const coverage = en.size === 0 ? 0 : ((en.size - missingUi.length) / en.size) * 100;
const backendCoverage = backendEn.size === 0 ? 0 : ((backendEn.size - missingBackend.length) / backendEn.size) * 100;

const args = process.argv.slice(2);
const check = args.includes("--check");
const outIdx = args.indexOf("--out");
const outDir = resolve(ROOT, outIdx >= 0 && args[outIdx + 1] ? args[outIdx + 1] : "i18n-worklist");

function tsv(rows, columns) {
  const esc = (v) => String(v ?? "").replaceAll("\t", " ").replaceAll(/\r?\n/g, "\\n");
  return [columns.join("\t"), ...rows.map((r) => columns.map((c) => esc(r[c])).join("\t"))].join("\n") + "\n";
}

mkdirSync(outDir, { recursive: true });
writeFileSync(resolve(outDir, "ui-missing.tsv"), tsv(missingUi, ["key", "en"]));
writeFileSync(resolve(outDir, "backend-missing.tsv"), tsv(missingBackend, ["key", "en"]));
writeFileSync(resolve(outDir, "placeholder-mismatches.tsv"), tsv(placeholderMismatches, ["key", "en", "id", "enPlaceholders", "idPlaceholders"]));
writeFileSync(resolve(outDir, "ui-obsolete.tsv"), obsoleteUi.map((key) => `${key}\t${id.get(key) ?? ""}`).join("\n") + (obsoleteUi.length ? "\n" : ""));
writeFileSync(
  resolve(outDir, "summary.json"),
  JSON.stringify(
    {
      generatedAt: new Date().toISOString(),
      ui: { total: en.size, translated: en.size - missingUi.length, missing: missingUi.length, obsolete: obsoleteUi.length, coveragePct: Number(coverage.toFixed(2)) },
      backendExact: { total: backendEn.size, translated: backendEn.size - missingBackend.length, missing: missingBackend.length, coveragePct: Number(backendCoverage.toFixed(2)) },
      placeholderMismatches: placeholderMismatches.length,
      emptyBackendEntries: emptyBackend.length,
    },
    null,
    2,
  ) + "\n",
);

console.log("=== i18n report (id) ===");
console.log(`UI keys       : ${en.size - missingUi.length}/${en.size} translated (${coverage.toFixed(1)}%)`);
console.log(`  missing     : ${missingUi.length}  -> ${resolve(outDir, "ui-missing.tsv")}`);
console.log(`  obsolete    : ${obsoleteUi.length}  -> ${resolve(outDir, "ui-obsolete.tsv")}`);
console.log(`  placeholders: ${placeholderMismatches.length} mismatch(es) -> ${resolve(outDir, "placeholder-mismatches.tsv")}`);
console.log(`Backend exact : ${backendEn.size - missingBackend.length}/${backendEn.size} translated (${backendCoverage.toFixed(1)}%)`);
console.log(`  missing     : ${missingBackend.length}  -> ${resolve(outDir, "backend-missing.tsv")}`);

if (check && (missingUi.length > 0 || missingBackend.length > 0 || placeholderMismatches.length > 0)) {
  console.error("\n[i18n:check] FAILED — missing translations or placeholder mismatches.");
  process.exit(1);
}
