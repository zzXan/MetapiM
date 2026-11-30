"""Exercise the compiled WidgetNetwork client against a local Metapi-shaped fixture."""

import json
import subprocess
import sys
import threading
from collections import defaultdict
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

seen = defaultdict(set)
summary_windows = defaultdict(list)
violations = []
TODAY_START = datetime(2026, 11, 26, 16, tzinfo=timezone.utc)
HISTORICAL_WINDOWS = {
    (TODAY_START - timedelta(days=offset), TODAY_START - timedelta(days=offset - 1))
    for offset in range(1, 7)
}
PARTIAL_WINDOWS = {
    (start, start + timedelta(hours=19))
    for start in (TODAY_START - timedelta(days=1), TODAY_START)
}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_args):
        pass

    def do_GET(self):
        url = urlsplit(self.path)
        _, mode, *parts = url.path.split('/')
        path = '/'.join(parts)
        if path == 'unexpected':
            violations.append('followed redirect')
            self.send_error(500)
            return
        if self.headers.get('Authorization') != 'Bearer fixture-only' or 'fixture-only' in self.path:
            violations.append('unexpected authentication transport')
            self.send_error(401)
            return
        query = parse_qs(url.query)
        if path == 'api/stats/dashboard' and query == {'view': ['summary']}:
            if mode == 'redirect':
                self.send_response(302)
                self.send_header('Location', '/redirect/unexpected')
                self.end_headers()
                return
            payload = {'totalBalance': 128.5}
        elif path == 'api/sites' and not query:
            if mode == 'previous-failed':
                self.send_error(503)
                return
            payload = [
                {'id': 2, 'name': 'Beta', 'totalBalance': 0},
                {'id': 3, 'name': 'Gamma', 'totalBalance': -0.50},
                {'id': 1, 'name': 'Alpha', 'totalBalance': 8.25, 'apiKey': 'fixture-secret'},
                {'id': 4, 'name': 'Delta', 'totalBalance': None},
            ] if mode != 'capped' else []
        elif path == 'api/stats/proxy-logs' and query.get('view') in (['query'], ['meta']):
            start = datetime.fromisoformat(query['from'][0])
            end = datetime.fromisoformat(query['to'][0])
            meta = query['view'] == ['meta']
            window = (start, end)
            historical = meta and window in HISTORICAL_WINDOWS
            daily = window in PARTIAL_WINDOWS
            if not historical and (not daily or (not meta and query.get('limit') != ['100'])):
                violations.append('invalid time window or page size')
                self.send_error(400)
                return
            if meta:
                summary_windows[mode].append(window)
                if mode == 'legacy' or (mode == 'previous-failed' and not historical and end.day == 26) or (historical and start.day == 24):
                    self.send_error(404)
                    return
                cost = (0.9 if historical else 0.5) if end.day == 26 else (0 if mode == 'zero-cost' else 1.234567)
                total, success = ((0, 0) if start.day == 23 else (100, 90)) if historical else ((1, 1) if end.day == 26 else (2800, 2660))
                if historical and start.day in (20, 21):
                    total, success = (120, 90) if start.day == 20 else (121, 90)
                payload = {'summary': {'totalCost': 0 if total == 0 else cost, 'totalCount': total, 'successCount': success, 'failedCount': total - success}}
            elif end.day == 26:
                if mode == 'previous-failed':
                    self.send_error(503)
                    return
                rows = [{'id': 1, 'createdAt': query['from'][0], 'status': 'success'}] if mode == 'full' else []
                payload = {'total': len(rows), 'items': rows}
            else:
                offset = int(query['offset'][0])
                seen[mode].add(offset)
                total = 12001 if mode in ('capped', 'zero-cost') else (0 if mode == 'redirect' else 2751)
                shown_total = total - 1 if mode == 'inconsistent' and offset > 0 else total
                items = []
                for index in range(offset, min(offset + 100, total)):
                    items.append({
                        'id': total - index,
                        'createdAt': (start if index == total - 1 else end - timedelta(seconds=index + 1)).astimezone(timezone.utc).strftime('%Y-%m-%d %H:%M:%S'),
                        'status': 'failed' if index < 23 else 'success',
                        'downstreamKeyName': 'Agent Router' if index < 1890 else 'Moyuu' if index < 2553 else 'Xcode',
                        'latencyMs': 287, 'promptTokens': 100, 'completionTokens': 2,
                        'cacheReadTokens': 90, 'cacheCreationTokens': 0,
                        'estimatedCost': (2.75 if index == 0 else 0) if mode == 'legacy' else None,
                    })
                payload = {'total': shown_total, 'items': items}
        else:
            violations.append('unexpected endpoint or query parameters')
            self.send_error(404)
            return
        data = json.dumps(payload).encode()
        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)


if __name__ == '__main__':
    with ThreadingHTTPServer(('127.0.0.1', 0), Handler) as server:
        worker = threading.Thread(target=server.serve_forever, daemon=True)
        worker.start()
        try:
            subprocess.run([sys.argv[1], f'http://127.0.0.1:{server.server_port}'], check=True, timeout=45)
        finally:
            server.shutdown()
        worker.join()
    assert not violations, violations
    expected = HISTORICAL_WINDOWS | PARTIAL_WINDOWS
    actual = summary_windows['full']
    assert set(actual) == expected, f'rolling seven days missing windows: {sorted(expected - set(actual))}'
    assert len(actual) == len(expected), f'duplicate summary windows: {actual}'
    assert seen['full'] == set(range(0, 2751, 100)), seen
    assert seen['capped'] == {0}, seen
