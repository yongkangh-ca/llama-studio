# =====================================================================
#  curl_download: gets one file with curl  (used by the jobs in this folder)
#
#  The file is first saved as "<name>.part" and renamed when it is complete.
#  If a download stops (paused, no internet, app closed), curl continues from
#  where the .part file ends next time, instead of starting again.
# =====================================================================

import hashlib
import subprocess
from pathlib import Path


def download_file(file, user_agent):
    """file: {'url', 'path', 'size'} and maybe 'sha256' (the checksum the file must have)."""
    path, part = Path(file['path']), Path(file['path'] + '.part')
    if path.exists() and path.stat().st_size == file['size']:
        return   # already here

    size_so_far = part.stat().st_size if part.exists() else 0
    if size_so_far < file['size']:
        run_curl(file['url'], part, user_agent)

    if part.stat().st_size != file['size']:
        part.unlink()
        raise RuntimeError(f'{path.name} does not have the expected size. Try again.')
    if file.get('sha256') and sha256_of(part) != file['sha256'].lower():
        part.unlink()
        raise RuntimeError(f"{path.name} is damaged (its checksum does not match GitHub's). Try again.")
    part.replace(path)


def run_curl(url, part, user_agent):
    result = subprocess.run([
        'curl',
        '--location',                # follow the redirect to the download servers
        '--proto', '=https',         # only https, also after a redirect
        '--fail',                    # treat "404 not found" and the like as errors
        '--silent', '--show-error',
        '--continue-at', '-',        # continue from the end of the .part file
        '--retry', '5', '--retry-delay', '5',
        '--user-agent', user_agent,
        '--output', str(part),
        '--url', url,
    ], stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, errors='replace')
    if result.returncode != 0:
        problem = result.stderr.strip()
        if '401' in problem or '403' in problem:
            problem = 'This model needs a Hugging Face login, which this app does not support yet.'
        raise RuntimeError(f'Download failed (curl error {result.returncode}): {problem}')


def sha256_of(file):
    with open(file, 'rb') as content:
        return hashlib.file_digest(content, 'sha256').hexdigest()
