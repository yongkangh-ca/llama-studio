# =====================================================================
#  app_config: who this app is, and where its folders are
#  (the same in every app: a copy)
#
#  Reads the app's config folder:
#    config/app.json      title, icon, ports, folders ("paths"), start page...
#    config/limits.json   numbers that tune how the app works (get_limit)
#  The user's choices (config/settings.json) are in settings.py.
# =====================================================================

import json
import os.path
from pathlib import Path

APP_DIR = Path(__file__).resolve().parent.parent   # e.g. .../llama-studio/Llama Chat
STUDIO_DIR = APP_DIR.parent                        # .../llama-studio
CONFIG_DIR = APP_DIR / 'config'
WEB_DIR = APP_DIR / 'web'                          # the pages

APP = json.loads((CONFIG_DIR / 'app.json').read_text(encoding='utf-8'))


def _app_path(name):
    """A folder from app.json "paths" (written relative to the app's folder) as a full path."""
    relative = APP['paths'].get(name)
    if not relative:
        raise ValueError(f'config/app.json has no "paths": "{name}".')
    # normpath only tidies up "..": a "models" folder that is a link keeps its own name
    return Path(os.path.normpath(APP_DIR / relative))


MODELS_DIR = _app_path('models')   # the models (.gguf), used by every app
ENGINE_DIR = _app_path('engine')   # llama.cpp builds, e.g. bin/llama-b13517-bin-ubuntu-cuda-13.5-x64
DATA_DIR = _app_path('data')       # this app's logs, chats, downloads, work in progress
DATA_DIR.mkdir(parents=True, exist_ok=True)
ENGINE_DIR.mkdir(parents=True, exist_ok=True)

CONTROL_PORT = int(APP['port'])          # this app's control server listens here
MODEL_PORT = int(APP.get('modelPort') or 0)   # llama-server listens here (0: this app runs no model)

# How the app introduces itself to Hugging Face, GitHub and Wikipedia: honestly
HONEST_AGENT = 'LlamaStudio/1.0 (local desktop chat app; personal use)'

LIMITS = json.loads((CONFIG_DIR / 'limits.json').read_text(encoding='utf-8'))


def get_limit(name):
    """A number from config/limits.json. A name that is not there is an error: a typo must not pass unseen."""
    if name not in LIMITS:
        raise KeyError(f'config/limits.json has no "{name}".')
    return LIMITS[name]
