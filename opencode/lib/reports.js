// Local HTML files named in a session's chat, listed while they still exist.

import { open, realpath } from "node:fs/promises";
import { homedir, tmpdir } from "node:os";
import { basename, join, normalize } from "node:path";
import { collectMentions, mergeMentions } from "./session-mentions.js";

const MAX_REPORTS = 10;
export const REPORT_CHECK_MS = 10_000;

// Not after a word character, `:`, `/` or `.`, so the path part of a web URL never counts.
const REPORT_PATH = /(?<![\w:/.])(?:file:\/\/)?((?:\/|~\/|\$TMPDIR\/)[^\s'"`()[\]<>|,;*]*?\.html?)(?![\w/-]|\.\w)/g;
const TITLE = /<title[^>]*>([\s\S]*?)<\/title>/i;
const TITLE_BYTES = 64 * 1024;
const NOT_A_REPORT = new Set(["ENOENT", "ENOTDIR", "EISDIR"]);

function expand(path, env) {
  if (path.startsWith("~/")) return join(env.home, path.slice(2));
  if (path.startsWith("$TMPDIR/")) return join(env.tmpdir, path.slice("$TMPDIR/".length));
  return normalize(path);
}

export function reportPaths(text, env = { home: homedir(), tmpdir: tmpdir() }) {
  if (!text?.includes(".htm")) return [];
  return [...text.matchAll(REPORT_PATH)].map((match) => expand(match[1], env));
}

export function collectReportPaths(messages) {
  return collectMentions(messages, { text: reportPaths });
}

async function readReport(path) {
  try {
    const real = await realpath(path);
    const file = await open(real);
    try {
      const { buffer, bytesRead } = await file.read(Buffer.alloc(TITLE_BYTES), 0, TITLE_BYTES, 0);
      const title = buffer.toString("utf8", 0, bytesRead).match(TITLE)?.[1].replace(/\s+/g, " ").trim();
      return { path: real, title: title || basename(real) };
    } finally {
      await file.close();
    }
  } catch (error) {
    if (!NOT_A_REPORT.has(error.code)) console.error(error);
    return undefined;
  }
}

export async function listReports(paths, limit = MAX_REPORTS) {
  const reports = (await Promise.all(paths.map(readReport))).filter(Boolean);
  const byPath = new Map(reports.map((report) => [report.path, report]));
  const listed = mergeMentions(reports.map((report) => report.path), limit).map((path) => byPath.get(path));
  const repeated = (title) => listed.filter((report) => report.title === title).length > 1;
  return listed.map((report) => (repeated(report.title) ? { ...report, title: basename(report.path) } : report));
}
