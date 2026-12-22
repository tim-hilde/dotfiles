// What a session's chat names: user messages and assistant text, plus subagent results and tool parts for finders that read them.

function messageMentions(message, find) {
  if (message.type === "user") return find.text(message.text);
  if (message.type === "synthetic" && message.metadata?.source === "subagent") return find.subagent?.(message.text) ?? [];
  if (message.type !== "assistant") return [];
  return (message.content ?? []).flatMap((part) => {
    if (part.type === "text") return find.text(part.text);
    if (part.type === "tool") return find.tool?.(part) ?? [];
    return [];
  });
}

export function collectMentions(messages, find) {
  return messages.flatMap((message) => messageMentions(message, find));
}

export function mergeMentions(items, limit) {
  const latestFirst = [];
  for (const item of items.toReversed()) if (!latestFirst.includes(item)) latestFirst.push(item);
  return latestFirst.slice(0, limit).toReversed();
}

export async function findMentionsInHistory(listPage, collect, limit, maxPages = 10) {
  let found = [];
  try {
    let cursor;
    for (let page = 0; page < maxPages; page++) {
      const { data, cursor: next } = await listPage(cursor);
      found = [...collect(data.toReversed()), ...found];
      cursor = next?.next;
      if (!cursor || mergeMentions(found, Infinity).length >= limit) break;
    }
  } catch {}
  return mergeMentions(found, limit);
}
