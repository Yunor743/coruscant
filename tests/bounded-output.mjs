import assert from 'node:assert/strict';
import { mkdtemp, readFile, readdir, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import boundedOutput from '../hosts/forensic/home/root/bounded-output.mjs';

let handler;
boundedOutput({ on: (name, fn) => { assert.equal(name, 'tool_result'); handler = fn; } });
const cwd = await mkdtemp(join(tmpdir(), 'dfir-output-'));
try {
  assert.equal(await handler({ content: [{ type: 'text', text: 'short' }] }, { cwd }), undefined);
  const content = [{ type: 'text', text: 'a'.repeat(10000) }, { type: 'text', text: 'b'.repeat(10000) }];
  const result = await handler({ content, isError: true, details: { exitCode: 1 } }, { cwd });
  assert.equal(result.content[0].text.length, 10000);
  assert.equal(result.content[1].text.length, 2000);
  assert.equal(content[1].text.length, 10000);
  assert.equal('isError' in result, false); // preserve the engine's error status
  assert.equal('details' in result, false);
  const directory = join(cwd, 'analysis/tool-output');
  const files = await readdir(directory);
  assert.equal(files.length, 1);
  assert.deepEqual(JSON.parse(await readFile(join(directory, files[0]), 'utf8')), content);
  assert.ok(result.content[2].text.includes(join(directory, files[0])));
  console.log('PASS: bounded context, raw output retained, original errors preserved');
} finally {
  await rm(cwd, { recursive: true, force: true });
}
