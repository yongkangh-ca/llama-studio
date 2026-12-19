# =====================================================================
#  engine_updates: installing and updating llama.cpp, for Llama Explore's
#  llama.cpp tab
#
#  Which build is installed and used is in engine.py.
#
#  Updating: llama.cpp publishes new builds on GitHub, often several a day.
#  We look for the newest build of the same kind, download it in the
#  background (jobs/update_engine.py), check that it works, and put it next to the
#  old one. It is used from the next time a model is loaded. The build
#  before it is kept (to go back, delete the newest folder); older ones
#  are deleted.
#
#  First install: on a new computer there is no build yet. Then the kind is
#  chosen from the graphics card (choose_first_kind) and installed the same
#  way, from the llama.cpp tab in Llama Explore. Until then Llama Chat runs,
#  but cannot load models.
#
#  Llama Explore asks "/api/engine/due" when it starts and every hour after
#  that (update_when_due): GitHub is asked at most once a day.
# =====================================================================

import json
import os
import platform
import re
import shutil
import subprocess
import urllib.request
from datetime import datetime, timedelta
from pathlib import Path

import background_job
from app_config import DATA_DIR, ENGINE_DIR, HONEST_AGENT
from engine import find_engine, list_engines
from http_server import UserError
from hugging_face import GB, free_disk_bytes
from model_files import find_llama_servers
from settings import read_settings, save_setting

RELEASES_ADDRESS = 'https://api.github.com/repos/ggml-org/llama.cpp/releases?per_page=30'
WORK_DIR = DATA_DIR / 'engine'            # downloads in progress
JOB_FILE = WORK_DIR / 'update.json'
BUILDS_KEPT = 2
ROOM_FACTOR = 3.5                         # the downloads plus the unpacked files need this many times the download size
TIME_BETWEEN_LOOKS = timedelta(hours=24)
WORK_DIR.mkdir(parents=True, exist_ok=True)


class UpdateState:
    process = None   # jobs/update_engine.py, while it runs
    error = ''       # why the last check failed


# ---------- The installed builds ----------

def choose_first_kind():
    """The kind to install on a computer that has no build yet: (pattern, newest CUDA version allowed).
      NVIDIA card   the newest CUDA version its driver supports (fastest)
      AMD or Arc    Vulkan
      otherwise     the processor-only build (built-in Intel graphics are rarely
                    faster than the processor)"""
    processor = 'arm64' if platform.machine() in ('aarch64', 'arm64') else 'x64'
    try:
        # The first lines say e.g. "CUDA Version: 12.4" (newer drivers: "CUDA UMD Version: 13.5")
        header = subprocess.run(['nvidia-smi'], capture_output=True, text=True, timeout=10).stdout
        cuda = re.search(r'CUDA (?:UMD )?Version:\s*(\d+\.\d+)', header)
        if cuda:
            return rf'ubuntu-cuda-[\d.]+-{processor}', version_number(cuda[1])
    except (OSError, subprocess.SubprocessError):
        pass   # no NVIDIA card
    if has_amd_or_arc_card():
        return f'ubuntu-vulkan-{processor}', None
    return f'ubuntu-{processor}', None


def has_amd_or_arc_card():
    """Linux has a folder for each graphics card, with the maker's number in the file "vendor"."""
    for vendor_file in Path('/sys/class/drm').glob('card*/device/vendor'):
        maker = vendor_file.read_text().strip()
        # Intel graphics inside the processor sit at 0000:00:...; an Arc card sits elsewhere
        is_built_in = vendor_file.parent.resolve().name.startswith('0000:00:')
        if maker == '0x1002' or (maker == '0x8086' and not is_built_in):
            return True
    return False


def remove_old_engines():
    """Keeps the newest two builds and deletes the others (never one a model is running from)."""
    in_use = {os.path.realpath(server['engine_folder']) for server in find_llama_servers()}
    for old in list_engines()[BUILDS_KEPT:]:
        folder = old['folder']
        if os.path.realpath(folder) in in_use:
            continue
        if folder.is_symlink():
            folder.unlink()   # only the link: the folder it points to is not ours
        else:
            shutil.rmtree(folder, ignore_errors=True)


# ---------- Is there a newer build? ----------

