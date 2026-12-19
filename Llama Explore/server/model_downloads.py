# =====================================================================
#  model_downloads: downloading models, and deleting them
#
#  Each download runs in its own background program (jobs/download_model.py,
#  which uses curl), so the app keeps working while it downloads.
#  Downloads are remembered in data/downloads, and continue where they
#  stopped if they are paused, interrupted, or the app is closed.
#  Finding models is in hugging_face.py.
# =====================================================================

import os
import re
import shutil
import time
from datetime import datetime
from pathlib import Path, PurePosixPath
from urllib.parse import quote

import background_job
import model_files
from app_config import DATA_DIR, MODELS_DIR
from http_server import UserError
from hugging_face import (GB, HUB_SITE, check_repo_name, free_disk_bytes, helper_folder, list_hub_files,
                          model_folder, pick_vision_file)

DOWNLOADS_DIR = DATA_DIR / 'downloads'
DOWNLOADS_DIR.mkdir(parents=True, exist_ok=True)

SPEED_MEASURE_SECONDS = 0.5   # measure the speed over at least this long

_running = {}    # download id -> its background program
_progress = {}   # download id -> last measured bytes, time and speed


# ---------- Downloading ----------

def start_download(repo, version_name, paths):
    """Starts downloading one version of a model (all its parts, plus the vision file if there is
    one), or one helper file (into the author's helper folder, without the vision file)."""
    check_repo_name(repo)
    for path in paths:
        if not path.lower().endswith('.gguf') or re.search(r'\.\.|^/|:|\\', path):
            raise UserError(f'Not a model file: {path}')
    helper_count = sum(1 for path in paths if model_files.is_helper_file(path))
    if helper_count not in (0, len(paths)):
        raise UserError('A model and a helper file cannot be downloaded together.')

    # Ask Hugging Face for the real sizes (never trust sizes sent by the page)
    all_files = list_hub_files(repo)
    wanted = [file for file in all_files if file['path'] in paths]
    if not paths or len(wanted) != len(set(paths)):
        raise UserError('Some files of this version were not found on Hugging Face.')

    folder = helper_folder(repo) if helper_count else model_folder(repo)
    if not helper_count:
        vision_file = pick_vision_file(all_files)
        has_vision_file = folder.is_dir() and any(model_files.is_vision_file(file.name) for file in folder.glob('*.gguf'))
        if vision_file and not has_vision_file:
            wanted.append(vision_file)

    for other in list_downloads():
        if (other['repo'], other['version']) == (repo, version_name) and other['state'] != 'done':
            raise UserError('This version is already in the download list.')

    total, free = sum(file['size'] for file in wanted), free_disk_bytes(MODELS_DIR)
    if total > free:
        raise UserError(f'Not enough room on the drive: needs {total / GB:.1f} GB, {free / GB:.1f} GB free.')

    download_id = datetime.now().strftime('%Y%m%d-%H%M%S-%f')[:-3]
    background_job.write_job(job_file_of(download_id), {
        'id': download_id, 'repo': repo, 'version': version_name, 'folder': str(folder),
        'files': [{
            'url': f'{HUB_SITE}/{repo}/resolve/main/{quote(file["path"])}',   # e.g. spaces become %20
            'path': str(folder / PurePosixPath(file['path']).name),
            'size': file['size'],
        } for file in wanted],
    })
    resume_download(download_id)


def resume_download(download_id):
    """Starts (or continues) a download in its own background program."""
    job_file = job_file_of(download_id)
    if background_job.is_running(_running.get(download_id)):
        return
    if not job_file.exists():
        raise UserError('This download is not in the list any more.')
    background_job.write_state(job_file, 'downloading')
    _running[download_id] = background_job.start_job('download_model.py', job_file)


def pause_download(download_id):
    """Stops a download; what was downloaded so far is kept, so it can continue later."""
    job_file = job_file_of(download_id)
    background_job.stop_job(_running.pop(download_id, None))
    if background_job.read_state(job_file)['state'] == 'downloading':
        background_job.write_state(job_file, 'paused')


