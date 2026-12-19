# =====================================================================
#  projects: a folder of files that a group of chats shares
#
#    Llama Chat/Projects/<project name>/    the project's files (not in Git)
#
#  A chat belongs to a project when its chat file says "project": "<name>"
#  (data/chats, chats.py). The model may read only the files of the chat's
#  own project (project_files.py). Files get into a project folder in two ways:
#  the user adds them to a message in a project chat (save_project_file), or
#  puts them there in the file manager. The model never writes here.
# =====================================================================

import base64
from pathlib import PurePath

from app_config import APP_DIR
from file_names import make_safe_name, move_to_trash
from http_server import UserError

PROJECTS_DIR = APP_DIR / 'Projects'
PROJECTS_DIR.mkdir(exist_ok=True)

MB = 1024 ** 2
MAX_UPLOAD_BYTES = 30 * MB   # the same as the biggest file the model may read (project_files.py)
MAX_PROJECT_NAME_CHARACTERS = 60
MAX_FILE_NAME_CHARACTERS = 120


def project_path(name):
    """The full path of a project's folder. An error if there is no such project."""
    name = str(name or '')
    if not name or make_safe_name(name, MAX_PROJECT_NAME_CHARACTERS) != name:
        raise UserError(f'Not a project name: {name}')
    path = PROJECTS_DIR / name
    if not path.is_dir():
        raise UserError(f'There is no project named "{name}" (Llama Chat/Projects).')
    return path


def list_projects():
    """Every project: its name, folder and how many files it has (also in the folders inside)."""
    folders = sorted((path for path in PROJECTS_DIR.iterdir() if path.is_dir()), key=lambda path: path.name.lower())
    return [{'name': folder.name, 'folder': str(folder),
             'files': sum(1 for path in folder.rglob('*') if path.is_file())} for folder in folders]


def create_project(name):
    """Makes a project folder and returns the name it got (made safe for a folder)."""
    safe_name = make_safe_name(name or '', MAX_PROJECT_NAME_CHARACTERS)
    if not safe_name:
        raise UserError('Please give the project a name.')
    path = PROJECTS_DIR / safe_name
    if path.exists():
        raise UserError(f'A project named "{safe_name}" already exists.')
    path.mkdir()
    return safe_name


def delete_project(name):
    """Moves a project's folder, with its files, to the trash (its chats are removed by the page)."""
    move_to_trash(project_path(name))


def save_project_file(project, file_name, content_as_base64):
    """Saves a file the user added to a message into the project folder, and returns its name there.
    A file with the same name is never replaced: the new one becomes "name (2).pdf"."""
    folder = project_path(project)
    content = base64.b64decode(content_as_base64 or '')
    if len(content) > MAX_UPLOAD_BYTES:
        raise UserError(f'Too big for a project: {file_name} is {round(len(content) / MB)} MB (at most 30 MB).')

    # Only the last part of a path: "../../x.txt" (or "..\..\x.txt") becomes "x.txt"
    plain_name = PurePath(str(file_name or '').replace('\\', '/')).name
    ending = make_safe_name(PurePath(plain_name).suffix, 20)
    stem = make_safe_name(PurePath(plain_name).stem, MAX_FILE_NAME_CHARACTERS) or 'file'

    name = stem + ending
    number = 2
    while (folder / name).exists():
        name = f'{stem} ({number}){ending}'
        number += 1
    (folder / name).write_bytes(content)
    return name
