# =====================================================================
#  tools/give_assignment.py: finding the model, giving a task, the log, and
#  adding a review. With a pretend llama-server and a log folder of its own.
#
#  Run:  python3 tests/give_assignment_test.py
# =====================================================================

import os
import subprocess
import sys

from test_helpers import STUDIO_DIR, TestStudio, check, finish, wait_until


def run_tool(*arguments):
    return subprocess.run([sys.executable, STUDIO_DIR / 'tools' / 'give_assignment.py', *map(str, arguments)],
                          env=environment, capture_output=True, text=True)


with TestStudio() as studio:
    studio.add_fake_engine()
    model = studio.add_model('maker/Tiny-GGUF/Tiny-Q4_0.gguf')
    server = studio.start('Llama Code')
    logs = studio.folder / 'logs'
    environment = {**os.environ, 'ASSIGNMENT_LOG_DIR': str(logs),
                   'ASSIGNMENT_MODEL_URL': f'http://127.0.0.1:{server.app["modelPort"]}'}
    task = studio.folder / 'task.md'
    task.write_text('Say hello.')

    check('no model: exit code 2', run_tool('--check').returncode == 2)
    server.call('/api/load', {'model': str(model), 'ctx': 8192})
    wait_until(lambda: server.call('/api/status')['ready'])
    result = run_tool('--check')
    check('the model is found', result.returncode == 0 and 'Tiny-Q4_0.gguf, context 8192' in result.stdout, result.stdout)

    result = run_tool('--name', 'say-hello', '--task-file', task)
    check('the answer is printed', result.returncode == 0 and 'Hello from the' in result.stdout, result.stdout + result.stderr)
    log = next(logs.glob('*-say-hello.md'), None)
    check('the log has the task and the answer', log and 'Say hello.' in log.read_text() and 'Hello from the' in log.read_text())
    review = studio.folder / 'review.md'
    review.write_text('Good work.')
    run_tool('--log', log.name, '--review-file', review)
    check('the review is added to the log', log.read_text().rstrip().endswith('Good work.'))

    task.write_text('word ' * 20000)
    check('a task that is too big is not sent', 'TOO BIG' in run_tool('--name', 'big', '--task-file', task).stderr)

finish()
