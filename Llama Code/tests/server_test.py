# =====================================================================
#  Llama Code's control server: its model port, this computer's memory, the
#  dashboard, and its settings. With a pretend llama-server.
#
#  Run:  python3 "Llama Code/tests/server_test.py"
# =====================================================================

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tests'))
from test_helpers import TestStudio, check, finish, wait_until   # noqa: E402

with TestStudio() as studio:
    studio.add_fake_engine()
    model = studio.add_model('maker/Tiny-GGUF/Tiny-Q4_0.gguf')
    server = studio.start('Llama Code')

    status = server.call('/api/status')
    check('status says its model port', status['modelPort'] == server.app['modelPort'])
    check('no model at start, so no activity', not status['running'] and status['activity'] is None)
    check('no other model', status['otherModel'] is None)

    computer = server.call('/api/computer')
    check('memory is known', computer['totalMemory'] > computer['freeMemory'] > 0, str(computer))
    check('graphics card name and size go together', bool(computer['gpuName']) == (computer['gpuTotal'] > 0))
    policy = server.get('/')[1]['Content-Security-Policy']
    check("the page may not talk to Llama Chat's model", '8080' not in policy and '18080' not in policy, policy)

    server.call('/api/load', {'model': str(model), 'ctx': 8192})
    check('a model loads', wait_until(lambda: server.call('/api/status')['ready']))
    dashboard = server.call('/api/dashboard')
    check('the dashboard has the context size and memory',
          dashboard['activity']['contextSize'] == 8192 and dashboard['modelMemory'] > 0, str(dashboard))
    server.call('/api/unload')
    dashboard = server.call('/api/dashboard')
    check('after the eject: no activity', dashboard['activity'] is None and not dashboard['running'])

finish()
