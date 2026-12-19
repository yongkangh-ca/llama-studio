# =====================================================================
#  Prints the project's folders and files as a tree, with the first line of
#  each file's header comment next to it: a quick map for a person or an AI
#  helper new to the project. Big or private folders are left out.
#
#  Run:  python3 tools/project_map.py                    all of it
#        python3 tools/project_map.py "Llama Chat"       one folder
#        python3 tools/project_map.py --no-notes         only the names
# =====================================================================

import argparse
import re
from pathlib import Path

STUDIO_DIR = Path(__file__).resolve().parent.parent
SKIPPED_FOLDERS = {'.git', 'models', 'bin', 'data', 'logs', 'Projects', 'vendor', 'webview-data', '__pycache__'}
COMMENTED_TYPES = {'.py', '.js', '.css', '.html', '.sh', '.md'}
NOTE_WIDTH = 70   # longer header lines are cut
LINES_READ = 8    # a header starts within the first lines


def header_note(file):
    """The first line of a file's header comment, without the comment marks."""
    if file.suffix not in COMMENTED_TYPES:
        return ''
    for line in file.read_text(encoding='utf-8', errors='replace').splitlines()[:LINES_READ]:
        text = re.sub(r'^\s*(#+|//|/\*|<!--|\*)\s?', '', line)
        text = re.sub(r'\s*(-->|\*/)\s*$', '', text).strip()
        # Not a note: an empty line, a line of "=" signs, "#!/bin/bash", "<!DOCTYPE html>"
        if not text.strip('=-#*') or text.startswith(('!/', '<', '---', 'name:')):
            continue
        return text if len(text) <= NOTE_WIDTH else text[:NOTE_WIDTH - 1] + '...'
    return ''


def show_folder(folder, indent, with_notes):
    for item in sorted(folder.iterdir(), key=lambda item: (not item.is_dir(), item.name.lower())):
        if item.is_dir():
            if item.name not in SKIPPED_FOLDERS:
                print(f'{indent}{item.name}/')
                show_folder(item, indent + '    ', with_notes)
            continue
        note = header_note(item) if with_notes else ''
        print(f'{indent + item.name:<44}  {note}'.rstrip())


parser = argparse.ArgumentParser(description='Prints the folders and files as a tree.')
parser.add_argument('folder', nargs='?', default='', help='a folder inside Llama Studio')
parser.add_argument('--no-notes', action='store_true', help='only the names')
choices = parser.parse_args()

start = STUDIO_DIR / choices.folder
print(f'{start.name}/   (left out: {", ".join(sorted(SKIPPED_FOLDERS))})')
show_folder(start, '    ', not choices.no_notes)
