import { execFile, spawn } from "node:child_process";
import { existsSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const POST_TIMEOUT_MS = 15000;
const BUILD_SCRIPT = fileURLToPath(new URL("../bin/opencode-notifier-app", import.meta.url));
const PLIST_PREFIXES = ["[", "(", "{", '"', "'", "<"];

const bin = () =>
  process.env.OC_NOTIFIER_BIN ??
  join(homedir(), "Applications/OpenCode Notifier.app/Contents/MacOS/terminal-notifier");

const firstLine = (text) =>
  String(text ?? "")
    .split("\n")
    .map((line) => line.trim())
    .find(Boolean) ?? "";

const run = (file, args, options) =>
  new Promise((resolve) => {
    try {
      execFile(file, args, options, (error, _stdout, stderr) => {
        const code = error ? (typeof error.code === "number" ? error.code : null) : 0;
        resolve({ code, error: firstLine(stderr) || (error && code !== 0 ? firstLine(error.message) : "") });
      });
    } catch (error) {
      resolve({ code: null, error: firstLine(error?.message) });
    }
  });

const escapeValue = (value) => {
  const text = String(value ?? "");
  return PLIST_PREFIXES.some((prefix) => text.startsWith(prefix)) ? `\\${text}` : text;
};

let ensuring;

export function ensureNotifierApp() {
  ensuring ??= process.env.OC_NOTIFIER_BIN || existsSync(bin())
    ? Promise.resolve({ code: 0, error: "" })
    : run(BUILD_SCRIPT, [], {});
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
