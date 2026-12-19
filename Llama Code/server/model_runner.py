# =====================================================================
#  model_runner: running a model  (the same in Llama Chat and Llama Code)
#
#  Starts llama-server with the chosen model, tells whether it is ready,
#  and stops it. The port is the app's "modelPort" in config/app.json (Llama Chat
#  8080, Llama Code 8081). The list of models is in model_files.py.
#
#  One model at a time on the whole computer: the graphics card and memory
#  hold only one. Loading another model in this app stops the one before.
#  If another app has a model loaded, loading is refused (refuse_if_other_model):
#  no app ever stops a model it did not start. The app that started the model
#  says so in bin/running-model.json.
#
#  Speed-up (speculative decoding): a small helper file (from
#  models/<author>/helper/<model>, downloaded in Llama Explore) guesses the next few
#  words, and the big model checks them all at once. Same answers, but faster when
#  the guesses are right.
# =====================================================================

import json
import os
import re
import signal
import subprocess
import time
import urllib.error
import urllib.request
from datetime import datetime
from pathlib import Path

import model_files
from app_config import APP, DATA_DIR, ENGINE_DIR, MODEL_PORT, MODELS_DIR, get_limit
from engine import SERVER_PROGRAM, find_engine, get_engine
from http_server import UserError

LOG_FILE = DATA_DIR / 'server.log'              # llama-server's messages (shown if loading fails)
OUTPUT_FILE = DATA_DIR / 'server.out.log'
OWNER_FILE = ENGINE_DIR / 'running-model.json'   # which app started the model that runs now
LOG_LINES_SHOWN = 60


class RunningModel:
    """Everything about the model that is running now."""

    def __init__(self):
        self.process = None       # the running llama-server
        self.started_at = None    # when it was started
        self.name = None          # file name of the loaded model
        self.has_vision = False   # can it see images?
        self.speedup = None       # file name of the speed-up helper file, if one is used
        self.is_ready = False     # has it finished loading?

    def is_running(self):
        return self.process is not None and self.process.poll() is None


MODEL = RunningModel()


# ---------- Starting and stopping ----------

def load_model(request):
    """The address /api/load: { model, ctx, ngl, flashAttn, draft }."""
    body = request.body
    start_model(body.get('model') or '', int(body.get('ctx') or 0), body.get('ngl'),
                bool(body.get('flashAttn')), body.get('draft') or '')
    return {'ok': True}


def start_model(model_path, context_size, gpu_layers, flash_attention, speedup_path=''):
    """speedup_path: a speed-up helper file in a helper folder, or empty for none."""
    global MODEL
    model = check_model_path(model_path)
    engine = get_engine()   # with none installed: a message that says where to install it
    speedup = check_speedup_path(speedup_path) if speedup_path else None
    vision_file = find_vision_file(model)
    arguments = build_arguments(model, context_size, gpu_layers, flash_attention,
                                vision_file, speedup, find_missing_part(model))
    refuse_if_other_model()
    stop_model()

    started = RunningModel()
    with open(LOG_FILE, 'wb') as log, open(OUTPUT_FILE, 'wb') as output:
        started.process = subprocess.Popen(
            [str(engine['folder'] / SERVER_PROGRAM), *arguments],
            cwd=engine['folder'], stdin=subprocess.DEVNULL, stdout=output, stderr=log,
            start_new_session=True)   # Ctrl+C in a terminal stops the app, and the app stops the model
    started.started_at = datetime.now()
    started.name = model.name
    started.has_vision = vision_file is not None
    started.speedup = speedup.name if speedup else None
    MODEL = started

    # Tell the other apps who started this model (appPid: this control server)
    OWNER_FILE.write_text(json.dumps({
        'app': APP['title'], 'appPid': os.getpid(), 'pid': started.process.pid,
        'port': MODEL_PORT, 'model': model.name,
    }, indent=2), encoding='utf-8')


