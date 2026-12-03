// Regenerates every Phlo OS app icon from the vector sources in public/icon.svg,
// scripts/icon-foreground.svg, and scripts/icon-monochrome.svg, and syncs all
// Android launcher resources into src-tauri/gen/android/app/src/main/res.
//
//   bun run icons
//
// Requires `rsvg-convert` (`brew install librsvg` on macOS, `apt install librsvg2-bin` on Linux).
import { execFileSync } from "node:child_process";
import { cpSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const iconsDir = resolve(root, "src-tauri/icons");
const androidIconsDir = resolve(iconsDir, "android");
const androidResDir = resolve(root, "src-tauri/gen/android/app/src/main/res");
const bgColor = "#050807";

function renderSvg(svgPath, size, outPath) {
  mkdirSync(dirname(outPath), { recursive: true });
  execFileSync(
    "rsvg-convert",
    ["-w", String(size), "-h", String(size), svgPath, "-o", outPath],
    { stdio: "inherit" },
  );
}

function buildRoundSvg(sourceSvgPath) {
  const raw = readFileSync(sourceSvgPath, "utf8");
  const inner = raw
    .replace(/^<svg[^>]*>/, "")
    .replace(/<\/svg>\s*$/, "")
    // Replace rounded-rect backdrop and border with a full-bleed circle
    .replace(/<rect width="1024" height="1024"[^>]*\/>/, '<circle cx="512" cy="512" r="512" fill="url(#bg)" />')
    .replace(
      /<rect x="12" y="12" width="1000" height="1000"[^>]*\/>/,
      '<circle cx="512" cy="512" r="500" stroke="#D2E0D8" stroke-opacity="0.14" stroke-width="12" />',
    );
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" fill="none">${inner}</svg>\n`;
}

// 1. Render 1024x1024 master PNG from public/icon.svg
const iconSvg = resolve(root, "public/icon.svg");
const fgSvg = resolve(root, "scripts/icon-foreground.svg");
const monoSvg = resolve(root, "scripts/icon-monochrome.svg");
const masterPng = resolve(iconsDir, "app-icon.png");

renderSvg(iconSvg, 1024, masterPng);
console.log("Rendered", masterPng);

// 2. Run `tauri icon` for desktop (macOS .icns, Windows .ico + Store logos, PNGs) and iOS
execFileSync(
  resolve(root, "node_modules/.bin/tauri"),
  ["icon", masterPng, "--ios-color", bgColor],
  { cwd: root, stdio: "inherit" },
);

// 3. Render crisp Android launcher icons (legacy square, round, adaptive foreground & monochrome)
const tmpRoundSvg = join(tmpdir(), `phlo-os-round-${process.pid}.svg`);
writeFileSync(tmpRoundSvg, buildRoundSvg(iconSvg));

const densities = {
  mdpi: { legacy: 48, adaptive: 108 },
  hdpi: { legacy: 72, adaptive: 162 },
  xhdpi: { legacy: 96, adaptive: 216 },
  xxhdpi: { legacy: 144, adaptive: 324 },
  xxxhdpi: { legacy: 192, adaptive: 432 },
};

try {
  for (const [density, sizes] of Object.entries(densities)) {
    const dir = resolve(androidIconsDir, `mipmap-${density}`);
    renderSvg(iconSvg, sizes.legacy, resolve(dir, "ic_launcher.png"));
    renderSvg(tmpRoundSvg, sizes.legacy, resolve(dir, "ic_launcher_round.png"));
    renderSvg(fgSvg, sizes.adaptive, resolve(dir, "ic_launcher_foreground.png"));
    renderSvg(monoSvg, sizes.adaptive, resolve(dir, "ic_launcher_monochrome.png"));
  }
} finally {
  rmSync(tmpRoundSvg, { force: true });
}

// 4. Write adaptive icon XMLs (API 26+) and background color resource
const adaptiveXml = `<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
  <background android:drawable="@color/ic_launcher_background" />
  <foreground android:drawable="@mipmap/ic_launcher_foreground" />
  <monochrome android:drawable="@mipmap/ic_launcher_monochrome" />
</adaptive-icon>
`;

const anydpiDir = resolve(androidIconsDir, "mipmap-anydpi-v26");
mkdirSync(anydpiDir, { recursive: true });
writeFileSync(resolve(anydpiDir, "ic_launcher.xml"), adaptiveXml);
writeFileSync(resolve(anydpiDir, "ic_launcher_round.xml"), adaptiveXml);

const valuesDir = resolve(androidIconsDir, "values");
mkdirSync(valuesDir, { recursive: true });
writeFileSync(
  resolve(valuesDir, "ic_launcher_background.xml"),
  `<?xml version="1.0" encoding="utf-8"?>
<resources>
  <color name="ic_launcher_background">${bgColor}</color>
</resources>
`,
);

// 5. Sync Android launcher resources into src-tauri/gen/android/app/src/main/res
if (existsSync(androidResDir)) {
  cpSync(androidIconsDir, androidResDir, { recursive: true });
  console.log("Synced Android launcher icons to", androidResDir);
}
