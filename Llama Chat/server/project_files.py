# =====================================================================
#  project_files: lets the model look into a project's folder and read its files
#
#  Only inside the folder of the chat's own project (Llama Chat/Projects/<name>,
#  see projects.py), and only reading: nothing here can change, move or delete
#  a file. Every path is checked here, whatever the page or the model asks for.
#  The page says which project the chat belongs to; the model can't choose it.
# =====================================================================

import os.path
from datetime import datetime
from pathlib import Path

from http_server import FileBytes, UserError
from projects import MB, project_path

MAX_READ_BYTES = 30 * MB   # bigger files are refused
MAX_LISTED = 300           # at most this many items are listed per folder

# File types sent as pictures, so the page knows what they are
PICTURE_TYPES = {
    '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg',
    '.gif': 'image/gif', '.webp': 'image/webp', '.bmp': 'image/bmp',
}


def readable_path(path, project):
    """Checks that a path is inside the project's folder and returns its full form.
    A path that does not start with "/" (e.g. "notes/week 1.pdf") is taken from the project
    folder. If it is not allowed: an error with a message the model can understand."""
    folder = project_path(project)
    if folder.is_symlink():
        raise UserError(f'Not allowed: the project folder {folder} is a link to another place.')

    path = str(path or '').strip().strip('"')
    if '\0' in path:
        raise UserError('Not allowed: this is not a path.')
    full_path = Path(os.path.normpath(folder / path))   # also resolves tricks like "folder/../../etc"
    if not full_path.is_relative_to(folder):
        raise UserError(f'Not allowed: {full_path} is outside the project folder ({folder}).')

    # A link inside the project folder could point anywhere on the computer,
    # so links are not followed
    step = full_path
    while step != folder:
        if step.is_symlink():
            raise UserError(f'Not allowed: {step} is a link to another place.')
        step = step.parent
    return full_path


def list_folder(path, project):
    """What is inside a folder of the project. Without a path: the project folder itself."""
    folder = readable_path(path, project)
    if not folder.is_dir():
        raise UserError(f'Not a folder (or it does not exist): {folder}')

    # Folders first, then files, by name. Hidden items (their name starts with a dot) are left out.
    items = sorted((item for item in folder.iterdir() if not item.name.startswith('.')),
                   key=lambda item: (not item.is_dir(), item.name.lower()))
    entries = []
    for item in items[:MAX_LISTED]:
        if item.is_dir():
            entries.append({'name': item.name, 'folder': True})
        else:
            details = item.lstat()
            modified = datetime.fromtimestamp(details.st_mtime).strftime('%Y-%m-%d %H:%M')
            entries.append({'name': item.name, 'folder': False, 'size': details.st_size, 'modified': modified})
    return {'folder': str(folder), 'entries': entries, 'more': len(items) > MAX_LISTED}


def read_file(path, project):
    """A file's bytes and type, for the page to read (it turns PDF and Word into text)."""
    file = readable_path(path, project)
    if not file.is_file():
        raise UserError(f'Not a file (or it does not exist): {file}')
    size_in_bytes = file.stat().st_size
    if size_in_bytes > MAX_READ_BYTES:
        raise UserError(f'Too big to read: {file} is {round(size_in_bytes / MB)} MB.')
    return FileBytes(file.read_bytes(), PICTURE_TYPES.get(file.suffix.lower(), 'application/octet-stream'))