def build_arguments(model, context_size, gpu_layers, flash_attention, vision_file, speedup, missing_part):
    """What llama-server is started with."""
    arguments = [
        '-m', str(model),
        '-c', str(context_size),
        '--host', '127.0.0.1',
        '--port', str(MODEL_PORT),
        '--jinja',      # use the model's own chat template (needed for tools)
        '--no-webui',   # we have our own page
        '--metrics',    # numbers for a dashboard at /metrics (without it: error 501)
        # The prompt cache keeps old conversations in normal memory (default 8 GB). It
        # grows with every new conversation and is never given back. promptCacheMiB in limits.json.
        '--cache-ram', str(int(get_limit('promptCacheMiB'))),
        # llama-server fills the graphics card by itself, and leaves this much room (MiB)
        '--fit-target', str(int(get_limit('gpuRoomMiB'))),
    ]
    if re.fullmatch(r'\d+', str(gpu_layers if gpu_layers is not None else '').strip()):
        arguments += ['-ngl', str(gpu_layers).strip()]
    if flash_attention:
        arguments += ['-fa', 'on']
    if vision_file:
        arguments += ['--mmproj', str(vision_file)]
    if missing_part:
        arguments += ['--ple', str(missing_part)]
    # --spec-draft-n-max 1: the helper guesses only 1 word at a time (the default is 3).
    # When part of the model is in normal memory, checking many guesses is slow,
    # and for Chinese text most guesses are wrong. With 3 guesses Chinese answers
    # were 23% slower than with no speed-up; with 1 guess they are 6% faster.
    if speedup:
        arguments += ['-md', str(speedup), '--spec-type', speedup_type(speedup), '--spec-draft-n-max', '1']
    return arguments


def stop_model():
    """Stops the model this app started (never another one)."""
    global MODEL
    process = MODEL.process
    if process is None:
        return
    if process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait(timeout=10)
    # Remove the note about who started the model, if it is about ours
    note = read_owner_note()
    if note and note.get('pid') == process.pid:
        OWNER_FILE.unlink(missing_ok=True)
    MODEL = RunningModel()


# ---------- The files a model needs ----------

def check_model_path(path):
    """Only a .gguf file inside the models folder may be loaded. The page only offers
    models from there, so anything else is a mistake or a trick."""
    model = model_files.path_in_models_folder(path)
    if not model or model.suffix.lower() != '.gguf' or not model.is_file():
        raise UserError(f'Only a model file (.gguf) in the models folder can be loaded: {MODELS_DIR}', 400)
    return model


def find_vision_file(model):
    """Models that can see images come with an extra "mmproj" file in the same folder
    (the smallest, if several). None if there is none."""
    files = [file for file in model.parent.glob('*.gguf') if model_files.is_vision_file(file.name)]
    return min(files, key=lambda file: file.stat().st_size, default=None)


def find_missing_part(model):
    """Some models (Qwen4) come in two parts, where the second part is an n-gram table that
    serves every version and is stored once, under its own name. If a part is not next to the
    model, this finds the table, so llama-server can be told where it is (--ple).
    None: nothing is missing."""
    part = model_files.PART_PATTERN.search(model.name)
    if not part or len(model_files.all_parts(model)) >= int(part[2]):
        return None

    places = [model.parent, model.parent / 'ngram', model.parent / 'engram']
    folders = model.parent.relative_to(MODELS_DIR).parts
    if len(folders) >= 2:
        places.append(model_files.helper_folder_of(folders[0], folders[1]))
    tables = [file for place in places if place.is_dir() for file in place.glob('*.gguf')
              if model_files.helper_kind(file.name) == 'engram' and not model_files.is_extra_part(file.name)]
    if not tables:
        raise UserError(f'{model.name} is only a part of the model: the other part is missing. If the model\'s page in '
                        'Llama Explore lists an "ngram" or "engram" file under Helper files, download that.', 400)
    return max(tables, key=lambda file: file.stat().st_size)   # the biggest is the most exact


def check_speedup_path(path):
    """Refuses files that are not in a helper folder (models/<author>/helper/<model>)."""
    speedup = model_files.path_in_models_folder(path)
    if (not speedup or not model_files.is_in_helper_folder(speedup)
            or speedup.suffix.lower() != '.gguf' or not speedup.is_file()):
        raise UserError('The speed-up file must be a helper file in a helper folder: models/<author>/helper/<model>.', 400)
    speedup_type(speedup)   # refuses a name it does not know
    return speedup


