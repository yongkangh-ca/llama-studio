# =====================================================================
#  Runs every test (files named *_test.py in tests/ and in each app's tests/ folder),
#  one after another, and says at the end which ones failed.
#
#  The tests work in a temporary copy of the apps, so the apps may be open.
#
#  Run:  python3 tests/run_all.py              all tests
#        python3 tests/run_all.py projects     only tests with "projects" in their path
# =====================================================================

import subprocess
import sys
import time
from pathlib import Path

STUDIO_DIR = Path(__file__).resolve().parent.parent

wanted = sys.argv[1].lower() if len(sys.argv) > 1 else ''
tests = sorted([*STUDIO_DIR.glob('tests/*_test.py'), *STUDIO_DIR.glob('Llama */tests/*_test.py')])
tests = [test for test in tests if wanted in str(test.relative_to(STUDIO_DIR)).lower()]
failed = []

for test in tests:
    name = test.relative_to(STUDIO_DIR)
    print(f'\n=== {name}', flush=True)
    started_at = time.monotonic()
    # -B: leave no __pycache__ folders behind
    if subprocess.run([sys.executable, '-B', str(test)]).returncode != 0:
        failed.append(str(name))
    print(f'({time.monotonic() - started_at:.0f} s)', flush=True)

print(f'\n{len(tests) - len(failed)} of {len(tests)} test files passed')
for name in failed:
    print(f'FAILED: {name}')
sys.exit(1 if failed or not tests else 0)
