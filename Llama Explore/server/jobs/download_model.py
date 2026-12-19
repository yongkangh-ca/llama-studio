# =====================================================================
#  Downloads the files of one model in the background   (started by model_downloads.py)
#
#  Progress is not reported from here: the control server simply looks at
#  how big the files are. This program only writes its state:
#  downloading -> done, or failed with a message (job_tools.py).
# =====================================================================

from pathlib import Path

from curl_download import download_file
from job_tools import HONEST_AGENT, run_job


def download_model(job_file, job):
    Path(job['folder']).mkdir(parents=True, exist_ok=True)
    for file in job['files']:
        download_file(file, HONEST_AGENT)


run_job(download_model)
