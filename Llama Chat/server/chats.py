# =====================================================================
#  chats: one file per chat in data/chats
#
#    data/chats/<date> <title>.json
#
#  To delete a chat by hand, delete its file while Llama Chat is closed.
# =====================================================================

import re

from app_config import DATA_DIR
from file_names import make_safe_name, move_to_trash
from http_server import UserError
from settings import write_file_safely

CHATS_DIR = DATA_DIR / 'chats'
CHATS_DIR.mkdir(parents=True, exist_ok=True)

MAX_TITLE_CHARACTERS = 80


def chat_path(file_name):
    """Turns a file name sent by the page into a full path inside data/chats.
    Anything else (other folders, other file types) is refused."""
    file_name = str(file_name or '')
    is_plain_name = file_name.endswith('.json') and '/' not in file_name and '\0' not in file_name
    if not is_plain_name:
        raise UserError(f'Not a chat file name: {file_name}')
    return CHATS_DIR / file_name


def list_chat_files():
    return sorted(file.name for file in CHATS_DIR.glob('*.json') if file.is_file())


def read_chat(file_name):
    return chat_path(file_name).read_text(encoding='utf-8')


def save_chat(name, old_file, chat_text):
    """Writes a chat to its file and returns the file name.
      name       the name the chat should have now, e.g. "2026-12-11 Trip ideas"
      old_file   the file the chat was saved in before (empty for a new chat)
    When the title changed, the file is renamed to match."""
    base = make_safe_name(name, MAX_TITLE_CHARACTERS) or 'Chat'
    old_base = chat_path(old_file).stem if old_file else ''

    # Keep the old file when its name still fits (also "Title (2)" for "Title")
    name_still_fits = old_base == base or re.fullmatch(re.escape(base) + r' \(\d+\)', old_base)
    file_name = old_file if name_still_fits else free_chat_name(base)

    write_file_safely(CHATS_DIR / file_name, chat_text)
    if old_file and file_name != old_file:
        # The chat is safe in its new file, so the old one is not needed in the trash
        chat_path(old_file).unlink(missing_ok=True)
    return file_name


def free_chat_name(base):
    """A name no other chat uses: "Title", "Title (2)", "Title (3)" ..."""
    file_name = f'{base}.json'
    number = 2
    while (CHATS_DIR / file_name).exists():
        file_name = f'{base} ({number}).json'
        number += 1
    return file_name


def delete_chat(file_name):
    path = chat_path(file_name)
    if path.exists():
        move_to_trash(path)
