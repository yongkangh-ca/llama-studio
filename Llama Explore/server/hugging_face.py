# =====================================================================
#  hugging_face: finding models on Hugging Face
#
#  Search, the versions of a model, its model card, and whether a version
#  fits this computer. Uses Hugging Face's public API: no account needed.
#  ("Hub" in the function names = the Hugging Face Hub, their model site.)
#  Downloading is in model_downloads.py.
# =====================================================================

import json
import re
import shutil
import subprocess
import urllib.error
import urllib.request
from pathlib import Path, PurePosixPath
from urllib.parse import quote

import model_files
from app_config import HONEST_AGENT, MODELS_DIR, get_limit
from http_server import UserError

HUB_SITE = 'https://huggingface.co'
TIMEOUT_SECONDS = 30
MAX_CARD_CHARACTERS = 150000
MB = 1024 ** 2
GB = 1024 ** 3

# Extra facts Hugging Face sends with each model when asked ("gguf" holds the
# architecture, the context length and the chat template)
HUB_FIELDS = '&'.join(f'expand[]={field}' for field in
                      ('downloads', 'likes', 'lastModified', 'gguf', 'tags', 'pipeline_tag', 'gated'))

# How the list can be sorted
HUB_SORT_FIELDS = {'downloads': 'downloads', 'trending': 'trendingScore', 'likes': 'likes', 'updated': 'lastModified'}

_hardware = {}   # graphics card and computer memory, read once (they don't change)


def ask_hub(path):
    """Asks huggingface.co. Returns the answer as text, and its headers. The app says honestly who it is."""
    request = urllib.request.Request(f'{HUB_SITE}/{path}', headers={'User-Agent': HONEST_AGENT})
    try:
        with urllib.request.urlopen(request, timeout=TIMEOUT_SECONDS) as answer:
            return answer.read().decode('utf-8', 'replace'), answer.headers
    except urllib.error.HTTPError as error:
        raise UserError(f'Hugging Face answered: {error.code} {error.reason}') from None
    except OSError as error:
        raise UserError(f'Could not reach Hugging Face: {getattr(error, "reason", error)}') from None


def check_repo_name(repo):
    """"unsloth/Qwen4-35B-A3B-GGUF": only letters, digits, - _ . and one "/"."""
    if not re.fullmatch(r'[A-Za-z0-9._-]+/[A-Za-z0-9._-]+', str(repo)) or '..' in repo or repo.startswith('.') or '/.' in repo:
        raise UserError(f'Not a model name: {repo}')


# ---------- Your computer ----------

def get_hardware():
    """How much graphics card memory (VRAM) and computer memory (RAM) there is,
    and how much room is left on the drive with the models."""
    if not _hardware:
        _hardware.update(gpu='', vram=0, ram=_total_memory())
        try:
            # NVIDIA cards: e.g. "NVIDIA GeForce RTX 3070 Laptop GPU, 8192"
            answer = subprocess.run(['nvidia-smi', '--query-gpu=name,memory.total', '--format=csv,noheader,nounits'],
                                    capture_output=True, text=True, timeout=5)
            name, size_in_mb = answer.stdout.splitlines()[0].rsplit(',', 1)
            _hardware.update(gpu=name.strip(), vram=float(size_in_mb) * MB)
        except (OSError, subprocess.SubprocessError, IndexError, ValueError):
            pass   # no NVIDIA card
    return {**_hardware, 'freeDisk': free_disk_bytes(MODELS_DIR)}


def _total_memory():
    # The first line is e.g. "MemTotal:  16204296 kB"
    return int(Path('/proc/meminfo').read_text().split()[1]) * 1024


def free_disk_bytes(folder):
    """Room left on the drive a folder is on (or will be on: it may not exist yet)."""
    while not folder.exists():
        folder = folder.parent
    return shutil.disk_usage(folder).free


def get_fit(size_in_bytes):
    """Will a model of this size run well here?
      gpu      fits completely in the graphics card: fast
      partial  part of it runs from computer memory: works, but slower
      toobig   bigger than graphics card and computer memory together"""
    hardware = get_hardware()
    needed = size_in_bytes + 1.5 * GB   # room for the conversation ("context") and the rest
    if hardware['vram'] > 0 and needed <= hardware['vram']:
        return 'gpu'
    return 'partial' if needed <= hardware['vram'] + hardware['ram'] * 0.75 else 'toobig'


