# =====================================================================
#  Starts a control server for a test (test_helpers.py): the app's real
#  server.py, with one difference: it sees only the llama-servers started
#  from the test's own folder. So a model the user has loaded does not get
#  in the way, and a test can never stop it.
#
#  Run by test_helpers.py:  python3 tests/start_server.py <folder of the app's copy>
# =====================================================================

import sys
from pathlib import Path

app_folder = Path(sys.argv[1])
sys.path.insert(0, str(app_folder / 'server'))

import model_files   # noqa: E402  (found through the line above)
import server        # noqa: E402

find_all_servers = model_files.find_llama_servers


def belongs_to_test(found):
    return found['model'] is None or found['model'].startswith(str(app_folder.parent))


model_files.find_llama_servers = lambda: [found for found in find_all_servers() if belongs_to_test(found)]
for module in list(sys.modules.values()):   # files that took the function by name
    if getattr(module, 'find_llama_servers', None) is find_all_servers:
        module.find_llama_servers = model_files.find_llama_servers

server.main()
