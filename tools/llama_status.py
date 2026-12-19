# =====================================================================
#  What runs now: which apps are open, which model runs (and for which app),
#  graphics memory and free memory. Only looks, never changes anything.
#  Use it when something does not load, and after a test ("is anything left?").
#
#  Run:  python3 tools/llama_status.py
# =====================================================================

import json
import os
import socket
import subprocess
import sys
from pathlib import Path

STUDIO_DIR = Path(__file__).resolve().parent.parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(STUDIO_DIR / 'Llama Chat' / 'server'))   # for find_llama_servers

from model_files import GB, find_llama_servers   # noqa: E402  (found through the line above)


def is_open(port):
    with socket.socket() as connection:
        return connection.connect_ex(('127.0.0.1', port)) == 0


def show_apps():
    print('--- Apps (control servers)')
    for app_file in sorted(STUDIO_DIR.glob('Llama */config/app.json')):
        app = json.loads(app_file.read_text())
        model_port = f', model port {app["modelPort"]}' if app.get('modelPort') else ''
        state = 'OPEN' if is_open(app['port']) else 'closed'
        print(f'{app["title"]:<14} port {app["port"]}{model_port}: {state}')


def memory_of(process_id):
    """The memory a program uses now, in GB."""
    pages = int(Path(f'/proc/{process_id}/statm').read_text().split()[1])
    return pages * os.sysconf('SC_PAGE_SIZE') / GB


def show_models():
    print('\n--- Models (llama-server)')
    servers = find_llama_servers()
    for server in servers:
        model = Path(server['model']).name if server['model'] else '?'
        print(f'process {server["pid"]}, port {server["port"]}, {memory_of(server["pid"]):.1f} GB in memory: {model}')
    if not servers:
        print('none')

    try:
        note = json.loads((STUDIO_DIR / 'bin' / 'running-model.json').read_text())
    except OSError:
        print('note (bin/running-model.json): none')
        return
    app_state = 'is open' if Path(f'/proc/{note["appPid"]}').exists() else 'is CLOSED: its model was left behind'
    print(f'note (bin/running-model.json): {note["app"]} started process {note["pid"]} '
          f'on port {note["port"]}; the app {app_state}')


def show_computer():
    print('\n--- This computer')
    try:
        line = subprocess.run(['nvidia-smi', '--query-gpu=name,memory.used,memory.total', '--format=csv,noheader,nounits'],
                              capture_output=True, text=True, check=True).stdout.splitlines()[0]
        name, used_mib, total_mib = line.split(', ')
        print(f'graphics: {name}, {int(used_mib) / 1024:.1f} of {int(total_mib) / 1024:.1f} GB used')
    except (OSError, subprocess.CalledProcessError, IndexError, ValueError):
        print('graphics: no NVIDIA card found')
    # Lines like "MemTotal:       16131540 kB"
    memory = dict(line.split(':') for line in Path('/proc/meminfo').read_text().splitlines())
    free, total = (int(memory[name].split()[0]) / 1024 ** 2 for name in ('MemAvailable', 'MemTotal'))
    print(f'memory: {free:.1f} GB free of {total:.1f} GB')


show_apps()
show_models()
show_computer()
