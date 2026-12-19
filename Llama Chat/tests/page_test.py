# =====================================================================
#  Llama Chat's page in its real window (shown off the screen), with a pretend
#  llama-server: the welcome page, the model list in the message box, loading
#  and ejecting, a chat, the sidebar that folds away, and what is remembered.
#
#  Run:  python3 "Llama Chat/tests/page_test.py"
# =====================================================================

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tests'))
from test_helpers import TestStudio, check, finish, wait_until   # noqa: E402

FOLDER = 'ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF'
SETTLE_SECONDS = 2.5   # the page asks for the model's state every 2 seconds


def vertical_middle(window, selector):
    """Where an element's middle is, as a part of the window's height (0 top, 1 bottom)."""
    return window.run(f'const box = document.querySelector("{selector}").getBoundingClientRect();'
                      'return (box.top + box.height / 2) / innerHeight')


def send(window, text):
    window.run(f'document.getElementById("input").value = "{text}"; document.getElementById("sendButton").click(); return 1')


def test_welcome(window):
    print('--- The welcome page')
    check('it says hello', 'Hello there' in window.text('#messages') or 'Hello there' in window.text('#main'))
    check('the message box is in the middle', 0.35 < vertical_middle(window, '#composerBox') < 0.7)
    check('a model is picked, with its version', window.text('#modelButtonName') == 'Qwen4-35B-A3B-GSQ-RCO'
          and window.text('#modelButtonVersion') == 'IQ2_S', window.text('#modelButton'))
    check('Send is not possible yet', window.run('document.getElementById("sendButton").disabled'))
    check('Web and Thinking are on', window.run('["toolsToggle", "thinkingToggle"].every((id) => document.getElementById(id).checked)'))


def test_model_list(window):
    print('--- The model list in the message box')
    window.click('#modelButton')
    check('it opens', window.is_shown('#modelMenu'))
    check('it has both models', window.run('document.querySelectorAll(".model-choice").length') == 2)
    check('it is inside the window', window.run('const box = document.getElementById("modelMenu").getBoundingClientRect();'
                                                'return box.top >= 0 && box.bottom <= innerHeight && box.right <= innerWidth'))
    window.run('document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" })); return 1')
    check('Escape closes it', not window.is_shown('#modelMenu'))

    window.click('#modelButton')
    window.click('.model-line:nth-child(2) .model-choice')
    check('clicking a model loads it', window.wait_for('document.getElementById("loadButton").hidden'))
    check('its version is shown, and the list is closed',
          window.text('#modelButtonVersion') == 'IQ3_XXS' and not window.is_shown('#modelMenu'))


def test_chat(window, server):
    print('--- A chat')
    send(window, 'Hi, who are you?')
    check('the answer is shown, formatted', window.wait_for('document.querySelector("#messages strong")?.textContent === "test"'))
    check('the message box is at the bottom now', vertical_middle(window, '#composerBox') > 0.8)
    check('the chat has a title', window.wait_for('document.getElementById("chatTitle").textContent.includes("Hi, who")'))
    check('the ring shows how full the memory is', window.wait_for('!document.getElementById("contextMeter").hidden'))
    chats = server.folder / 'data' / 'chats'
    check('it is saved as a file', wait_until(lambda: list(chats.glob('*Hi, who*.json'))))


def test_sidebar(window, server):
    print('--- Folding the left side away')
    check('it is shown at first', window.is_shown('#newChatButton'))
    window.click('#sidebarButton')
    window.pause(0.5)
    hidden = 'document.getElementById("sidebar").getBoundingClientRect().right <= 1 || !document.getElementById("sidebar").getClientRects().length'
    check('the button folds it away', window.wait_for(hidden))
    check('"New chat" is at the top now', window.is_shown('#newChatSmallButton'))
    check('remembered', wait_until(lambda: server.call('/api/pagesettings')['settings'].get('sidebarClosed') is True))
    window.run('dispatchEvent(new KeyboardEvent("keydown", { key: "b", ctrlKey: true })); return 1')
    check('Ctrl+B brings it back', window.wait_for('!document.body.classList.contains("sidebar-closed")'))


def test_eject(window):
    print('--- Ejecting')
    window.click('#modelButton')
    window.run('[...document.querySelectorAll("#modelMenuList button")].find((b) => b.textContent === "Eject").click(); return 1')
    check('the Load button is back', window.wait_for('!document.getElementById("loadButton").hidden'
                                                     ' && document.getElementById("loadButton").textContent === "Load"'))
    check('Send is not possible', window.run('document.getElementById("sendButton").disabled'))


def test_links(window):
    print('--- Links and the other app')
    window.run('document.getElementById("exploreButton").click(); return 1')
    window.pause(0.5)
    check('"Explore models" opens Llama Explore', window.opened_apps == ['explore'], str(window.opened_apps))
    window.run('const link = document.createElement("a"); link.href = "https://example.com/"; document.body.append(link); link.click(); return 1')
    window.pause(0.5)
    check('a web link opens in the browser, and the page stays',
          window.opened_links == ['https://example.com/'] and window.is_shown('#composer'), str(window.opened_links))


def test_rename(window, server):
    print('--- Your own name for a model')
    window.click('#modelButton')
    window.click('.model-line .icon-button')
    window.run('const box = document.querySelector("input.model-name"); box.value = "My model";'
               'box.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true })); return 1')
    check('it is shown', window.wait_for('[...document.querySelectorAll(".model-choice .name")].some((n) => n.textContent === "My model")'))
    check('and saved', wait_until(lambda: 'My model' in str(server.call('/api/pagesettings')['settings'].get('modelNames'))))


with TestStudio() as studio:
    studio.add_fake_engine()
    for version in ('IQ2_S', 'IQ3_XXS'):
        studio.add_model(f'{FOLDER}/Qwen4-35B-A3B-GSQ-RCO-{version}.gguf')
    server = studio.start('Llama Chat')
    window = studio.open_window('Llama Chat')
    window.wait_for('document.getElementById("modelButtonVersion").textContent')
    window.pause(SETTLE_SECONDS)

    test_welcome(window)
    test_model_list(window)
    test_chat(window, server)
    test_sidebar(window, server)
    test_eject(window)
    test_links(window)
    test_rename(window, server)
    check('no error was shown', window.dialogs == [], str(window.dialogs))

    window.close()
    check('closing the window stops the server', wait_until(lambda: not server.is_running()))

finish()
