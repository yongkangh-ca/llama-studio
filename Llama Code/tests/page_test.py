# =====================================================================
#  Llama Code's page in its real window (shown off the screen), clicked as a
#  user would, with a pretend llama-server: pick a model, Load, Ready, the
#  Connection part, Eject, a model that fails (the log shows).
#  Also: the memory hint does not count an n-gram table.
#
#  Run:  python3 "Llama Code/tests/page_test.py"
# =====================================================================

import json
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tests'))
from test_helpers import TestStudio, check, finish   # noqa: E402

GB = 1024 ** 3
LOAD_BUTTON = 'document.getElementById("loadButton")'


def pick(window, selector, value):
    window.run(f'const select = document.querySelector("{selector}"); select.value = {json.dumps(str(value))};'
               'select.dispatchEvent(new Event("change")); return 1')


def wait_for_state(window, words):
    return window.wait_for(f'document.getElementById("modelState").textContent.includes("{words}")')


def write_gguf(path, tensor_names, size_in_bytes):
    """A file that starts like a real .gguf file. Its size is only claimed: it uses no disk space."""
    start = struct.pack('<4sIQQ', b'GGUF', 3, len(tensor_names), 0)
    for name in tensor_names:
        start += struct.pack('<Q', len(name)) + name.encode()
    with open(path, 'wb') as file:
        file.write(start)
        file.truncate(size_in_bytes)


with TestStudio() as studio:
    studio.add_fake_engine()
    model = studio.add_model('maker/Tiny-GGUF/Tiny-Q4_0.gguf')
    broken = studio.add_model('maker/Broken-GGUF/broken-Q4_0.gguf')
    with_table = studio.add_model('maker/Table-GGUF/Table-Q4-00001-of-00002.gguf')
    write_gguf(with_table, ['token_embd.weight', 'per_layer_token_embd.weight'], 1 * GB)
    write_gguf(with_table.with_name('Table-Q4-00002-of-00002.gguf'), ['per_layer_token_embd.weight'], 500 * GB)
    split = studio.add_model('maker/Split-GGUF/Split-Q4-00001-of-00002.gguf')
    write_gguf(split, ['token_embd.weight', 'output.weight'], 1 * GB)
    write_gguf(split.with_name('Split-Q4-00002-of-00002.gguf'), ['blk.9.weight'], 500 * GB)
    server = studio.start('Llama Code')
    window = studio.open_window('Llama Code')

    check('at first: no model', wait_for_state(window, 'No model loaded'))
    check('Load is not possible yet', window.run(f'{LOAD_BUTTON}.disabled'))
    address = f'http://127.0.0.1:{server.app["modelPort"]}/v1'
    check('the Connection part shows the address',
          window.wait_for(f'document.getElementById("connAddress").textContent === "{address}"'))
    check('and no model name yet', window.run('document.getElementById("connModelCopy").disabled'))

    on_drive = {found['name']: found['onDrive'] for found in server.call('/api/models')['models']}
    check('only the table stays on the drive', on_drive == {
        'maker/Tiny-GGUF/Tiny-Q4_0.gguf': 0, 'maker/Broken-GGUF/broken-Q4_0.gguf': 0,
        'maker/Table-GGUF/Table-Q4-00001-of-00002.gguf': 500 * GB,
        'maker/Split-GGUF/Split-Q4-00001-of-00002.gguf': 0}, str(on_drive))
    pick(window, '#modelSelect', split)
    check('the hint counts a normal second part', window.wait_for(
        'document.getElementById("memoryHint").textContent.includes("almost nothing stays free")'), window.text('#memoryHint'))
    pick(window, '#modelSelect', with_table)
    hint = window.text('#memoryHint')
    check('the hint does not count the table', 'table that stays on the drive' in hint
          and 'almost nothing' not in hint, hint)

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
