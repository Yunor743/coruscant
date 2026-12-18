import { readFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';

// The `--tools` allowlist of the local profile, for sessions that are not
// started from a command line (a session opened on omo's host, which the
// native interface attaches to): ~/.omo/coruscant-tools holds the comma-
// separated tool names to keep. No file, no restriction.
export default function toolAllowlist(pi) {
  pi.on('session_start', async () => {
    let wanted;
    try {
      wanted = readFileSync(join(homedir(), '.omo', 'coruscant-tools'), 'utf8').split(',').map((name) => name.trim()).filter(Boolean);
    } catch {
      return;
    }
    if (wanted.length > 0) pi.setActiveTools(wanted);
  });
}
