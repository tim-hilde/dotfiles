import { mkdirSync, watch } from "node:fs";
import { join } from "node:path";

export function watchJsonFiles(dir, onChange) {
  try {
    mkdirSync(dir, { recursive: true, mode: 0o700 });
    const watcher = watch(dir, { persistent: false }, (_event, name) => {
      if (typeof name === "string" && name.endsWith(".json")) onChange(join(dir, name));
    });
    watcher.on("error", console.error);
    return () => watcher.close();
  } catch (error) {
    console.error(error);
    return () => {};
  }
}
