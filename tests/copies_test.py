# =====================================================================
#  The files copied into several apps are the same everywhere, and no
#  Chinese text is in the code or the docs (vendor libraries left out).
#  Fast: no server is started.
#
#  Run:  python3 tests/copies_test.py
# =====================================================================

import subprocess
import sys

from test_helpers import STUDIO_DIR, check, finish

compare = subprocess.run([sys.executable, STUDIO_DIR / '.claude/skills/how-to-write-code/compare_copies.py'],
                         capture_output=True, text=True)
check('copied files are the same in every app', compare.returncode == 0, compare.stdout)

# git grep finds text files with Chinese, Japanese or Korean characters (-I: no binary files;
# --untracked: also new files Git does not know yet)
PATTERN = r'[\x{3000}-\x{303F}\x{3400}-\x{9FFF}\x{FF00}-\x{FFEF}\x{2E80}-\x{2FDF}\x{AC00}-\x{D7AF}]'
found = subprocess.run(['git', 'grep', '-n', '-I', '--untracked', '-P', PATTERN, '--', '.', ':!*/web/vendor'],
                       cwd=STUDIO_DIR, capture_output=True, text=True)
check('no Chinese in the files Git keeps', found.returncode == 1, found.stdout or found.stderr)

finish()
