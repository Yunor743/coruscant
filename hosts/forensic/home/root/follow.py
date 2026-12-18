"""Print a live, one-line-per-event feed of omo (senpi) sessions.

omo's print mode (`omo -p`) is silent until its final answer, but it appends
every message to a session transcript (~/.omo/agent/sessions/**/*.jsonl) as
it goes. This tails those transcripts and renders what the analyst thinks,
says, runs and gets back. Delegated tasks write theirs under
~/.omo/agent/projects/*/senpi-task/children/<task>/sessions/: they are
followed too, each line tagged with its task id.

    dfir-follow                follow the latest session (from its start) and
                               every session created afterwards
    dfir-follow --new          only sessions created from now on
    dfir-follow FILE.jsonl     print that transcript and exit (-f: keep following)
    dfir-follow DIR            same as the default, for another sessions directory

dfir-autonomous runs it with `--new --stderr`: the feed belongs to the
lifecycle stream, the analyst's final answer stays alone on stdout.
"""
import argparse
import json
import os
from pathlib import Path
import signal
import sys
import time

SESSIONS = Path.home() / '.omo/agent/sessions'
DIM, RED, GREEN, CYAN, BOLD, RESET = '\033[2m', '\033[31m', '\033[32m', '\033[36m', '\033[1m', '\033[0m'


def one_line(text, limit):
    text = ' '.join(str(text).split())
    return text if len(text) <= limit else text[:limit - 1] + '…'


def count(n):
    return f'{n / 1000:.1f}k' if n >= 1000 else str(n)


def call_summary(name, args):
    """The part of a tool call worth reading: the command, the path..."""
    if not isinstance(args, dict):
        return one_line(args, 200)
    if name == 'bash':
        return one_line(args.get('command', ''), 220)
    if name in ('read', 'write', 'edit', 'ls', 'find'):
        path = args.get('path') or args.get('file_path') or ''
        extra = args.get('pattern') or ''
        return one_line(f'{path} {extra}', 200)
    if name == 'grep':
        return one_line(f"{args.get('pattern', '')}  {args.get('path', '')}", 200)
    shown = {k: v for k, v in args.items() if k != 'summary'}
    return one_line(json.dumps(shown, ensure_ascii=False), 200)


def render(row):
    """Yield (style, text) lines for one transcript record; most are silent."""
    kind = row.get('type')
    if kind == 'session':
        yield BOLD, f"session {str(row.get('id', ''))[:8]} started in {row.get('cwd', '?')}"
    elif kind == 'model_change':
        yield DIM, f"model {row.get('provider', '?')}/{row.get('modelId', '?')}"
    elif kind == 'compaction':
        yield DIM, 'context compacted'
    elif kind == 'message':
        message = row.get('message') or {}
        role = message.get('role')
        content = message.get('content')
        if isinstance(content, str):
            content = [{'type': 'text', 'text': content}]
        parts = [p for p in content or [] if isinstance(p, dict)]
        if role == 'user':
            text = ' '.join(p.get('text', '') for p in parts if p.get('type') == 'text')
            yield BOLD, 'mission: ' + one_line(text, 300)
        elif role == 'assistant':
            usage = (message.get('usage') or {}).get('totalTokens')
            context = f'  [ctx {count(usage)}]' if isinstance(usage, int) and usage else ''
            for part in parts:
                if part.get('type') == 'thinking' and str(part.get('thinking', '')).strip():
                    yield DIM, '… ' + one_line(part['thinking'], 300)
                elif part.get('type') == 'text' and str(part.get('text', '')).strip():
                    yield '', '» ' + one_line(part['text'], 600)
                elif part.get('type') == 'toolCall':
                    name = part.get('name', '?')
                    yield CYAN, f"▸ {name}  {call_summary(name, part.get('arguments'))}{context}"
                    context = ''
            if message.get('errorMessage'):
                yield RED, '✗ ' + one_line(message['errorMessage'], 300)
        elif role == 'toolResult':
            name = message.get('toolName', '?')
            text = '\n'.join(p.get('text', '') for p in parts if p.get('type') == 'text')
            status = (message.get('details') or {}).get('status')
            if status == 'running' and not message.get('isError'):
                # Long command detached to the background: still working.
                yield DIM, f'⧖ {name} (still running in background)  ' + one_line(text, 160)
            elif message.get('isError') or status not in (None, 'completed'):
                reason = status if status not in (None, 'completed') else 'error'
                yield RED, f'✗ {name} ({reason})  ' + one_line(text, 220)
            else:
                lines = text.count('\n') + 1 if text.strip() else 0
                yield GREEN, f'✓ {name}  {lines} line{"s" if lines != 1 else ""}, {count(len(text))} chars'


