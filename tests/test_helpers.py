# =====================================================================
#  Helpers every test uses.
#
#  Tests never touch the real apps. TestStudio makes a copy of the apps' code in a
#  temporary folder, with its own models, bin, data and settings, and with
#  ports of its own (10000 higher). So tests can run while the apps are open, and the
#  user's chats and settings are safe. Everything is deleted at the end.
#
#    check(what, is_ok, detail)   prints PASS or FAIL
#    finish()                     the last line of a test: exit code 1 if something failed
#    TestStudio()                 the copy; use it with "with"
#      .start('Llama Chat')       starts that app's control server -> TestServer
#      .open_window('Llama Chat') opens the app's real window, off the screen -> TestWindow
#      .load_server_code('Llama Chat')  lets the test import that app's server files
#    TestServer.call('/api/...', {...})   asks as the app's page does
#    TestWindow.run('JavaScript')         runs code in the page, returns its value
#    TestWindow.wait_for('JavaScript')    asks again until the value is true
#    TestWindow.click / .text / .is_shown('#id')   for one element of the page
# =====================================================================

import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

STUDIO_DIR = Path(__file__).resolve().parent.parent
APP_NAMES = ('Llama Chat', 'Llama Explore', 'Llama Code')
PORT_DISTANCE = 10000   # a test app's ports are this much higher than the real ones

_failed_checks = []


def check(what, is_ok, detail=''):
    print(('PASS  ' if is_ok else 'FAIL  ') + what + (f'   [{detail}]' if detail and not is_ok else ''), flush=True)
    if not is_ok:
        _failed_checks.append(what)


def check_error(what, answer, expected_text):
    """The server must answer with an error that has this text in it."""
    error = str(answer.get('error', '')) if isinstance(answer, dict) else ''
    check(what, expected_text.lower() in error.lower(), f'answer: {str(answer)[:200]}')


def finish():
    if _failed_checks:
        print(f'\n{len(_failed_checks)} checks FAILED')
        sys.exit(1)
    print('\nAll checks passed')
    sys.exit(0)


def wait_until(condition, seconds=15, pause=0.1):
    """Asks again and again until condition() gives something true. Returns that, or None."""
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if value := condition():
            return value
        time.sleep(pause)
    return None


class TestStudio:
    def __init__(self):
        self.folder = Path(tempfile.mkdtemp(prefix='llama-studio-test-'))
        self.models = self.folder / 'models'
        self.bin = self.folder / 'bin'
        self.servers = []
        self.windows = []
        # The servers get a home folder of their own, so what a test deletes lands in the
        # trash inside it, not in the user's trash
        self.home = self.folder / 'home'
        self.trash = self.home / '.local' / 'share' / 'Trash' / 'files'
        self.home.mkdir()
        self.models.mkdir()
        self.bin.mkdir()
        for name in APP_NAMES:
            shutil.copytree(STUDIO_DIR / name, self.folder / name, ignore=shutil.ignore_patterns(
                'data', 'logs', 'Projects', 'tests', '__pycache__', 'settings.json'))
            self._move_ports(self.folder / name / 'config' / 'app.json')

    @staticmethod
    def _move_ports(app_file):
        app = json.loads(app_file.read_text())
        for name in ('port', 'modelPort'):
            if name in app:
                app[name] += PORT_DISTANCE
        app['pageMayConnectTo'] = [f'http://127.0.0.1:{app["modelPort"]}'] if app['pageMayConnectTo'] else []
        app['windowId'] += f'.Test{os.getpid()}'
        app_file.write_text(json.dumps(app))

    def __enter__(self):
        return self

    def __exit__(self, *_):
        for window in self.windows:
            window.close()
        for server in self.servers:
            server.stop()
        shutil.rmtree(self.folder, ignore_errors=True)

    def start(self, app_name):
        server = TestServer(self.folder / app_name, self.home)
        self.servers.append(server)
        server.start()
        return server

    def open_window(self, app_name):
        window = TestWindow(self.folder / app_name)
        self.windows.append(window)
        return window

    def load_server_code(self, app_name):
        """After this, "import model_files" in the test gives the copy's file. One app per test."""
        sys.path.insert(0, str(self.folder / app_name / 'server'))

    def add_model(self, path, size_in_bytes=1000):
        """A file that only looks like a model, e.g. "maker/Tiny-GGUF/Tiny-Q4_0.gguf"."""
        file = self.models / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_bytes(b'x' * size_in_bytes)
        return file

    def add_fake_engine(self, build=100, kind='ubuntu-x64'):
        """A llama.cpp that runs no model: a small program that answers /health and /props,
        and writes the arguments it got into "arguments.json" in its folder."""
        folder = self.bin / f'llama-b{build}-bin-{kind}'
        folder.mkdir()
        program = folder / 'llama-server'
        # "exec -a" gives the program the name a real llama-server has in the list of programs
        program.write_text('#!/bin/bash\n'
                           f'exec -a llama-server {sys.executable} "{STUDIO_DIR}/tests/fake_llama_server.py" "$@"\n')
        program.chmod(0o755)
        return folder


