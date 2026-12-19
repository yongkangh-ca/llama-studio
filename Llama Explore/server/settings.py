# =====================================================================
#  settings: the app's config/settings.json  (the same in every app)
#
#  The user's choices: Llama Chat keeps its Settings window and toggles there
#  ("page"); Llama Explore keeps llama.cpp's update state and choices; Llama
#  Code keeps the page's model, context length... ("page"). Not in Git.
# =====================================================================

import json
import os
import threading

from app_config import CONFIG_DIR

SETTINGS_FILE = CONFIG_DIR / 'settings.json'

_saving = threading.Lock()   # two requests must not change the file at the same time


def read_settings():
    """Everything in settings.json ({} if there is no file yet)."""
    try:
        settings = json.loads(SETTINGS_FILE.read_text(encoding='utf-8'))
        return settings if isinstance(settings, dict) else {}
    except (OSError, ValueError):
        return {}


def save_setting(name, value):
    """Changes one setting and keeps all the others."""
    with _saving:
        settings = read_settings()
        settings[name] = value
        write_file_safely(SETTINGS_FILE, json.dumps(settings, ensure_ascii=False, indent=2))


def write_file_safely(path, text):
    """Writes a temporary file first, then swaps it in, so a crash never leaves half a file."""
    temporary = path.with_name(path.name + '.tmp')
    temporary.write_text(text, encoding='utf-8', newline='')
    os.replace(temporary, path)


def page_settings(request):
    """The address /api/pagesettings: the page's choices. With a body: save them first."""
    if request.body:
        save_setting('page', request.body)
    return {'settings': read_settings().get('page') or {}}
