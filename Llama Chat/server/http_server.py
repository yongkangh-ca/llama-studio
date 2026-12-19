# =====================================================================
#  http_server: reading requests and sending replies, and the security
#  rules for both  (used by server.py; the same in every app)
#
#  A function that answers an address gets a Request and returns:
#    a dict           sent as JSON
#    a JsonText       text that is JSON already (a chat file), sent unchanged
#    a FileBytes      the bytes of a file, with their type
#  When it raises an error, the page gets {"error": "<the message>"}.
# =====================================================================

import json
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, unquote, urlsplit

import app_config

# Which file types the pages may load, and how to label them
CONTENT_TYPES = {
    '.html': 'text/html; charset=utf-8',
    '.css': 'text/css; charset=utf-8',
    '.js': 'text/javascript; charset=utf-8',
    '.woff2': 'font/woff2',
    '.svg': 'image/svg+xml',
    '.png': 'image/png',
    '.ico': 'image/x-icon',
    '.bcmap': 'application/octet-stream',   # helper files for reading Chinese/Japanese/Korean PDFs
}

OWN_ADDRESS = f'http://127.0.0.1:{app_config.CONTROL_PORT}'


class UserError(Exception):
    """A problem to show to the user as it is written (a wrong name, a full disk...)."""

    def __init__(self, message, status=500):
        super().__init__(message)
        self.status = status


class JsonText(str):
    """Text that is JSON already."""


class FileBytes:
    def __init__(self, content, content_type):
        self.content = content
        self.content_type = content_type


class Request:
    """What a page asked: the part after "?", the body as text, and the body read as JSON."""

    def __init__(self, query, text):
        self.query = query   # e.g. {'file': 'trip.json'}
        self.text = text
        self._body = None

    @property
    def body(self):
        # Read only when a function asks for it: chats are stored exactly as sent
        if self._body is None:
            parsed = json.loads(self.text) if self.text.strip() else {}
            self._body = parsed if isinstance(parsed, dict) else {}
        return self._body


# ---------- What a page may load and talk to ----------

def security_policy(relative_path, content_type):
    """The "Content-Security-Policy" of a file, or None."""
    # The calculator's sandbox may only compute: no network requests, no other
    # scripts (see Llama Chat/web/js/tools/calculator-worker.js)
    if relative_path == 'js/tools/calculator-worker.js':
        return "default-src 'none'; script-src 'unsafe-eval'"
    # Our pages may load things only from this app and talk only to this app and
    # (Llama Chat) the model. So nothing in a model's answer or a model card (a picture, a
    # style...) can quietly send your data to a web site. Web pages for the
    # tools are downloaded by this server (web_pages.py).
    if content_type.startswith('text/html'):
        connect_to = ' '.join(["'self'", *app_config.APP['pageMayConnectTo']])
        return '; '.join([
            "default-src 'self'",
            "script-src 'self'",
            "style-src 'self' 'unsafe-inline'",
            "img-src 'self' data: blob:",
            "font-src 'self' data:",
            f'connect-src {connect_to}',
            "worker-src 'self' blob:",
            "object-src 'none'",
            "frame-src 'none'",
            "base-uri 'none'",
            "form-action 'none'",
        ])
    return None


def find_web_file(url_path):
    """The file in the "web" folder for an address, or None. Anything outside that folder is refused."""
    if url_path == '/':
        url_path = '/' + app_config.APP['startPage']
    relative = unquote(url_path).lstrip('/')   # e.g. css/base.css
    if '\0' in relative:
        return None
    web_dir = app_config.WEB_DIR.resolve()
    full_path = (web_dir / relative).resolve()   # also resolves tricks like "css/../../config"
    if not full_path.is_relative_to(web_dir) or not full_path.is_file():
        return None
    if full_path.suffix.lower() not in CONTENT_TYPES:
        return None
    return full_path


# ---------- The server ----------

