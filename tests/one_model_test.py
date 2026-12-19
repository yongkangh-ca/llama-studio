# =====================================================================
#  One model on the whole computer: the app that loads first has the model,
#  the other one is refused until it is ejected. Also: a model left behind by an
#  app that crashed, a model started by hand, what llama-server is started with,
#  a model that fails, and a model whose second part is kept elsewhere.
#  Uses a pretend llama-server (fake_llama_server.py): no model is needed.
#
#  Run:  python3 tests/one_model_test.py
# =====================================================================

import json
import os
import signal
import subprocess
import urllib.request

from test_helpers import TestStudio, check, check_error, finish, wait_until


def load(server, model, **choices):
    return server.call('/api/load', {'model': str(model), 'ctx': 4096, 'flashAttn': True, **choices})


def wait_ready(server):
    return wait_until(lambda: server.call('/api/status')['ready'])


def arguments_of(server):
    """What the pretend llama-server was started with."""
    with urllib.request.urlopen(f'http://127.0.0.1:{server.app["modelPort"]}/props') as answer:
        return json.load(answer)['test_arguments']


def value_after(arguments, name):
    return arguments[arguments.index(name) + 1] if name in arguments else None


def is_alive(process_id):
    try:
        os.kill(process_id, 0)
        return True
    except ProcessLookupError:
        return False


def test_two_apps(studio, chat, code, model):
    print('--- Two apps, one model')
    check('Chat loads', load(chat, model).get('ok') and wait_ready(chat))
    check("Code's status names Chat's model", (code.call('/api/status')['otherModel'] or {}).get('app') == 'Llama Chat')
    check_error('Code is refused while Chat has the model', load(code, model), 'loaded in Llama Chat')
    check("the refusal did not stop Chat's model", chat.call('/api/status')['ready'])
    chat.call('/api/unload')
    check('the note is gone after the eject', not (studio.bin / 'running-model.json').exists())
    check('now Code loads', load(code, model).get('ok') and wait_ready(code))
    check_error('and Chat is refused', load(chat, model), 'loaded in Llama Code')
    code.call('/api/unload')


def test_arguments(studio, chat, model):
    print('--- What llama-server is started with')
    vision = studio.add_model('maker/Seeing-GGUF/mmproj-F16.gguf')
    seeing = studio.add_model('maker/Seeing-GGUF/Seeing-Q4_0.gguf')
    speedup = studio.add_model('maker/helper/Seeing-GGUF/mtp-Seeing-Q8_0.gguf')
    load(chat, seeing, ngl='12', draft=str(speedup))
    check('ready, and it can see', wait_ready(chat) and chat.call('/api/status')['vision'])
    arguments = arguments_of(chat)
    check('the vision file', value_after(arguments, '--mmproj') == str(vision))
    check('the speed-up file and its kind',
          value_after(arguments, '-md') == str(speedup) and value_after(arguments, '--spec-type') == 'draft-mtp')
    check('GPU layers and context', value_after(arguments, '-ngl') == '12' and value_after(arguments, '-c') == '4096')
    check('only this computer can connect', value_after(arguments, '--host') == '127.0.0.1')
    check_error('a speed-up file outside a helper folder is refused', load(chat, model, draft=str(seeing)), 'helper folder')
    chat.call('/api/unload')


def test_split_model(studio, chat):
    print('--- A model in two parts, the second kept under its own name')
    first = studio.add_model('maker/Split-GGUF/Split-Q2-00001-of-00002.gguf')
    check_error('without the second part: a clear message', load(chat, first), 'other part is missing')
    table = studio.add_model('maker/Split-GGUF/ngram/Split-ngram-BF16.gguf')
    load(chat, first)
    check('the table is found next to the model', wait_ready(chat) and value_after(arguments_of(chat), '--ple') == str(table))
    names = [model['name'] for model in chat.call('/api/models')['models']]
    check('the table is not listed as a model', 'maker/Split-GGUF/Split-Q2-00001-of-00002.gguf' in names
          and not any('ngram' in name for name in names), str(names))

    studio.add_model('maker/Split-GGUF/Split-Q2-00002-of-00002.gguf')
    load(chat, first)
    check('with both parts there: no table needed', wait_ready(chat) and '--ple' not in arguments_of(chat))
    chat.call('/api/unload')


def test_failing_model(studio, chat):
    print('--- A model that cannot be loaded')
    load(chat, studio.add_model('maker/Broken-GGUF/broken-Q4_0.gguf'))
    check('the status says crashed', wait_until(lambda: chat.call('/api/status')['crashed']))
    check('the log says why', 'failed to load' in chat.call('/api/log')['log'])
    chat.call('/api/unload')
    check('after the eject: not crashed any more', not chat.call('/api/status')['crashed'])


def test_left_behind(studio, chat, code, model):
    print('--- An app that was stopped by force leaves its model behind')
    load(code, model)
    wait_ready(code)
    left = json.loads((studio.bin / 'running-model.json').read_text())['pid']
    code.process.kill()
    code.process.wait()
    check('the model still runs', is_alive(left))
    check('it does not count as in use', chat.call('/api/status')['otherModel'] is None)
    check('Chat loads all the same', load(chat, model).get('ok') and wait_ready(chat))
    check('the left-behind model was stopped', wait_until(lambda: not is_alive(left)))
    chat.call('/api/unload')


def test_started_by_hand(chat, engine, model):
    print('--- A model started by hand is never stopped')
    by_hand = subprocess.Popen([engine / 'llama-server', '-m', str(model), '-c', '1024', '--port', '18999'])
    try:
        check('the status shows it', wait_until(lambda: chat.call('/api/status')['otherModel']))
        check_error('loading is refused', load(chat, model), 'outside Llama Studio')
        check('it still runs', by_hand.poll() is None)
    finally:
        by_hand.kill()
        by_hand.wait()


def test_closing(chat, model):
    print('--- Closing the app ejects its model')
    load(chat, model)
    wait_ready(chat)
    process_id = int(json.loads((chat.folder.parent / 'bin' / 'running-model.json').read_text())['pid'])
    chat.process.send_signal(signal.SIGTERM)   # as logging out of the computer does
    chat.process.wait(timeout=15)
    check('its model stopped too', not is_alive(process_id))


with TestStudio() as studio:
    model = studio.add_model('maker/Tiny-GGUF/Tiny-Q4_0.gguf')
    chat, code = studio.start('Llama Chat'), studio.start('Llama Code')
    check('without llama.cpp: the status says so', chat.call('/api/status')['noEngine'])
    check_error('and loading says where to install it', load(chat, model), 'Llama Explore')
    engine = studio.add_fake_engine()

    test_two_apps(studio, chat, code, model)
    test_arguments(studio, chat, model)
    test_split_model(studio, chat)
    test_failing_model(studio, chat)
    test_left_behind(studio, chat, code, model)
    test_started_by_hand(chat, engine, model)
    test_closing(chat, model)

finish()
