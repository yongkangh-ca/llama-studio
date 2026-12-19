# =====================================================================
#  model_files: the models on this computer, and the running llama-servers
#  (the same in every app)
#
#  Lists the .gguf files in the models folder. Llama Chat and Llama Code show
#  them in their model pickers; Llama Explore downloads into this folder and
#  deletes from it.
#
#  Helper files cannot chat alone. They are:
#    speedup   small "draft" models that help a big one answer faster (MTP, dflash)
#    imatrix   data used to make versions
#    engram    n-gram tables ("engram" or "ngram" in the name): the second part of
#              some models (Qwen4). One table serves every version, so it is often
#              stored once, apart from the models (find_missing_part).
#  Llama Explore downloads them into models/<author>/helper/<model>: next to that
#  author's models, never mixed with them.
# =====================================================================

import os
import re
import struct
from pathlib import Path

from app_config import MODELS_DIR

HELPER_FOLDER_NAME = 'helper'
GB = 1024 ** 3

# "-00001-of-00002" at the end of a file name: a model split into several files
PART_PATTERN = re.compile(r'-(\d{5})-of-(\d{5})(?=\.gguf$)', re.IGNORECASE)
HELPER_PATTERN = re.compile(
    r'(^|/)(mtp|dflash|draft|e?ngram)[^/]*(/|-|_|\.gguf$)'
    r'|(^|/)imatrix[^/]*\.gguf$'
    r'|-e?ngram-(BF16|F16|F32|Q\d|IQ\d)', re.IGNORECASE)


# How a .gguf file starts: "GGUF", version, number of tensors (blocks of model numbers), number of
# settings. The tensor names come soon after; in a file with only the table, within the first 4 KB.
GGUF_START = struct.Struct('<4sIQQ')
GGUF_BYTES_TO_READ = 4096
TABLE_TENSOR_NAME = b'per_layer_token_embd.weight'


# ---------- File names ----------

def without_part_number(file_name):
    """"Big-Q4-00001-of-00002.gguf" -> "Big-Q4.gguf": the same for all parts of one model."""
    return PART_PATTERN.sub('', file_name)


def is_extra_part(file_name):
    """True for the second, third... part of a split model."""
    part = PART_PATTERN.search(file_name)
    return bool(part) and int(part[1]) > 1


def is_vision_file(path):
    """An "mmproj" file: it lets a model see pictures."""
    return 'mmproj' in str(path).lower()


def is_helper_file(path):
    return bool(HELPER_PATTERN.search(str(path)))


def helper_kind(path):
    name = str(path).lower()
    if 'imatrix' in name:
        return 'imatrix'
    return 'engram' if 'ngram' in name else 'speedup'


# ---------- Folders ----------

def helper_folder_of(author, model):
    """Where the helper files of a model folder go, e.g. models/unsloth/helper/Qwen4-35B-A3B-GGUF."""
    return MODELS_DIR / author / HELPER_FOLDER_NAME / model


def is_in_helper_folder(path):
    parts = path.relative_to(MODELS_DIR).parts
    return len(parts) >= 4 and parts[1] == HELPER_FOLDER_NAME


def path_in_models_folder(path):
    """The full path of something inside the models folder; None if it is outside."""
    full_path = Path(os.path.normpath(str(path)))   # also resolves tricks like "models/../.."
    is_inside = full_path.is_absolute() and full_path != MODELS_DIR and full_path.is_relative_to(MODELS_DIR)
    return full_path if is_inside else None


# ---------- The models in the folder ----------

def _all_gguf_files(folder=None):
    """Every .gguf file in the models folder (or one folder in it), also behind linked folders."""
    files = []
    for parent, folders, names in os.walk(folder or MODELS_DIR, followlinks=True):
        # A link back to a folder above would make this go round in circles
        here = os.path.realpath(parent)
        folders[:] = sorted(name for name in folders
                            if not (here + '/').startswith(os.path.realpath(os.path.join(parent, name)) + '/'))
        files += [Path(parent) / name for name in sorted(names) if name.lower().endswith('.gguf')]
    return files