class Feed:
    def __init__(self, out, color):
        self.out, self.color = out, color
        self.offsets = {}   # path -> bytes consumed (complete lines only)
        self.tags = {}      # path -> short label, shown once several sessions run

    def track(self, path, from_start=True):
        if path not in self.offsets:
            try:
                self.offsets[path] = 0 if from_start else path.stat().st_size
            except OSError:
                return
            # A delegated task is named by its directory (children/<task id>),
            # a root session by the tail of <timestamp>_<session id>.jsonl.
            parts = path.parts
            if 'children' in parts[:-1]:
                self.tags[path] = parts[parts.index('children') + 1]
            else:
                self.tags[path] = path.stem.rsplit('_', 1)[-1][-6:]

    def drain(self):
        for path in sorted(self.offsets):
            try:
                with path.open('rb') as stream:
                    stream.seek(self.offsets[path])
                    data = stream.read()
            except OSError:
                continue
            # The writer may be mid-line: keep the incomplete tail for next time.
            end = data.rfind(b'\n') + 1
            self.offsets[path] += end
            for raw in data[:end].splitlines():
                try:
                    row = json.loads(raw)
                except (ValueError, UnicodeError):
                    continue
                if isinstance(row, dict):
                    self.emit(path, row)
        self.out.flush()

    def emit(self, path, row):
        stamp = str(row.get('timestamp', ''))[11:19] or '--:--:--'
        tag = f' {self.tags[path]}' if len(self.offsets) > 1 else ''
        for style, text in render(row):
            if self.color and style:
                text = style + text + RESET
            print(f'[omo {stamp}{tag}] {text}', file=self.out)


def transcripts(root):
    """Root sessions under `root`, plus the task children of the same agent home."""
    found = set(root.glob('**/*.jsonl'))
    found.update(root.parent.glob('projects/*/senpi-task/children/*/sessions/**/*.jsonl'))
    return found


def main(argv=None):
    parser = argparse.ArgumentParser(prog='dfir-follow', description='Live feed of omo sessions.')
    parser.add_argument('target', nargs='?', help='session .jsonl file or sessions directory')
    parser.add_argument('--new', action='store_true', help='only sessions created from now on')
    parser.add_argument('-f', '--follow', action='store_true', help='keep following a FILE')
    parser.add_argument('--stderr', action='store_true', help='write the feed to stderr')
    parser.add_argument('--interval', type=float, default=0.5, help=argparse.SUPPRESS)
    args = parser.parse_args(argv)

    out = sys.stderr if args.stderr else sys.stdout
    feed = Feed(out, out.isatty() and 'NO_COLOR' not in os.environ)
    target = Path(args.target) if args.target else SESSIONS
    if target.is_file():
        feed.track(target)
        feed.drain()
        if not args.follow:
            return 0
        root, known = None, set()
    else:
        root = target
        known = transcripts(root)
        if not args.new and known:
            feed.track(max(known, key=lambda p: p.stat().st_mtime))

    stopping = []
    for sig in (signal.SIGINT, signal.SIGTERM):
        signal.signal(sig, lambda *_: stopping.append(1))
    try:
        while not stopping:
            if root is not None:
                for path in transcripts(root) - known:
                    known.add(path)
                    feed.track(path)
            feed.drain()
            time.sleep(args.interval)
        feed.drain()   # what was written just before the stop request
    except BrokenPipeError:
        pass
    return 0


if __name__ == '__main__':
    sys.exit(main())
