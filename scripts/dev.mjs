import { watch } from "node:fs";
import { readFile } from "node:fs/promises";
import { createServer } from "node:http";
import { spawnSync } from "node:child_process";
import { extname, join, normalize, resolve } from "node:path";

const root = resolve(import.meta.dirname, "..");
const distDir = resolve(root, "dist");
const port = Number(process.env.PORT ?? 1420);

const mimeTypes = {
  ".html": "text/html; charset=utf-8",
  ".js": "application/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".json": "application/json",
};

function rebuild() {
  const res = spawnSync("bun", ["scripts/build.mjs", "--debug"], {
    cwd: root,
    stdio: "inherit",
  });
  return res.status === 0;
}

rebuild();

let timer = null;
function scheduleRebuild() {
  if (timer !== null) {
    clearTimeout(timer);
  }
  timer = setTimeout(() => {
    timer = null;
    rebuild();
  }, 120);
}

watch(resolve(root, "src"), { recursive: true }, scheduleRebuild);
watch(resolve(root, "public"), { recursive: true }, scheduleRebuild);

const server = createServer(async (req, res) => {
  const urlPath = (req.url ?? "/").split("?")[0];
  const relPath = urlPath === "/" ? "index.html" : urlPath.replace(/^\/+/, "");
  const safePath = normalize(join(distDir, relPath));

  if (!safePath.startsWith(distDir)) {
    res.writeHead(403);
    res.end("Forbidden");
    return;
  }

  try {
    const content = await readFile(safePath);
    const contentType = mimeTypes[extname(safePath)] ?? "application/octet-stream";
    res.writeHead(200, { "Content-Type": contentType });
    res.end(content);
  } catch {
    res.writeHead(404);
    res.end("Not found");
  }
});

server.listen(port, "0.0.0.0", () => {
  console.log(`Phlo OS dev server listening on http://localhost:${port}`);
});