def all_parts(path):
    """All files of the model this file belongs to (one file, or the parts of a split model)."""
    base = without_part_number(path.name)
    return sorted(file for file in path.parent.iterdir()
                  if file.is_file() and without_part_number(file.name) == base)


def is_table_only(path):
    """True for a .gguf file that holds only an n-gram table. llama.cpp reads the table from
    the drive while the model works, so it needs no memory. The file name does not always tell."""
    try:
        with open(path, 'rb') as file:
            start = file.read(GGUF_BYTES_TO_READ)
    except OSError:
        return False
    if len(start) < GGUF_START.size:
        return False
    magic, _version, tensor_count, _setting_count = GGUF_START.unpack_from(start)
    return magic == b'GGUF' and tensor_count == 1 and TABLE_TENSOR_NAME in start


def _describe(path):
    parts = all_parts(path)
    size_in_bytes = sum(part.stat().st_size for part in parts)
    return {
        'path': str(path),
        'name': path.relative_to(MODELS_DIR).as_posix(),   # <author>/<model>/<file>
        'size': round(size_in_bytes / GB, 2),
        'bytes': size_in_bytes,
        'onDrive': sum(part.stat().st_size for part in parts if is_table_only(part)),   # part of 'bytes'
    }


def list_models(folder=None):
    """The models to chat with: no vision add-ons, extra parts of split models, or helper files."""
    return [_describe(file) for file in _all_gguf_files(folder)
            if not is_vision_file(file.name) and not is_extra_part(file.name)
            and not is_helper_file(file.name) and not is_in_helper_folder(file)]


def list_helpers():
    """The helper files, with the author and model folder they belong to: those in the helper
    folders, and n-gram tables kept in a model's own folder (some models come that way)."""
    helpers = []
    for file in _all_gguf_files():
        parts = file.relative_to(MODELS_DIR).parts
        if is_extra_part(file.name):
            continue
        if is_in_helper_folder(file):
            author, model = parts[0], parts[2]
        elif len(parts) >= 3 and is_helper_file(file.name) and helper_kind(file.name) == 'engram':
            author, model = parts[0], parts[1]
        else:
            continue
        helpers.append({**_describe(file), 'author': author, 'model': model, 'kind': helper_kind(file.name)})
    return helpers


def describe_models_folder():
    """What every page shows: the folder, its models and its helper files."""
    exists = MODELS_DIR.is_dir()
    return {
        'dir': str(MODELS_DIR),
        'exists': exists,
        'models': list_models() if exists else [],
        'helpers': list_helpers() if exists else [],
    }


# ---------- The running llama-servers ----------

def find_llama_servers():
    """Every llama-server that runs a model, whoever started it:
    [{'pid', 'model', 'port', 'engine_folder'}]. Linux shows each running program as a
    folder in /proc; a program that has stopped has an empty command line there."""
    servers = []
    for folder in Path('/proc').iterdir():
        if not folder.name.isdigit():
            continue
        try:
            arguments = (folder / 'cmdline').read_bytes().decode('utf-8', 'replace').split('\0')
            if os.path.basename(arguments[0]) != 'llama-server':
                continue
            # "llama-server --version" and the like run for a moment, without a model
            if '--version' in arguments or '--list-devices' in arguments:
                continue
            program = os.readlink(folder / 'exe')
        except OSError:
            continue   # it stopped just now, or belongs to another user
        servers.append({
            'pid': int(folder.name),
            'model': _argument_after(arguments, '-m', '--model'),
            'port': int(_argument_after(arguments, '--port') or 8080),
            'engine_folder': Path(program).parent,
        })
    return servers


def _argument_after(arguments, *names):
    for name, value in zip(arguments, arguments[1:]):
        if name in names:
            return value
    return None
