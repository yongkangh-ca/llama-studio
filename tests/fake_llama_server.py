# =====================================================================
#  A pretend llama-server for tests: no model, no graphics card. It takes the
#  same arguments, answers the addresses the apps use, and "writes" a short
#  fixed answer. Started through TestStudio.add_fake_engine (test_helpers.py).
#
#  A model file with "broken" in its name makes it stop at once, like a
#  model that cannot be loaded. "slow" in the name: it is ready after 3 seconds.
# =====================================================================

import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

arguments = sys.argv[1:]
if '--version' in arguments:
    print('version: 1.0 (build 100, commit test)')
    sys.exit(0)
if '--list-devices' in arguments:
    print('Available devices:')
    sys.exit(0)


def value_of(name):
    return arguments[arguments.index(name) + 1]


model_path, port = value_of('-m'), int(value_of('--port'))
if 'broken' in model_path:
    print('0.00.001.000 E failed to load the model (test)', file=sys.stderr)
    sys.exit(1)

ready_at = time.monotonic() + (3 if 'slow' in model_path else 0)
ANSWER = ['Hello', ' from', ' the', ' **test**', ' model.']


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def send(self, data, status=200, content_type='application/json'):
        content = data if isinstance(data, bytes) else json.dumps(data).encode()
        self.send_response(status)
        self.send_header('Content-Type', content_type)
        self.send_header('Access-Control-Allow-Origin', self.headers.get('Origin') or '*')
        self.send_header('Access-Control-Allow-Headers', '*, Content-Type')
        self.send_header('Content-Length', str(len(content)))
        self.end_headers()
        self.wfile.write(content)

    def do_OPTIONS(self):
        self.send(b'')

    def do_GET(self):
        if self.path == '/health':
            self.send({'status': 'ok'}, 200 if time.monotonic() > ready_at else 503)
        elif self.path == '/props':
            self.send({'model_path': model_path, 'default_generation_settings': {'n_ctx': int(value_of('-c'))},
                       'test_arguments': arguments})
        elif self.path == '/slots':
            self.send([{'id': 0, 'id_task': 5, 'is_processing': False, 'n_ctx': int(value_of('-c')), 'n_prompt_tokens': 42}])
        else:
            self.send({'error': 'not found'}, 404)

    def do_POST(self):
        request = json.loads(self.rfile.read(int(self.headers.get('Content-Length') or 0)) or b'{}')
        if not request.get('stream'):   # the whole answer at once (tools/give_assignment.py)
            self.send({'choices': [{'message': {'content': ''.join(ANSWER)}, 'finish_reason': 'stop'}],
                       'usage': {'prompt_tokens': 3, 'completion_tokens': len(ANSWER)}})
            return
        pieces = [{'choices': [{'delta': {'content': word}}]} for word in ANSWER]
        pieces.append({'choices': [{'delta': {}, 'finish_reason': 'stop'}], 'timings': {
            'cache_n': 0, 'prompt_n': 1000, 'prompt_ms': 500, 'predicted_n': 5, 'predicted_ms': 100}})
        text = ''.join(f'data: {json.dumps(piece)}\n\n' for piece in pieces) + 'data: [DONE]\n\n'
        self.send(text.encode(), content_type='text/event-stream')


ThreadingHTTPServer(('127.0.0.1', port), Handler).serve_forever()
