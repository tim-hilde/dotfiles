import { execFile, spawn } from "node:child_process";
import { existsSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const POST_TIMEOUT_MS = 15000;
const BUILD_TIMEOUT_MS = 60000;
const BUILD_SCRIPT = fileURLToPath(new URL("../bin/opencode-notifier-app", import.meta.url));
const PLIST_PREFIXES = ["[", "(", "{", '"', "'", "<"];

const bin = () =>
  process.env.OC_NOTIFIER_BIN ||
  join(homedir(), "Applications/OpenCode Notifier.app/Contents/MacOS/terminal-notifier");

const firstLine = (text) =>
  text
    .split("\n")
    .map((line) => line.trim())
    .find(Boolean) ?? "";

const run = (file, args, options) =>
  new Promise((resolve) => {
    execFile(file, args, options, (error, _stdout, stderr) => {
      const code = error ? (error.killed ? null : error.code ?? error.signal) : 0;
      resolve({ code, error: firstLine(stderr) });
    });
  });

const escapeValue = (value) =>
  PLIST_PREFIXES.some((prefix) => value.startsWith(prefix)) ? `\\${value}` : value;

let ensuring;

function ensureNotifierApp() {
  ensuring ??= process.env.OC_NOTIFIER_BIN || existsSync(bin())
    ? Promise.resolve({ code: 0, error: "" })
    : run(BUILD_SCRIPT, [], { timeout: BUILD_TIMEOUT_MS });
  return ensuring;
}

export async function postNotification({ group, title, subtitle, message, execute }) {
  const ready = await ensureNotifierApp();
  if (ready.code !== 0) return ready;
  return run(
    bin(),
    [
      "-group", group,
      "-title", escapeValue(title),
      "-subtitle", escapeValue(subtitle),
      "-message", escapeValue(message),
      "-execute", execute,
    ],
    { timeout: POST_TIMEOUT_MS },
  );
}

export function removeNotification(group) {
  try {
    const child = spawn(bin(), ["-remove", group], { detached: true, stdio: "ignore" });
    child.on("error", () => {});
    child.unref();
  } catch {}
}
