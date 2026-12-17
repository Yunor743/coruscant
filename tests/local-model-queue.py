"""Exercise the forensic HTTP queue with concurrent streaming clients.

Usage: python3 tests/local-model-queue.py /path/to/haproxy
"""
import concurrent.futures
import http.server
import pathlib
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request


class Upstream(http.server.BaseHTTPRequestHandler):
    active = 0
    peak = 0
    lock = threading.Lock()

    def log_message(self, *_):
        pass

    def do_POST(self):
        body = self.rfile.read(int(self.headers['Content-Length']))
        assert self.headers['Authorization'] == 'Bearer test-only'
        assert body == b'{"stream":true}'
        with self.lock:
            Upstream.active += 1
            Upstream.peak = max(Upstream.peak, Upstream.active)
        try:
            self.send_response(200)
            self.send_header('Content-Type', 'text/event-stream')
            self.end_headers()
            for event in (b'data: {"token":"ok"}\n\n', b'data: [DONE]\n\n'):
                self.wfile.write(event)
                self.wfile.flush()
                time.sleep(0.15)
        finally:
            with self.lock:
                Upstream.active -= 1


server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Upstream)
threading.Thread(target=server.serve_forever, daemon=True).start()
with socket.socket() as reservation:
    reservation.bind(('127.0.0.1', 0))
    port = reservation.getsockname()[1]
source = (pathlib.Path(__file__).resolve().parents[1] /
          'hosts/forensic/system/default.nix').read_text()
config = source.split("    config = ''", 1)[1].split("    '';", 1)[0]
config = config.replace('127.0.0.1:11435', f'127.0.0.1:{port}')
config = config.replace('127.0.0.1:11434', f'127.0.0.1:{server.server_port}')
with tempfile.TemporaryDirectory() as work:
    path = pathlib.Path(work) / 'haproxy.cfg'
    path.write_text(config)
    subprocess.run([sys.argv[1], '-c', '-f', str(path)], check=True)
    proxy = subprocess.Popen([sys.argv[1], '-db', '-f', str(path)])
    try:
        for _ in range(100):
            try:
                with socket.create_connection(('127.0.0.1', port), timeout=.1):
                    break
            except OSError:
                time.sleep(.05)
        else:
            raise RuntimeError('proxy did not start')

        def client(_):
            req = urllib.request.Request(
                f'http://127.0.0.1:{port}/v1/chat/completions',
                data=b'{"stream":true}',
                headers={'Authorization': 'Bearer test-only',
                         'Content-Type': 'application/json'})
            with urllib.request.urlopen(req, timeout=10) as response:
                assert response.status == 200
                assert response.read() == b'data: {"token":"ok"}\n\ndata: [DONE]\n\n'

        with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
            list(pool.map(client, range(6)))
        assert Upstream.peak == 1, Upstream.peak
        print('PASS: six concurrent streams, one upstream request at a time; auth and SSE preserved')
    finally:
        proxy.terminate()
        proxy.wait(timeout=5)
        server.shutdown()