class ControlServer(ThreadingHTTPServer):
    """Answers each request in its own thread, but runs only one /api/ function at a
    time (one_at_a_time), so two requests never change the same thing at once.
    The addresses in free_addresses don't wait for that: slow ones that only ask
    another web site, and the window's hello."""

    daemon_threads = True

    def __init__(self, port, addresses, free_addresses):
        self.addresses = addresses
        self.free_addresses = free_addresses
        self.one_at_a_time = threading.RLock()
        super().__init__(('127.0.0.1', port), RequestHandler)   # only this computer can connect

    def answer(self, path, request):
        function = self.addresses[path]
        if path in self.free_addresses:
            return function(request)
        with self.one_at_a_time:
            return function(request)


class RequestHandler(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'   # keeps the connection open between requests: faster

    def log_message(self, *_):
        pass   # no line in the terminal for every request

    def do_GET(self):
        self.handle_request()

    def do_POST(self):
        self.handle_request()

    def handle_request(self):
        address = urlsplit(self.path)
        try:
            # Another web site that points its name at this computer is refused here
            if self.headers.get('Host') != f'127.0.0.1:{app_config.CONTROL_PORT}':
                self.close_connection = True
                self.send_json({'error': 'Not allowed'}, 403)
            elif address.path.startswith('/api/'):
                self.answer_api(address)
            else:
                self.read_body()
                self.send_web_file(address.path)
        except (BrokenPipeError, ConnectionResetError):
            self.close_connection = True   # the page is gone: nobody to answer

    # Addresses under /api/ read and change things, so only this app's own pages may
    # use them. They always send a POST with the header "X-Llama-Studio: 1".
    # A picture or link in a model's answer, or another web site, cannot do that.
    def is_from_app(self):
        origin = self.headers.get('Origin')
        return (self.command == 'POST'
                and self.headers.get('X-Llama-Studio') == '1'
                and (not origin or origin == OWN_ADDRESS))

    def answer_api(self, address):
        if not self.is_from_app():
            self.close_connection = True   # its body was not read
            self.send_json({'error': 'Not allowed'}, 403)
            return
        body_text = self.read_body()
        if address.path not in self.server.addresses:
            self.send_bytes(b'', 'text/plain', 404)
            return
        query = {name: values[0] for name, values in parse_qs(address.query).items()}
        try:
            reply = self.server.answer(address.path, Request(query, body_text))
        except UserError as error:
            self.send_json({'error': str(error)}, error.status)
        except Exception as error:
            self.send_json({'error': str(error) or type(error).__name__}, 500)
        else:
            self.send_reply(reply)

    def read_body(self):
        length = int(self.headers.get('Content-Length') or 0)
        return self.rfile.read(length).decode('utf-8', errors='replace') if length > 0 else ''

    # ---------- Replies ----------

    def send_reply(self, reply):
        if isinstance(reply, FileBytes):
            self.send_bytes(reply.content, reply.content_type)
        elif isinstance(reply, JsonText):
            self.send_bytes(reply.encode('utf-8'), 'application/json; charset=utf-8')
        else:
            self.send_json(reply)

    def send_json(self, data, status=200):
        text = json.dumps(data, ensure_ascii=False, default=str)
        self.send_bytes(text.encode('utf-8'), 'application/json; charset=utf-8', status)

    def send_bytes(self, content, content_type, status=200, extra_headers=()):
        self.send_response(status)
        self.send_header('Content-Type', content_type)
        self.send_header('Content-Length', str(len(content)))
        self.send_header('X-Content-Type-Options', 'nosniff')   # never guess another type
        for name, value in extra_headers:
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(content)

    def send_web_file(self, url_path):
        file = find_web_file(url_path)
        if not file:
            self.send_bytes(b'', 'text/plain', 404)
            return
        relative = file.relative_to(app_config.WEB_DIR.resolve()).as_posix()
        content_type = CONTENT_TYPES[file.suffix.lower()]
        # Libraries in "vendor" never change, so the browser may keep them for a week.
        # Our own files are checked every time, so changes show up straight away.
        headers = [('Cache-Control', 'max-age=604800' if relative.startswith('vendor/') else 'no-cache')]
        policy = security_policy(relative, content_type)
        if policy:
            headers.append(('Content-Security-Policy', policy))
        self.send_bytes(Path(file).read_bytes(), content_type, 200, headers)