# ---------- Searching ----------

def search_hub(query, sort, cursor):
    """Models with GGUF files (the format llama.cpp runs). With no words: the most popular ones.

    Results come one page at a time. "cursor" is Hugging Face's bookmark for the next
    page (from the answer before, None for the first page). The answer has "next": the
    bookmark for the page after this one, or None when there is no more."""
    words = str(query or '').strip()
    search = f'search={quote(words, safe="")}&' if words else ''
    page = ''
    if cursor:
        # The bookmark is Hugging Face's own text, already made safe for a web address
        if not re.fullmatch(r'[A-Za-z0-9%_.=-]+', str(cursor)):
            raise UserError('Not a valid page bookmark.')
        page = f'&cursor={cursor}'
    field = HUB_SORT_FIELDS.get(sort, 'downloads')
    text, headers = ask_hub(f'api/models?{search}filter=gguf&sort={field}&direction=-1'
                            f'&limit={get_limit("hubPageSize")}&{HUB_FIELDS}{page}')

    # The bookmark comes in the "Link" header:
    #   <https://huggingface.co/api/models?...&cursor=eyJ...>; rel="next"
    bookmark = re.search(r'[?&]cursor=([^&>]+)>;\s*rel="next"', headers.get('Link') or '')
    return {'results': [summarize_model(model) for model in json.loads(text)],
            'next': bookmark[1] if bookmark else None}


def summarize_model(model):
    """What the page shows about a model, from what Hugging Face sent."""
    author, _, name = model['id'].partition('/')
    tags = model.get('tags') or []
    gguf = model.get('gguf') or {}
    template = str(gguf.get('chat_template') or '')
    gated = model.get('gated')
    return {
        'repo': model['id'],
        'author': author,
        'name': name,
        'downloads': int(model.get('downloads') or 0),
        'likes': int(model.get('likes') or 0),
        'updated': model.get('lastModified') or '',
        'params': parameter_text(name, gguf.get('total') or 0),
        'arch': gguf.get('architecture') or '',
        'context': int(gguf.get('context_length') or 0),
        'vision': model.get('pipeline_tag') == 'image-text-to-text' or 'image-text-to-text' in tags,
        'tools': bool(re.search(r'\btools\b', template)),   # its chat template knows about tools
        'thinking': bool(re.search('<think>|enable_thinking|reasoning', template)),   # ...and about thinking first
        'license': _tag_value(tags, 'license:'),
        'baseModel': _tag_value(tags, 'base_model:quantized:'),
        'gated': bool(gated) and gated != 'False',
    }


def _tag_value(tags, start):
    """The first tag that starts with this, without that start."""
    return next((tag.removeprefix(start) for tag in tags if tag.startswith(start)), '')


def parameter_text(name, count):
    """"Qwen4-35B-A3B-GGUF" -> "35B (3B active)". The name is more reliable than the
    count in the file, which may include extras such as the vision part."""
    size = re.search(r'(?<![\w.])(\d+x)?(\d+(?:\.\d+)?)([BM])(?![a-z0-9])', name, re.IGNORECASE)
    if size:
        text = f'{size[1] or ""}{size[2]}{size[3].upper()}'
        active = re.search(r'-A(\d+(?:\.\d+)?)B(?![a-z0-9])', name, re.IGNORECASE)
        return f'{text} ({active[1]}B active)' if active else text
    if count >= 1e9:
        return f'{count / 1e9:.1f}B'.replace('.0B', 'B')
    return f'{count / 1e6:.0f}M' if count > 0 else ''


# ---------- One model ----------

def get_hub_card(repo):
    """The model card (README) that its makers wrote, as Markdown."""
    check_repo_name(repo)
    try:
        text, _ = ask_hub(f'{repo}/raw/main/README.md')
    except UserError:
        return {'text': ''}
    text = re.sub(r'\A\s*---\r?\n.*?\r?\n---\r?\n', '', text, flags=re.DOTALL)   # the settings block at the top
    return {'text': text[:MAX_CARD_CHARACTERS]}


