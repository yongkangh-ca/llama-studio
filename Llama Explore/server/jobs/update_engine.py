# =====================================================================
#  Installs llama.cpp in the background: a newer build, or the first one
#  on a new computer   (started by engine_updates.py)
#
#    1. downloading  the .tar.gz file(s) from GitHub, with curl. GitHub's
#                    checksum must match.
#    2. installing   unpacked into "<new folder>.partial", next to the old build
#    3. checking     the new llama-server must start, report the expected
#                    build, and see the same graphics cards as the old one
#                    (first install: at least one card, unless it is the
#                    processor-only build)
#    4. done         ".partial" is removed from the folder name, so the new
#                    build is used the next time a model is loaded
#
#  If anything goes wrong, the old build stays in use and nothing changes.
#  Progress is not reported from here: the control server looks at how big
#  the files are. This program only writes its state.
# =====================================================================

import os
import re
import shutil
import subprocess
import tarfile
from pathlib import Path

from curl_download import download_file
from job_tools import HONEST_AGENT, run_job, write_state

# NVIDIA's CUDA files, which come in a separate download
CUDA_FILE_PATTERNS = ('libcudart.so*', 'libcublas.so*', 'libcublasLt.so*')


def install_engine(job_file, job):
    partial = Path(job['target'] + '.partial')
    try:
        for file in job['files']:
            download_file(file, HONEST_AGENT)

        write_state(job_file, 'installing')
        shutil.rmtree(partial, ignore_errors=True)
        partial.mkdir()
        for file in job['files']:
            unpack(Path(file['path']), partial)
        if job['copyFrom']:
            copy_cuda_files(Path(job['copyFrom']), partial)

        write_state(job_file, 'checking')
        check_engine(partial, job)

        partial.rename(job['target'])
        for file in job['files']:
            Path(file['path']).unlink(missing_ok=True)
    finally:
        shutil.rmtree(partial, ignore_errors=True)   # gone already when all went well


def unpack(archive, folder):
    """Unpacks a .tar.gz. Its files may sit in one folder inside it: use that folder's contents."""
    unpacked = folder / '_unpacked'
    with tarfile.open(archive) as tar:
        tar.extractall(unpacked, filter='data')   # "data": refuses files that would land outside the folder
    inside = list(unpacked.iterdir())
    source = inside[0] if len(inside) == 1 and inside[0].is_dir() else unpacked
    for item in list(source.iterdir()):
        item.replace(folder / item.name)
    shutil.rmtree(unpacked)


def copy_cuda_files(old_folder, new_folder):
    """Takes NVIDIA's CUDA files from the current build (same CUDA version)."""
    for pattern in CUDA_FILE_PATTERNS:
        for file in old_folder.glob(pattern):
            copy = new_folder / file.name
            if copy.exists():
                continue
            try:
                os.link(file.resolve(), copy)   # a second name for the same file: takes no extra room
            except OSError:
                shutil.copy2(file, copy)        # not possible on another drive: a real copy


def check_engine(folder, job):
    version = run_server_program(folder, '--version')
    if not re.search(rf'build {job["build"]}\b', version):
        raise RuntimeError(f'The new llama-server did not start properly: {version.strip()}')

    new_devices = list_devices(folder)
    if job['checkWith']:
        missing = [device for device in list_devices(Path(job['checkWith'])) if device not in new_devices]
        if missing:
            raise RuntimeError(f'The new build cannot use {", ".join(missing)} (your graphics driver may be too old '
                               'for it). The current build stays in use.')
    elif job['needsCard'] and not new_devices:
        raise RuntimeError('llama.cpp cannot find your graphics card. Update the graphics driver and try again.')


def list_devices(folder):
    """The graphics cards, from lines like "  CUDA0: NVIDIA GeForce RTX 3070 (7861 MiB, ...)"."""
    return re.findall(r'^\s+([A-Za-z]+\d+):', run_server_program(folder, '--list-devices'), re.MULTILINE)


def run_server_program(folder, argument):
    """Runs llama-server with one argument and returns everything it printed."""
    result = subprocess.run([str(folder / 'llama-server'), argument], cwd=folder, timeout=60,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors='replace')
    return result.stdout


run_job(install_engine)
