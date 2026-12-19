# =====================================================================
#  job_tools: what both jobs in this folder share. It makes the server's own
#  files usable here, and lets only one program work on a job at a time.
# =====================================================================

import fcntl
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))   # the server folder

from app_config import HONEST_AGENT   # noqa: E402  (used by the jobs)
from background_job import read_job, write_state   # noqa: E402


def run_job(work):
    """Runs work(job_file, job). If it fails, the reason is written into the job's state."""
    job_file = Path(sys.argv[1])
    # Two programs writing the same .part file would damage it. That could happen when the app
    # was stopped by force and opened again: the old job may still be running.
    with open(job_file) as job_lock:
        try:
            fcntl.flock(job_lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            write_state(job_file, 'failed', 'This is still running from before. Wait a moment, then try again.')
            sys.exit(1)
        try:
            work(job_file, read_job(job_file))
        except Exception as error:
            write_state(job_file, 'failed', str(error) or type(error).__name__)
            sys.exit(1)
        write_state(job_file, 'done')