class TestServer:
    def __init__(self, app_folder, home):
        self.folder = app_folder
        self.environment = {**os.environ, 'HOME': str(home), 'XDG_DATA_HOME': str(home / '.local' / 'share')}
        self.app = json.loads((app_folder / 'config' / 'app.json').read_text())
        self.port = self.app['port']
        self.url = f'http://127.0.0.1:{self.port}'
        self.process = None

    def start(self):
        # Programs that run outside the test (a model the user has loaded) must not count:
        # see tests/start_server.py
        self.process = subprocess.Popen([sys.executable, str(STUDIO_DIR / 'tests' / 'start_server.py'), str(self.folder)],
                                        env=self.environment, start_new_session=True)
        if not wait_until(lambda: 'title' in (self.call('/api/config') or {})):
            raise RuntimeError(f'The server in {self.folder} did not start')

    def call(self, path, body=None, headers=None, raw=False):
        """POST with the page's header. Returns the JSON answer (or bytes, with raw); None: no answer."""
        data = body if isinstance(body, bytes) else json.dumps(body or {}).encode()
        request = urllib.request.Request(self.url + path, data=data, method='POST',
                                         headers={'X-Llama-Studio': '1'} if headers is None else headers)
        try:
            with urllib.request.urlopen(request, timeout=60) as answer:
                content = answer.read()
        except urllib.error.HTTPError as error:
            content = error.read()
        except OSError:
            return None
        if raw:
            return content
        try:
            return json.loads(content)
        except ValueError:
            return {'content': content}

    def get(self, path, headers=None):
        """A plain GET, as a browser asks for a page: (status, headers, text)."""
        try:
            with urllib.request.urlopen(urllib.request.Request(self.url + path, headers=headers or {}), timeout=10) as answer:
                return answer.status, answer.headers, answer.read().decode('utf-8', 'replace')
        except urllib.error.HTTPError as error:
            return error.code, error.headers, ''

    def is_running(self):
        return self.process is not None and self.process.poll() is None

    def stop(self):
        if not self.is_running():
            return
        self.call('/api/quit')
        try:
            self.process.wait(timeout=15)
        except subprocess.TimeoutExpired:
            self.process.kill()


class TestWindow:
    """The app's own window (window/window.py), shown off the screen. Its server is started
    by the test first (TestStudio.start)."""

    def __init__(self, app_folder, width=1280, height=820):
        sys.path.insert(0, str(app_folder / 'window'))
        import window
        self.code = window
        window.Gtk.init([])
        self.opened_links = []
        window.AppWindow.open_in_browser = lambda _, address: self.opened_links.append(address)
        self.opened_apps = []
        window.AppWindow.open_other_app = lambda _, name: self.opened_apps.append(name)
        self.window = window.AppWindow()
        self.window.set_default_size(width, height)
        self.window.move(-5000, -5000)
        self.window.set_accept_focus(False)
        self.window.set_skip_taskbar_hint(True)
        self.dialogs = []          # texts of alert, confirm and prompt, as they came
        self.prompt_answer = ''    # what to type into the next prompt
        self.window.view.connect('script-dialog', self._answer_dialog)
        self.window.show_all()
        self.is_open = True
        self.wait_for("document.readyState === 'complete'")

    def _answer_dialog(self, view, dialog):
        """Says OK to every question of the page."""
        kinds = self.code.WebKit2.ScriptDialogType
        self.dialogs.append(dialog.get_message())
        if dialog.get_dialog_type() == kinds.CONFIRM:
            dialog.confirm_set_confirmed(True)
        elif dialog.get_dialog_type() == kinds.PROMPT:
            dialog.prompt_set_text(self.prompt_answer)
        return True

    def pause(self, seconds):
        """Lets the window work for a while."""
        context = self.code.GLib.MainContext.default()
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            while context.pending():
                context.iteration(False)
            time.sleep(0.005)

    def run(self, script, seconds=20):
        """Runs JavaScript in the page ("await" works) and returns its value. Write "return"
        for code with several steps; a single expression needs none."""
        if 'return' not in script:
            script = f'return ({script})'
        answer = {}

        def on_done(view, result):
            try:
                value = view.call_async_javascript_function_finish(result)
                answer['value'] = json.loads(value.to_string()) if value.is_string() else None
            except self.code.GLib.Error as error:
                answer['error'] = error.message

        wrapped = f'const value = await (async () => {{ {script} }})(); return JSON.stringify(value ?? null);'
        self.window.view.call_async_javascript_function(wrapped, -1, None, None, None, None, on_done)
        deadline = time.monotonic() + seconds
        while not answer and time.monotonic() < deadline:
            self.pause(0.01)
        if 'value' not in answer:
            raise RuntimeError(f'In the page: {answer.get("error", "no answer")}\n{script}')
        return answer['value']

    def wait_for(self, script, seconds=15):
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            try:
                if value := self.run(script):
                    return value
            except RuntimeError:
                pass   # the page is still loading
            self.pause(0.1)
        return None

    def click(self, selector):
        """Clicks the first element a CSS selector finds."""
        self.run(f'document.querySelector({json.dumps(selector)}).click(); return 1')

    def text(self, selector):
        return self.run(f'document.querySelector({json.dumps(selector)}).textContent.trim()')

    def is_shown(self, selector):
        return self.run(f'const e = document.querySelector({json.dumps(selector)}); return Boolean(e && e.getClientRects().length)')

    def save_picture(self, file):
        finished = []
        kinds = self.code.WebKit2

        def on_done(view, result):
            view.get_snapshot_finish(result).write_to_png(str(file))
            finished.append(True)

        self.window.view.get_snapshot(kinds.SnapshotRegion.VISIBLE, kinds.SnapshotOptions.NONE, None, on_done)
        while not finished:
            self.pause(0.02)

    def close(self):
        """Closes the window as its X button does."""
        if self.is_open:
            self.is_open = False
            self.window.close()
            self.pause(0.3)