def find_update():
    """Asks GitHub for the newest build of the same kind (or, with none installed,
    of the kind that suits this computer) and remembers it in settings.json."""
    current = find_engine()
    UpdateState.error = ''
    try:
        request = urllib.request.Request(RELEASES_ADDRESS, headers={
            'User-Agent': HONEST_AGENT, 'Accept': 'application/vnd.github+json'})
        with urllib.request.urlopen(request, timeout=30) as answer:
            releases = json.load(answer)
        if current:
            # "ubuntu-cuda-13.5-x64" -> any version number: ubuntu-cuda-[\d.]+-x64
            same_kind = re.sub(r'\d+(\\\.\d+)+', lambda _: r'[\d.]+', re.escape(current['kind']))
            latest = pick_build(releases, same_kind, exact_kind=current['kind'])
        else:
            pattern, newest_cuda = choose_first_kind()
            latest = pick_build(releases, pattern, newest_cuda=newest_cuda)
            if not latest and newest_cuda:
                # An NVIDIA driver too old for every CUDA build: Vulkan runs on it too
                latest = pick_build(releases, pattern.replace(r'cuda-[\d.]+', 'vulkan'))
        save_setting('engine', {'latest': latest, 'checkedAt': datetime.now().astimezone().isoformat()})
    except (OSError, ValueError, KeyError, TypeError) as error:
        UpdateState.error = f'Could not ask GitHub: {error}'
    return get_status()


# ---------- Looking by itself ----------

def get_options():
    """The two choices in the llama.cpp tab, from config/settings.json ("engineOptions")."""
    saved = read_settings().get('engineOptions') or {}
    return {'autoCheck': bool(saved.get('autoCheck', True)), 'autoInstall': bool(saved.get('autoInstall', False))}


def save_options(choices):
    options = get_options()
    for name in options:
        if choices.get(name) is not None:
            options[name] = bool(choices[name])
    save_setting('engineOptions', options)
    return get_status()


def update_when_due():
    """Asks GitHub if the last look was more than a day ago (always, when nothing is
    installed yet), and starts installing when "install by itself" is on."""
    options = get_options()
    status = get_status()
    if not status['current']:
        if not status['update'] and not status['latest']:
            status = find_update()
    elif options['autoCheck'] and is_look_due(status['checkedAt']):
        status = find_update()

    # A new version not started yet, or one stopped halfway (e.g. the apps were closed)
    update = status['update']
    is_waiting = status['newer'] and not update
    is_stopped = bool(update) and update['state'] == 'paused'
    if status['current'] and options['autoInstall'] and (is_waiting or is_stopped):
        try:
            start_update()
        except UserError as error:
            UpdateState.error = str(error)
        status = get_status()
    return status


def is_look_due(checked_at):
    try:
        return datetime.now().astimezone() - datetime.fromisoformat(checked_at) > TIME_BETWEEN_LOOKS
    except (TypeError, ValueError):
        return True   # never looked


# ---------- Choosing a build ----------

def version_number(text):
    """"ubuntu-cuda-13.5-x64" or "13.5" -> (13, 5); no version number -> (0,). Such lists compare rightly."""
    found = re.search(r'\d+(?:\.\d+)+', text)
    return tuple(int(number) for number in found[0].split('.')) if found else (0,)


def pick_build(releases, pattern, exact_kind=None, newest_cuda=None):
    """The newest build whose kind matches the pattern. If llama.cpp has moved on to a newer
    CUDA version (cuda-13.5 -> cuda-13.6), that counts as the same kind too:
    update_engine.py checks that the graphics card still works with it before using it.
      exact_kind   prefer exactly this kind when the build has it
      newest_cuda  no CUDA version above this (what the graphics driver supports)"""
    numbered = [release for release in releases if re.fullmatch(r'b\d+', release['tag_name'])]
    for release in sorted(numbered, key=lambda release: int(release['tag_name'][1:]), reverse=True):
        build = int(release['tag_name'][1:])
        files = {file['name']: file for file in release['assets']}
        kinds = []
        for name in files:
            kind = re.fullmatch(rf'llama-b{build}-bin-(.+)\.tar\.gz', name)
            if kind and re.fullmatch(pattern, kind[1]) and (not newest_cuda or version_number(kind[1]) <= newest_cuda):
                kinds.append(kind[1])
        if not kinds:
            continue
        kind = exact_kind if exact_kind in kinds else max(kinds, key=version_number)
        # Builds for NVIDIA cards need NVIDIA's CUDA files, which come in a separate download
        runtime = files.get(f'cudart-llama-b{build}-bin-{kind}.tar.gz')
        return {
            'build': build,
            'kind': kind,
            'page': release['html_url'],
            'published': release['published_at'],
            'archive': describe_file(files[f'llama-b{build}-bin-{kind}.tar.gz']),
            'runtime': describe_file(runtime) if runtime else None,
        }
    return None


def describe_file(file):
    return {
        'name': file['name'],
        'url': file['browser_download_url'],
        'size': file['size'],
        'sha256': str(file.get('digest') or '').removeprefix('sha256:'),   # GitHub's checksum, to check the download
    }


