# =====================================================================
#  Puts an app into the desktop's menu, with its icon: then it starts like
#  any other program, and can be pinned to the panel. Run it again after
#  moving the Llama Studio folder.
#
#  Run:  python3 tools/make_shortcut.py                 all three apps
#        python3 tools/make_shortcut.py Chat            only Llama Chat
#        python3 tools/make_shortcut.py --desktop       icons on the desktop instead
#        python3 tools/make_shortcut.py --remove        takes them out again (also with --desktop)
#  Changes: ~/.local/share/applications/<windowId>.desktop
#           with --desktop: <your desktop folder>/<windowId>.desktop
# =====================================================================

import argparse
import json
import os
import subprocess
from pathlib import Path

STUDIO_DIR = Path(__file__).resolve().parent.parent
DATA_HOME = Path(os.environ.get('XDG_DATA_HOME') or Path.home() / '.local' / 'share')
MENU_DIR = DATA_HOME / 'applications'

DESCRIPTIONS = {
    'Chat': 'Talk to a model on this computer',
    'Explore': 'Find and download models, update llama.cpp',
    'Code': 'Run a model for coding agents',
}


def desktop_folder():
    """The folder of the desktop. Its name depends on the computer's language, so ask."""
    answer = subprocess.run(['xdg-user-dir', 'DESKTOP'], capture_output=True, text=True, check=True)
    return Path(answer.stdout.strip())


def quoted(path):
    r"""A path as a menu file wants it: in quotes, with \ before special characters."""
    text = str(path)
    for character in '\\"`$':
        text = text.replace(character, '\\' + character)
    return '"' + text.replace('\\', '\\\\').replace('%', '%%') + '"'


def menu_entry(name, folder, app):
    return '\n'.join([
        '[Desktop Entry]',
        'Type=Application',
        f'Name={app["title"]}',
        f'Comment={DESCRIPTIONS[name]}',
        f'Exec={quoted(folder / "start.sh")}',
        f'Icon={folder / app["icon"]}',
        'Terminal=false',
        'Categories=Utility;',
        # The window says this name, so the panel shows this entry's icon for it
        f'StartupWMClass={app["windowId"]}',
        '',
    ])


parser = argparse.ArgumentParser(description="Puts the apps into the desktop's menu.")
parser.add_argument('app', nargs='?', choices=list(DESCRIPTIONS))
parser.add_argument('--desktop', action='store_true', help='icons on the desktop, not in the menu')
parser.add_argument('--remove', action='store_true', help='take them out again')
choices = parser.parse_args()
target_folder = desktop_folder() if choices.desktop else MENU_DIR

for name in [choices.app] if choices.app else DESCRIPTIONS:
    folder = STUDIO_DIR / f'Llama {name}'
    app = json.loads((folder / 'config' / 'app.json').read_text())
    file = target_folder / f'{app["windowId"]}.desktop'
    if choices.remove:
        file.unlink(missing_ok=True)
        print(f'Removed {file}')
    else:
        target_folder.mkdir(parents=True, exist_ok=True)
        file.write_text(menu_entry(name, folder, app))
        file.chmod(0o755)   # the desktop only starts a shortcut that may be run as a program
        print(f'Made {file}')
