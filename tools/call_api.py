# =====================================================================
#  Calls an app's control server from the command line, as its page does:
#  POST, the X-Llama-Studio header, the body as JSON. Prints the answer.
#  The app must be running.
#
#  Run:  python3 tools/call_api.py Chat /api/status
#        python3 tools/call_api.py Code /api/load '{"model": "/home/...gguf", "ctx": 8192}'
#  Careful: some addresses change things (load, unload, delete, save). Read the
#  app's server/routes.py first. Never delete the user's models or chats.
# =====================================================================

import argparse
import json
import sys
import urllib.error
import urllib.request
from pathlib import Path

STUDIO_DIR = Path(__file__).resolve().parent.parent

parser = argparse.ArgumentParser(description="Calls an app's control server, as its page does.")
parser.add_argument('app', choices=['Chat', 'Explore', 'Code'])
parser.add_argument('path', help='for example /api/status')
parser.add_argument('json', nargs='?', default='', help='the body')
choices = parser.parse_args()

app = json.loads((STUDIO_DIR / f'Llama {choices.app}' / 'config' / 'app.json').read_text())
request = urllib.request.Request(f'http://127.0.0.1:{app["port"]}{choices.path}', method='POST',
                                 data=choices.json.encode(), headers={'X-Llama-Studio': '1'})
try:
    with urllib.request.urlopen(request) as answer:
        print(answer.read().decode())
except urllib.error.HTTPError as error:
    sys.exit(f'HTTP {error.code}: {error.read().decode()}')
except OSError:
    sys.exit(f'Llama {choices.app} does not answer on port {app["port"]}. Is it open?')