def list_hub_files(repo):
    """All files of a model on Hugging Face: [{'path', 'size', ...}]."""
    text, _ = ask_hub(f'api/models/{repo}/tree/main?recursive=true')
    return [file for file in json.loads(text) if file.get('type') == 'file']


def get_hub_versions(repo):
    """The versions ("quantizations") of one model, e.g. Q4_K_M, Q8_0, with their size and fit."""
    check_repo_name(repo)
    files = [file for file in list_hub_files(repo) if file['path'].lower().endswith('.gguf')]
    not_vision = [file for file in files if not model_files.is_vision_file(file['path'])]

    versions = group_parts([file for file in not_vision if not model_files.is_helper_file(file['path'])],
                           model_folder(repo))
    tables = find_shared_tables(not_vision)
    for version in versions:
        version['onDrive'] = sum(tables.get(path, 0) for path in version['files'])
        version['fit'] = get_fit(version['size'] - version['onDrive'])
    # Helper files: shown apart, and downloaded into the helper folder (see model_files.py)
    helpers = group_parts([file for file in not_vision if model_files.is_helper_file(file['path'])],
                          helper_folder(repo))
    for helper in helpers:
        helper['kind'] = model_files.helper_kind(helper['files'][0])

    vision = pick_vision_file(files)
    text, _ = ask_hub(f'api/models/{repo}?{HUB_FIELDS}')
    return {'repo': repo, 'info': summarize_model(json.loads(text)), 'versions': versions, 'helpers': helpers,
            'vision': vision['path'] if vision else None}


def find_shared_tables(files):
    """Some models (Qwen4) have an n-gram table as their last part. llama.cpp reads it from the
    drive, so it needs no memory. Its file name does not say what it is, but several versions
    have the very same file (the same checksum), while the model itself differs in every version.
    Returns {path: size} of those files."""
    versions_with = {}   # checksum -> the versions that have this file
    for file in files:
        checksum = (file.get('lfs') or {}).get('oid')
        if checksum:
            versions_with.setdefault(checksum, set()).add(model_files.without_part_number(file['path']))

    def is_shared(file):
        return len(versions_with.get((file.get('lfs') or {}).get('oid'), ())) > 1

    # A version whose first part is shared too is only a second copy of the same model
    copies = {model_files.without_part_number(file['path']) for file in files
              if not model_files.is_extra_part(file['path']) and is_shared(file)}
    return {file['path']: file['size'] for file in files
            if model_files.is_extra_part(file['path']) and is_shared(file)
            and model_files.without_part_number(file['path']) not in copies}


def group_parts(files, folder):
    """Big versions are split into parts (-00001-of-00002); they count as one version."""
    groups = {}
    for file in sorted(files, key=lambda file: file['path']):
        groups.setdefault(model_files.without_part_number(file['path']), []).append(file)
    versions = []
    for path, parts in groups.items():
        versions.append({
            'name': PurePosixPath(path).stem,
            'files': [part['path'] for part in parts],
            'size': sum(part['size'] for part in parts),
            'downloaded': all((folder / PurePosixPath(part['path']).name).exists() for part in parts),
        })
    return sorted(versions, key=lambda version: version['size'])


def pick_vision_file(files):
    """Models that can see pictures have a separate "mmproj" file. Pick F16 (good and small),
    or else the smallest. None if there is none."""
    vision_files = sorted((file for file in files
                           if model_files.is_vision_file(file['path']) and file['path'].lower().endswith('.gguf')),
                          key=lambda file: file['size'])
    f16_files = [file for file in vision_files if re.search(r'(?<!b)f16', file['path'], re.IGNORECASE)]
    return next(iter(f16_files or vision_files), None)


def model_folder(repo):
    """Where a model's files go: <models folder>/<author>/<model>, like LM Studio does."""
    author, name = repo.split('/')
    return MODELS_DIR / author / name


def helper_folder(repo):
    author, name = repo.split('/')
    return model_files.helper_folder_of(author, name)
