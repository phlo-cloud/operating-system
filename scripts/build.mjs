import { mkdir, cp } from "node:fs/promises";
import { spawnSync } from "node:child_process";
import { resolve } from "node:path";

const root = resolve(import.meta.dirname, "..");
const distDir = resolve(root, "dist");
const publicDir = resolve(root, "public");
const isDebug = process.argv.includes("--debug");

await mkdir(distDir, { recursive: true });
await cp(publicDir, distDir, { recursive: true });

const elmBin = resolve(root, "node_modules", ".bin", "elm");
const args = [
  "make",
  "src/Main.elm",
  "--output=dist/elm.js",
  ...(isDebug ? [] : ["--optimize"]),
];

const result = spawnSync(elmBin, args, {
  cwd: root,
  stdio: "inherit",
});

if (result.status !== 0) {
  process.exit(result.status ?? 1);
}