def speedup_type(speedup):
    """The kind of speed-up helper, from its file name, as llama-server's --spec-type calls it."""
    for word, kind in (('dflash2', 'draft-dflash2'), ('dflash', 'draft-dflash'),
                       ('mtp', 'draft-mtp'), ('draft', 'draft-simple')):
        if word in speedup.name.lower():
            return kind
    raise UserError(f'{speedup.name} is not a speed-up helper file.', 400)


# ---------- One model on the computer ----------

def refuse_if_other_model():
    """Raises an error if a model that this app did not start is running. A model left
    behind by an app that is no longer open (it crashed, or was stopped by force)
    is stopped instead, so it does not block loading forever."""
    for other in find_other_models():
        if other['left_behind']:
            stop_left_behind(other['pid'])
            OWNER_FILE.unlink(missing_ok=True)
            continue
        if other['app']:
            raise UserError(f"{other['model']} is loaded in {other['app']}. This computer runs one model at a time: "
                            f"eject it in {other['app']} first.", 409)
        raise UserError(f"{other['model']} is running outside Llama Studio (llama-server, process {other['pid']}, "
                        f"port {other['port']}). This computer runs one model at a time: stop that one first.", 409)


def find_other_models():
    """The running llama-servers this app did not start: [{'pid', 'port', 'app', 'model',
    'left_behind'}]. "app" is None for one started by hand. Only looks: stops nothing, so a
    page may ask it often ("Llama Chat has a model: Load is not possible now")."""
    note = read_owner_note()
    others = []
    for server in model_files.find_llama_servers():
        if MODEL.is_running() and server['pid'] == MODEL.process.pid:
            continue   # ours: stop_model stops it
        is_noted = bool(note) and note.get('pid') == server['pid']
        others.append({
            'pid': server['pid'],
            'port': server['port'],
            'model': Path(server['model']).name if server['model'] else 'A model',
            'app': note.get('app') if is_noted else None,
            'left_behind': is_noted and not is_control_server(note.get('appPid')),
        })
    return others


def read_owner_note():
    try:
        note = json.loads(OWNER_FILE.read_text(encoding='utf-8'))
        return note if isinstance(note, dict) else None
    except (OSError, ValueError):
        return None


def is_control_server(process_id):
    """Is this process still one of our control servers? (Linux gives old numbers to new programs.)"""
    try:
        return 'server.py' in Path(f'/proc/{int(process_id)}/cmdline').read_text(errors='replace')
    except (OSError, TypeError, ValueError):
        return False


def stop_left_behind(process_id):
    """Stops a llama-server and waits until it has given back its memory."""
    for stop_signal, seconds in ((signal.SIGTERM, 5), (signal.SIGKILL, 10)):
        try:
            os.kill(process_id, stop_signal)
        except ProcessLookupError:
            return
        for _ in range(seconds * 10):
            if all(server['pid'] != process_id for server in model_files.find_llama_servers()):
                return
            time.sleep(0.1)


# ---------- Status ----------

def get_model_status():
    is_running = MODEL.is_running()
    # Ask llama-server if it has finished loading. Once it has, it stays ready,
    # so after that we don't need to ask again.
    if is_running and not MODEL.is_ready:
        MODEL.is_ready = answers_health()
    return {
        'running': is_running,
        'ready': is_running and MODEL.is_ready,
        'crashed': MODEL.process is not None and not is_running,
        'model': MODEL.name,
        'vision': MODEL.has_vision,
        'draft': MODEL.speedup,           # the speed-up helper file in use, or null
        'noEngine': find_engine() is None,   # llama.cpp not installed yet (new computer)
        # Another app's model, which blocks loading here: { app, model } or null
        'otherModel': None if is_running else describe_other_model(),
    }


def describe_other_model():
    for other in find_other_models():
        if not other['left_behind']:
            return {'app': other['app'] or 'another program', 'model': other['model']}
    return None


def answers_health():
    """True when llama-server answers "OK" on /health."""
    try:
        with urllib.request.urlopen(f'http://127.0.0.1:{MODEL_PORT}/health', timeout=0.6) as answer:
            return answer.status == 200
    except (OSError, urllib.error.URLError):
        return False


def get_log_tail():
    """The last lines of llama-server's log (shown when loading fails)."""
    try:
        lines = LOG_FILE.read_text(encoding='utf-8', errors='replace').split('\n')
    except OSError:
        return ''
    return '\n'.join(lines[-LOG_LINES_SHOWN:])
