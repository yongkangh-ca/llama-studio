# =====================================================================
#  background_job: work that goes on in its own program while the app is
#  used (downloading a model, installing llama.cpp)
#
#  A job is described in a JSON file. jobs/<name>.py does the work and writes
#  how it goes into a second file next to it ("<job>.state.json"):
#  {"state": "downloading", "message": ""}. Both sides use this file.
# =====================================================================

import json
import os
import signal
import subprocess
import sys
from pathlib import Path

JOBS_DIR = Path(__file__).resolve().parent / 'jobs'


def start_job(script_name, job_file):
    """Starts jobs/<script_name> in a group of its own, so it can be stopped with its curl."""
    return subprocess.Popen([sys.executable, str(JOBS_DIR / script_name), str(job_file)], start_new_session=True,
                            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def is_running(process):
    return process is not None and process.poll() is None


def stop_job(process):
    """Stops a job and the programs it started (curl)."""
    if not is_running(process):
        return
    for stop_signal, seconds in ((signal.SIGTERM, 5), (signal.SIGKILL, 5)):
        try:
            os.killpg(process.pid, stop_signal)
            process.wait(timeout=seconds)
            return
        except ProcessLookupError:
            return
        except subprocess.TimeoutExpired:
            continue


def state_file_of(job_file):
    return Path(job_file).with_suffix('.state.json')


def read_job(job_file):
    return json.loads(Path(job_file).read_text(encoding='utf-8'))


def write_job(job_file, job):
    Path(job_file).write_text(json.dumps(job, ensure_ascii=False, indent=2), encoding='utf-8')


def read_state(job_file):
    try:
        return json.loads(state_file_of(job_file).read_text(encoding='utf-8'))
    except (OSError, ValueError):
        return {'state': 'paused', 'message': ''}


def write_state(job_file, state, message=''):
    # Swapped in whole: the other side may read it at any moment
    file = state_file_of(job_file)
    temporary = file.with_suffix('.tmp')
    temporary.write_text(json.dumps({'state': state, 'message': message}, ensure_ascii=False), encoding='utf-8')
    os.replace(temporary, file)


def count_bytes(files):
    """(done, total) of a job's files: finished ones count fully, unfinished ones by their ".part" file."""
    done = total = 0
    for file in files:
        total += file['size']
        path, part = Path(file['path']), Path(file['path'] + '.part')
        if path.exists():
            done += file['size']
        elif part.exists():
            done += part.stat().st_size
    return done, total
