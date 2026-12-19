# =====================================================================
#  request_log.py: reading the answers from llama-server's log.
#  No server and no model: it reads made-up log lines (copied from a real log).
#
#  Run:  python3 "Llama Code/tests/request_log_test.py"
# =====================================================================

import sys
from datetime import datetime
from pathlib import Path
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tests'))
from test_helpers import TestStudio, check, finish   # noqa: E402

# Lines as llama-server writes them (two answers; the second mostly from the cache)
FIRST_PART = """\
0.09.124.576 I srv    load_model: initializing, n_slots = 4, n_ctx_slot = 8192, kv_unified = 'true'
0.09.716.300 I slot       select: id  0 | task -1 | selected slot by LRU, n_tokens = 0, t_last = -1
0.09.716.349 I slot launch_slot_: id  0 | task 1 | processing task, is_child = 0
0.12.183.455 I slot print_timing: id  0 | task 1 | prompt eval time =    2312.16 ms /  1236 tokens (    1.87 ms per token,   534.56 tokens per second)
0.12.183.461 I slot print_timing: id  0 | task 1 |        eval time =     154.91 ms /     7 tokens (   25.82 ms per token,    38.73 tokens per second)
0.12.183.461 I slot print_timing: id  0 | task 1 |       total time =    2467.07 ms /  1243 tokens
0.12.183.498 I slot      release: id  0 | task 1 | stop processing: n_tokens = 1242, truncated = 0
0.12.190.835 I slot       select: id  0 | task -1 | selected slot by LCP similarity, f_sim_best = 1.000 (> 0.100 thold), f_keep = 0.995
0.12.191.000 I slot launch_slot_: id  0 | task 12 | processing task, is_child = 0
0.12.434.543 I slot print_timing: id  0 | task 12 | prompt eval time =      81.19 ms /     4 tokens (   20.30 ms per token,    49.27 tokens per second)
0.12.434.548 I slot print_timing: id  0 | task 12 |        eval time =     162.24 ms /     7 tokens (   23.18 ms per token,    43.15 tokens per second)
0.12.434.549 I slot print_timing: id  0 | task 12 |       total time =     243.43 ms /    11 tokens
0.12.434.5"""
# The rest of the last line comes in a second read: a line cut in half must not be lost
SECOND_PART = """\
82 I slot      release: id  0 | task 12 | stop processing: n_tokens = 1243, truncated = 0
1.05.000.000 I slot launch_slot_: id  0 | task 30 | processing task, is_child = 0
"""


def pretend_model(process_id):
    return SimpleNamespace(process=SimpleNamespace(pid=process_id), name='Test-Model-Q4.gguf',
                           started_at=datetime(2026, 1, 1, 10, 0, 0))


with TestStudio() as studio:
    studio.load_server_code('Llama Code')
    import model_runner
    import request_log

    model_runner.MODEL = pretend_model(1)
    model_runner.LOG_FILE.write_text(FIRST_PART)
    request_log.update_request_log()
    history = request_log.get_request_history()
    check('the first answer is read; the second is not finished yet', len(history) == 1, str(history))

    with open(model_runner.LOG_FILE, 'a') as log:
        log.write(SECOND_PART)
    request_log.update_request_log()
    history = request_log.get_request_history()
    check('the second answer is read after the rest of its line came', len(history) == 2)
    request_log.update_request_log()
    check('reading again adds nothing', len(request_log.get_request_history()) == 2)

    first, second = history
    check('first answer: every number', first == {
        'at': '2026-01-01 10:00:12', 'model': 'Test-Model-Q4.gguf', 'readTokens': 1236, 'cachedTokens': 0,
        'writtenTokens': 7, 'readPerSecond': 534.6, 'writePerSecond': 38.7, 'seconds': 2.47, 'contextTokens': 1242}, str(first))
    check('second answer: most of it from the cache (1232, to one token)',
          second['cachedTokens'] in (1232, 1233) and second['readTokens'] == 4 and second['contextTokens'] == 1243)

    kept = int(request_log.get_limit('keepRequests'))
    request_log.add_requests([{'readTokens': number} for number in range(kept + 10)])
    history = request_log.get_request_history()
    check('only the last keepRequests answers are kept', len(history) == kept and history[-1]['readTokens'] == kept + 9)

    # A new llama-server: its log starts again from the beginning
    model_runner.MODEL = pretend_model(2)
    model_runner.LOG_FILE.write_text(FIRST_PART)
    request_log.update_request_log()
    check('a new model: its log is read from the start', request_log.get_request_history()[-1]['readTokens'] == 1236)

finish()
