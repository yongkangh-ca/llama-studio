# =====================================================================
#  The control server   (start here)
#
#  A small web server that runs in the background, one for each app:
#  Llama Chat on http://127.0.0.1:8787/, Llama Explore on 8788, Llama Code on 8789.
#  It serves the app's pages (its "web" folder) and does everything a page
#  can't do itself. window/window.py starts it; it stops when the app's
#  window closes.
#
#  This file is the same in every app (a copy). What is different for each app:
#    config/       its name, ports, folders and numbers (app_config.py reads them)
#    routes.py     its addresses (/api/...), the function that answers each,
#                  and what to do when the app closes
#
#  Run by hand:  python3 "Llama Chat/server/server.py"
# =====================================================================

import signal
import sys
import threading
import time

import app_config
import routes
from http_server import ControlServer

# ---------- Is the app still open? ----------
# The app window says "hello" every 5 seconds (window/window.py). When it has
# not said hello for 30 seconds, the app is closed. When the window closes it
# says so; the app then counts as closed 4 seconds later, unless a new window
# says hello in the meantime.

GONE_AFTER_SECONDS = 30
CLOSING_GRACE_SECONDS = 4


class OpenState:
    """Remembers when the window was last heard, and whether we were told to stop."""

    def __init__(self):
        self.gone_at = None   # the moment the app counts as closed (None: no window said hello yet)
        self.stop_now = threading.Event()

    def hello(self, request):
        self.gone_at = time.monotonic() + GONE_AFTER_SECONDS
        return {'ok': True}

    def closing(self, request):
        if self.gone_at is not None:
            self.gone_at = time.monotonic() + CLOSING_GRACE_SECONDS
        return {'ok': True}

    def quit(self, request):
        self.stop_now.set()   # stops at once (used by tests)
        return {'ok': True}

    def is_closed(self):
        return self.gone_at is not None and time.monotonic() > self.gone_at


def answer_config(request):
    """What the pages need from config/: the ports and limits.json (web/js/config.js)."""
    return {
        'title': app_config.APP['title'],
        'port': app_config.CONTROL_PORT,
        'modelPort': app_config.MODEL_PORT or None,
        'limits': app_config.LIMITS,
    }


def main():
    open_state = OpenState()

    # The addresses every app has, then the app's own (routes.py)
    addresses = {
        '/api/hello': open_state.hello,
        '/api/closing': open_state.closing,
        '/api/quit': open_state.quit,
        '/api/config': answer_config,
    }
    for address, function in routes.ROUTES.items():
        if address in addresses:
            raise ValueError(f'The address {address} is listed twice')
        addresses[address] = function

    # These never wait for other requests: the window's hello must always get through
    free_addresses = set(routes.SLOW_ROUTES) | {'/api/hello', '/api/closing', '/api/quit', '/api/config'}

    title = app_config.APP['title']
    try:
        server = ControlServer(app_config.CONTROL_PORT, addresses, free_addresses)
    except OSError:
        print(f'Port {app_config.CONTROL_PORT} is in use (already running?)')
        sys.exit(1)

    # Logging out of the computer sends SIGTERM: stop in the normal way then, too,
    # so the model does not keep running without its app
    for signal_number in (signal.SIGTERM, signal.SIGINT):
        signal.signal(signal_number, lambda *_: open_state.stop_now.set())

    threading.Thread(target=server.serve_forever, daemon=True).start()
    print(f'{title} running: http://127.0.0.1:{app_config.CONTROL_PORT}/', flush=True)

    while not open_state.stop_now.wait(timeout=1):
        if open_state.is_closed():
            break

    # The app is closed: e.g. stop the model, or pause downloads (they continue next time).
    # Under the server's lock, so no request starts a model while we stop.
    with server.one_at_a_time:
        for function in routes.WHEN_CLOSING:
            try:
                function()
            except Exception as error:
                print(f'While closing: {error}', file=sys.stderr)
        server.shutdown()
        server.server_close()


if __name__ == '__main__':
    main()
