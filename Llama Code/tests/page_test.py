# =====================================================================
#  Llama Code's page in its real window (shown off the screen), clicked as a
#  user would, with a pretend llama-server: pick a model, Load, Ready, the
#  Connection part, Eject, a model that fails (the log shows).
#
#  Run:  python3 "Llama Code/tests/page_test.py"
# =====================================================================

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tests'))
from test_helpers import TestStudio, check, finish   # noqa: E402

LOAD_BUTTON = 'document.getElementById("loadButton")'


def pick(window, selector, value):
    window.run(f'const select = document.querySelector("{selector}"); select.value = {json.dumps(str(value))};'
               'select.dispatchEvent(new Event("change")); return 1')


def wait_for_state(window, words):
    return window.wait_for(f'document.getElementById("modelState").textContent.includes("{words}")')


with TestStudio() as studio:
    studio.add_fake_engine()
    model = studio.add_model('maker/Tiny-GGUF/Tiny-Q4_0.gguf')
    broken = studio.add_model('maker/Broken-GGUF/broken-Q4_0.gguf')
    server = studio.start('Llama Code')
    window = studio.open_window('Llama Code')

    check('at first: no model', wait_for_state(window, 'No model loaded'))
    check('Load is not possible yet', window.run(f'{LOAD_BUTTON}.disabled'))
    address = f'http://127.0.0.1:{server.app["modelPort"]}/v1'
    check('the Connection part shows the address',
          window.wait_for(f'document.getElementById("connAddress").textContent === "{address}"'))
    check('and no model name yet', window.run('document.getElementById("connModelCopy").disabled'))

    pick(window, '#modelSelect', model)
    pick(window, '#contextSize', 16384)
    check('Load is possible now', not window.run(f'{LOAD_BUTTON}.disabled'))
    window.click('#loadButton')
    check('it says Ready, with the context size', wait_for_state(window, 'Ready') and '16,384' in window.text('#modelState'))
    check('the button says Eject', window.text('#loadButton') == 'Eject')
    check('the Connection part has the model', window.wait_for('document.getElementById("connModel").textContent === "Tiny-Q4_0"'))
    check('the settings for Qwen Code are for Linux', 'export OPENAI_BASE_URL=' + address in window.text('#connQwen'))
    check('the dashboard says Idle', window.wait_for('document.getElementById("dashState").textContent === "Idle"'))
    saved = server.call('/api/pagesettings')['settings']
    check('the choices are saved', saved['model'] == str(model) and saved['contextSize'] == '16384', str(saved))

    window.click('#loadButton')
    check('Eject: no model loaded', wait_for_state(window, 'No model loaded'))

    pick(window, '#modelSelect', broken)
    window.click('#loadButton')
    check('a model that fails: it says so', wait_for_state(window, 'stopped'))
    check('and shows the log', window.wait_for('!document.getElementById("errorLog").hidden'
                                              ' && document.getElementById("errorLog").textContent.includes("failed to load")'))
    check('no dialogs', window.dialogs == [], str(window.dialogs))

finish()