def get_status():
    """Everything the llama.cpp tab in Llama Explore shows.
    current = None: none installed yet; "newer" is then true once GitHub was asked."""
    current = find_engine()
    saved = read_settings().get('engine') or {}
    latest = saved.get('latest')
    servers = find_llama_servers()   # the model Llama Chat or Llama Code runs now, if any
    build_in_use = re.match(r'llama-b(\d+)', servers[0]['engine_folder'].name) if servers else None
    shown_latest = None
    if latest:
        needs_runtime = latest['runtime'] and not (current and latest['kind'] == current['kind'])
        shown_latest = {name: latest[name] for name in ('build', 'kind', 'page', 'published')}
        shown_latest['size'] = latest['archive']['size'] + (latest['runtime']['size'] if needs_runtime else 0)
    return {
        'current': {'build': current['build'], 'kind': current['kind']} if current else None,
        'latest': shown_latest,
        'newer': bool(latest) and (not current or latest['build'] > current['build']),
        'checkedAt': saved.get('checkedAt'),
        'error': UpdateState.error,
        'modelUses': int(build_in_use[1]) if build_in_use else None,
        'update': get_update_progress(),
        'options': get_options(),
    }


# ---------- Installing a newer build ----------

def start_update():
    """Starts the update in the background, or continues one that was stopped."""
    if background_job.is_running(UpdateState.process):
        return
    is_unfinished = JOB_FILE.exists() and background_job.read_state(JOB_FILE)['state'] != 'done'
    if not is_unfinished:
        background_job.write_job(JOB_FILE, plan_update())
    background_job.write_state(JOB_FILE, 'downloading')
    UpdateState.process = background_job.start_job('update_engine.py', JOB_FILE)


def plan_update():
    """What to download and where to put it (data/engine/update.json)."""
    current = find_engine()   # None: first install
    latest = (read_settings().get('engine') or {}).get('latest')
    if not latest:
        raise UserError('Check for llama.cpp first.')
    if current and latest['build'] <= current['build']:
        raise UserError('There is no newer llama.cpp. Check again first.')
    target = ENGINE_DIR / f'llama-b{latest["build"]}-bin-{latest["kind"]}'
    if target.exists():
        raise UserError(f'This build is already there: {target}')

    # NVIDIA's CUDA files: take them from the current build if it is the same CUDA
    # version (saves about 450 MB), otherwise download them too
    files = [latest['archive']]
    copy_from = None
    if 'cuda' in latest['kind']:
        has_same_cuda = current and latest['kind'] == current['kind'] and any(current['folder'].glob('libcudart.so*'))
        if has_same_cuda:
            copy_from = str(current['folder'])
        elif latest['runtime']:
            files.append(latest['runtime'])
        else:
            raise UserError(f'GitHub has no CUDA files for {latest["kind"]}. Update llama.cpp by hand.')

    needed, free = sum(file['size'] for file in files) * ROOM_FACTOR, free_disk_bytes(ENGINE_DIR)
    if needed > free:
        raise UserError(f'Not enough room on the drive: needs about {needed / GB:.1f} GB, {free / GB:.1f} GB free.')

    is_for_a_card = 'cuda' in latest['kind'] or 'vulkan' in latest['kind']
    return {
        'build': latest['build'],
        'target': str(target),
        'copyFrom': copy_from,
        # Update: the new build must see the same graphics cards as the current one.
        # First install: a CUDA or Vulkan build must see at least one graphics card.
        'checkWith': str(current['folder']) if current else None,
        'needsCard': not current and is_for_a_card,
        'files': [{'url': file['url'], 'size': file['size'], 'sha256': file['sha256'],
                   'path': str(WORK_DIR / Path(file['name']).name)} for file in files],
    }


def pause_update():
    """Stops the background update. What was downloaded is kept, so it can continue."""
    background_job.stop_job(UpdateState.process)
    UpdateState.process = None
    remove_unfinished_engines()


def cancel_update():
    """Stops the update and deletes everything it downloaded or unpacked."""
    pause_update()
    clear_update()


def remove_unfinished_engines():
    """Deletes "<build>.partial" folders left by an update that was stopped while unpacking or checking."""
    for folder in ENGINE_DIR.glob('llama-b*.partial'):
        shutil.rmtree(folder, ignore_errors=True)


def clear_update():
    """Forgets a finished or stopped update and deletes its downloads."""
    if background_job.is_running(UpdateState.process):
        return
    for file in WORK_DIR.iterdir():
        if file.is_file():
            file.unlink()
    remove_old_engines()


def get_update_progress():
    """How far the update is: downloading, installing, checking, done, failed or paused."""
    if not JOB_FILE.exists():
        return None
    job = background_job.read_job(JOB_FILE)
    is_running = background_job.is_running(UpdateState.process)   # before the state: it may finish in between
    state = background_job.read_state(JOB_FILE)
    status = state['state']
    if status not in ('done', 'failed') and not is_running:
        status = 'paused'   # e.g. the app was closed
    done, total = background_job.count_bytes(job['files'])
    if status == 'done':
        done = total   # the downloads are deleted once installed
    return {'build': job['build'], 'state': status, 'message': state['message'], 'done': done, 'total': total}
