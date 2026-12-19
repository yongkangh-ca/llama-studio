# =====================================================================
#  Llama Explore's page in its real window (shown off the screen): the tabs,
#  the models on this computer, and deleting one. The Discover tab asks
#  Hugging Face; this test does not depend on the answer.
#
#  Run:  python3 "Llama Explore/tests/page_test.py"
# =====================================================================

import sys
from datetime import datetime
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tests'))
from test_helpers import TestStudio, check, finish, wait_until   # noqa: E402


def click_text(window, words):
    """Clicks the button with these words on it (that is on screen)."""
    return window.wait_for(f'const button = [...document.querySelectorAll("button")].find((b) => b.textContent.trim().startsWith("{words}")'
                           ' && b.getClientRects().length); if (button) button.click(); return Boolean(button)')


with TestStudio() as studio:
    studio.add_fake_engine()
    models = [studio.add_model(f'maker/Tiny-GGUF/Tiny-{version}.gguf') for version in ('Q4_0', 'Q8_0')]
    server = studio.start('Llama Explore')
    # "Looked today already": so the app does not ask GitHub during the test
    (server.folder / 'config' / 'settings.json').write_text(
        '{"engine": {"latest": null, "checkedAt": "' + datetime.now().astimezone().isoformat() + '"}}')
    window = studio.open_window('Llama Explore')

    window.pause(2)   # the page asks for its settings before its buttons work
    check('"On this computer" opens', click_text(window, 'On this computer'))
    check('both versions are listed', window.wait_for('document.body.innerText.includes("Q4_0") && document.body.innerText.includes("Q8_0")'))
    check('"Delete" deletes one, after asking', click_text(window, 'Delete')
          and wait_until(lambda: window.pause(0.1) or sum(model.exists() for model in models) == 1) and len(window.dialogs) == 1,
          str(window.dialogs))
    check('the llama.cpp tab shows the build', click_text(window, 'llama.cpp') and window.wait_for('document.body.innerText.includes("100")'))
    check('the Downloads tab opens', click_text(window, 'Downloads'))

finish()
