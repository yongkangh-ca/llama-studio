# =====================================================================
#  file_names: making names safe for files and folders, moving things to
#  the trash, and opening a folder in the file manager  (Llama Chat)
# =====================================================================

import re
import subprocess

# Linux counts a file name in bytes (at most 255), and one Chinese character takes 3.
# This leaves room for endings such as " (12).json.tmp".
MAX_NAME_BYTES = 200


def make_safe_name(name, max_characters, ending=''):
    r"""Makes a title safe to use as a file name, e.g. 'What is 1/2?' -> 'What is 1-2-'.
    No \ / : * ? " < > | (Windows refuses some of them, and files move between computers), and
    no dots or spaces at the end. 'ending' (e.g. ".pdf") is added and never cut off."""
    safe = re.sub(r'[\\/:*?"<>|\x00-\x1f]', '-', str(name))
    safe = re.sub(r'\s+', ' ', safe).strip().rstrip('. ')
    safe = safe[:max_characters]
    room = MAX_NAME_BYTES - len(ending.encode('utf-8'))
    # Cutting in the middle of a character leaves half of it: "ignore" drops that half
    safe = safe.encode('utf-8')[:room].decode('utf-8', 'ignore').strip()
    return safe + ending if safe else ''


def move_to_trash(path):
    """So a mistake can still be undone. "gio" is part of the desktop on Linux Mint and Ubuntu."""
    result = subprocess.run(['gio', 'trash', str(path)], capture_output=True, text=True, timeout=60)
    if result.returncode != 0:
        raise OSError(f'Could not move it to the trash: {result.stderr.strip()}')


def open_folder(path):
    """Shows a folder in the file manager."""
    subprocess.Popen(['xdg-open', str(path)], start_new_session=True,
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
