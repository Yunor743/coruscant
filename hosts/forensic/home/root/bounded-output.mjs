import { mkdir, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { randomUUID } from 'node:crypto';

// Keep raw results on disk, not in every subsequent model request. Bulk forensic
// output otherwise fills the context before the analyst writes a single finding.
export default function boundedOutput(pi) {
  pi.on('tool_result', async (event, ctx) => {
    const size = event.content.reduce((n, c) => n + (c.type === 'text' ? c.text.length : 0), 0);
    if (size <= 12000) return;
    const directory = join(ctx.cwd, 'analysis', 'tool-output');
    await mkdir(directory, { recursive: true });
    const file = join(directory, randomUUID() + '.json');
    await writeFile(file, JSON.stringify(event.content), { mode: 0o600, flag: 'wx' });
    let remaining = 12000;
    const content = [];
    for (const item of event.content) {
      if (item.type !== 'text') { content.push(item); continue; }
      if (remaining > 0) content.push({ ...item, text: item.text.slice(0, remaining) });
      remaining = Math.max(0, remaining - item.text.length);
    }
    content.push({ type: 'text', text: `\n[Output abbreviated. Full tool content: ${file}. Query that file or the original evidence for specific fields/rows; do not read it all back into context. Save conclusions with source references before expanding the search.]` });
    return { content };
  });
}
