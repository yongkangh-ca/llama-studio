# =====================================================================
#  engine: which llama.cpp runs the models  (the same in every app)
#
#  llama.cpp lives in the bin folder, in a folder such as
#  "llama-b13517-bin-ubuntu-cuda-13.5-x64": 13517 is the build number and
#  "ubuntu-cuda-13.5-x64" is the kind (here: for NVIDIA graphics cards). The
#  "ubuntu" builds also run on Linux Mint and other common Linux systems.
#  The folder with the highest build number is used. It may be a link to a
#  folder elsewhere.
#
#  Llama Chat and Llama Code run models with it (model_runner.py). Llama Explore
#  installs and updates it (engine_updates.py). The others only look at the folders.
# =====================================================================

import re

from app_config import ENGINE_DIR
from http_server import UserError

SERVER_PROGRAM = 'llama-server'


def list_engines():
    """Every llama.cpp folder in bin, newest build first: [{'build', 'kind', 'folder'}]."""
    engines = []
    for folder in ENGINE_DIR.iterdir():
        name = re.fullmatch(r'llama-b(\d+)-bin-(ubuntu-.+)', folder.name)
        is_unfinished = folder.name.endswith('.partial')   # an update still unpacking or checking
        if name and not is_unfinished and (folder / SERVER_PROGRAM).is_file():
            engines.append({'build': int(name[1]), 'kind': name[2], 'folder': folder})
    # By number, not by text: b9999 is older than b13171
    return sorted(engines, key=lambda engine: engine['build'], reverse=True)


def find_engine():
    """The build that runs models: the newest one (None if none is installed yet)."""
    engines = list_engines()
    return engines[0] if engines else None


def get_engine():
    """The same, for places that cannot go on without it."""
    engine = find_engine()
    if not engine:
        raise UserError('llama.cpp is not installed yet. Install it in Llama Explore, on the llama.cpp tab.')
    return engine