def cancel_download(download_id):
    """Stops a download and deletes its files (unfinished ones, and the parts of an unfinished version)."""
    pause_download(download_id)
    job_file = job_file_of(download_id)
    if background_job.read_state(job_file)['state'] != 'done':
        job = background_job.read_job(job_file)
        for file in job['files']:
            Path(file['path'] + '.part').unlink(missing_ok=True)
            Path(file['path']).unlink(missing_ok=True)
        remove_empty_folders(Path(job['folder']))
    forget_download(download_id)


def forget_download(download_id):
    """Takes a finished or failed download off the list (the model files stay)."""
    job_file = job_file_of(download_id)
    background_job.state_file_of(job_file).unlink(missing_ok=True)
    job_file.unlink(missing_ok=True)
    _progress.pop(download_id, None)


def pause_all_downloads():
    """When the app closes: pause every download (they continue next time)."""
    for download_id in list(_running):
        pause_download(download_id)


def list_downloads():
    """Every download with its progress and speed."""
    downloads = []
    for job_file in sorted(DOWNLOADS_DIR.glob('*.json')):
        if not re.fullmatch(r'[\d-]+\.json', job_file.name):
            continue   # a state file
        download_id = job_file.stem
        job = background_job.read_job(job_file)
        state = background_job.read_state(job_file)
        is_running = background_job.is_running(_running.get(download_id))
        status = state['state']
        if status == 'downloading' and not is_running:
            # It may have finished between the two looks: read the state once more
            state = background_job.read_state(job_file)
            status = 'paused' if state['state'] == 'downloading' else state['state']

        # A finished download whose model was deleted since (in the app or by hand):
        # take it off the list. The vision file (mmproj) alone does not count as the model.
        if status == 'done' and not any(Path(file['path']).exists() for file in job['files']
                                        if not model_files.is_vision_file(file['path'])):
            forget_download(download_id)
            continue

        done, total = background_job.count_bytes(job['files'])
        downloads.append({'id': download_id, 'repo': job['repo'], 'version': job['version'], 'state': status,
                          'message': state['message'], 'done': done, 'total': total,
                          'speed': _measure_speed(download_id, done) if is_running else 0})
    return downloads


def _measure_speed(download_id, done):
    """Bytes per second since the last check."""
    now = time.monotonic()
    last = _progress.get(download_id)
    if last and now - last['time'] <= SPEED_MEASURE_SECONDS:
        return last['speed']
    speed = max(0, (done - last['bytes']) / (now - last['time'])) if last else 0
    _progress[download_id] = {'bytes': done, 'time': now, 'speed': speed}
    return speed


def job_file_of(download_id):
    if not re.fullmatch(r'[\d-]+', str(download_id)):
        raise UserError(f'Not a download: {download_id}')
    return DOWNLOADS_DIR / f'{download_id}.json'


# ---------- Deleting ----------

def delete_model(path):
    """Deletes a model for good: all its parts. If no other model is left in its folder
    (only the vision file and small extras), the whole folder goes."""
    model = model_files.path_in_models_folder(path)
    if not model or model.suffix.lower() != '.gguf':
        raise UserError('Only models inside the models folder can be deleted.')
    if not model.is_file():
        raise UserError('This model is not there any more.')
    for server in model_files.find_llama_servers():
        if server['model'] and os.path.realpath(server['model']) == os.path.realpath(model):
            raise UserError('This model is loaded now. Eject it in Llama Chat or Llama Code first.')

    for part in model_files.all_parts(model):
        part.unlink()
    folder = model.parent
    # <models>/<author>/<model> or deeper: never the folder of a whole author
    while len(folder.relative_to(MODELS_DIR).parts) >= 2 and not folder.is_symlink() and not has_models(folder):
        shutil.rmtree(folder)
        folder = folder.parent
    remove_empty_folders(folder)


def has_models(folder):
    """Is anything left here that is more than a vision file? Also an n-gram table counts (it is
    big, and serves every version of a model), and an unfinished download."""
    files = [*folder.rglob('*.gguf'), *folder.rglob('*.part')]
    return any(not model_files.is_vision_file(file.name) for file in files)


def remove_empty_folders(folder):
    """Removes a folder if it is empty, then the folder around it, up to the models folder."""
    while folder != MODELS_DIR and folder.is_relative_to(MODELS_DIR):
        if folder.is_dir() and not folder.is_symlink():
            if any(folder.iterdir()):
                return
            folder.rmdir()
        folder = folder.parent
