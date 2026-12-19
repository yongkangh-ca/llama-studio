# =====================================================================
#  The app window   (the same in every app)
#
#  "start.sh" in the app's folder starts this. It starts the app's control server
#  (server/server.py) if it is not running yet, then shows the app's page
#  in a plain window. What is different for each app (name, icon, port,
#  page) is in its config/app.json.
#
#  It uses GTK (windows) and WebKitGTK (web pages), which come with Linux Mint
#  and Ubuntu desktops. This is not a browser: no tabs, and nothing is kept on
#  disk except the window's size and place.
#
#  Links to web sites open in your normal browser, not in this window.
#  A page can open another app of Llama Studio with window.open('/open-app/<name>'):
#  "otherApps" in config/app.json says where that app's folder is.
# =====================================================================

import json
import os.path
import re
import subprocess
import sys
import threading
import time
import urllib.request
from pathlib import Path

try:
    import gi
    gi.require_version('Gtk', '3.0')
    gi.require_version('Gdk', '3.0')
    gi.require_version('WebKit2', '4.1')
    from gi.repository import Gdk, Gio, GLib, Gtk, WebKit2
except (ImportError, ValueError):
    sys.exit('Llama Studio needs GTK and WebKitGTK for Python. Install them with:\n'
             '  sudo apt install python3-gi gir1.2-gtk-3.0 gir1.2-webkit2-4.1')

APP_DIR = Path(__file__).resolve().parent.parent   # e.g. .../llama-studio/Llama Chat
APP = json.loads((APP_DIR / 'config' / 'app.json').read_text(encoding='utf-8'))
DATA_DIR = Path(os.path.normpath(APP_DIR / APP['paths']['data']))   # as app_config.py finds it
WINDOW_FILE = DATA_DIR / 'window.json'                              # the window's size and place

SERVER_URL = f'http://127.0.0.1:{APP["port"]}/'
HELLO_SECONDS = 5            # the server stops when it hears nothing for 30 seconds
SERVER_START_SECONDS = 15    # wait at most this long for the server to start
DEFAULT_SIZE = (1280, 820)
SMALLEST_SIZE = (480, 480)


# ---------- The control server ----------

def ask_server(path, timeout=3):
    """Sends a request to the control server as the page does. True if it answered."""
    request = urllib.request.Request(SERVER_URL + path, data=b'{}', method='POST',
                                     headers={'X-Llama-Studio': '1', 'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(request, timeout=timeout):
            return True
    except OSError:
        return False


def start_server_if_needed():
    """Starts the control server if it is not running yet, and waits until it answers.
    The server's own error messages go to data/control-server.log."""
    if ask_server('api/hello'):
        return True
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    with open(DATA_DIR / 'control-server.log', 'wb') as log:
        subprocess.Popen([sys.executable, str(APP_DIR / 'server' / 'server.py')],
                         stdin=subprocess.DEVNULL, stdout=log, stderr=log, start_new_session=True)
    deadline = time.monotonic() + SERVER_START_SECONDS
    while time.monotonic() < deadline:
        if ask_server('api/hello'):
            return True
        time.sleep(0.1)
    return False


# ---------- The desktop's dark mode ----------

def desktop_prefers_dark():
    """Is the desktop in dark mode? Linux Mint and GNOME each have their own setting for it."""
    installed = Gio.SettingsSchemaSource.get_default()
    for name in ('org.x.apps.portal', 'org.gnome.desktop.interface'):
        schema = installed.lookup(name, True) if installed else None
        if schema and schema.has_key('color-scheme'):
            if Gio.Settings.new(name).get_string('color-scheme') == 'prefer-dark':
                return True
    theme = Gtk.Settings.get_default().get_property('gtk-theme-name') or ''
    return '-dark' in theme.lower()


# ---------- The window ----------

class AppWindow(Gtk.ApplicationWindow):
    def __init__(self, application=None):
        super().__init__(application=application, title=APP['title'])
        self.set_size_request(*SMALLEST_SIZE)
        self.set_icon_from_file(str(APP_DIR / APP['icon']))
        self.restore_place()
        # The same background color as the page, so there is no white flash while it loads
        background = Gdk.RGBA()
        background.parse('#171717' if desktop_prefers_dark() else '#fcfcfc')

        # "Ephemeral": cache and history stay in memory and are gone when the window closes
        self.view = WebKit2.WebView.new_with_context(WebKit2.WebContext.new_ephemeral())
        self.view.set_background_color(background)
        page_settings = self.view.get_settings()
        page_settings.set_property('javascript-can-access-clipboard', True)   # for the Copy buttons
        page_settings.set_property('enable-back-forward-navigation-gestures', False)
        page_settings.set_property('javascript-can-open-windows-automatically', True)   # see on_new_window
        self.view.connect('create', self.on_new_window)
        self.view.connect('decide-policy', self.on_navigation)
        self.view.connect('context-menu', self.on_context_menu)
        self.view.connect('close', lambda view: self.close())
        self.view.connect('web-process-terminated', lambda view, reason: view.reload())
        self.view.load_uri(SERVER_URL + APP['startPage'])
        self.add(self.view)

        # The control server stops when nobody has said hello for 30 seconds. The window
        # says it, not the page: in a minimized window the page's timers may be slowed down.
        self.hello_timer = GLib.timeout_add_seconds(HELLO_SECONDS, self.say_hello)
        self.connect('delete-event', self.on_close)

    def say_hello(self):
        # In a thread of its own: the window must not wait for the answer
        threading.Thread(target=ask_server, args=('api/hello',), daemon=True).start()
        return True   # again after HELLO_SECONDS

    # ---------- Links and new windows ----------

    def on_new_window(self, view, action):
        """"/open-app/<name>" opens another app (Llama Chat's Explore button);
        everything else (links to web sites) opens in the normal browser."""
        address = action.get_request().get_uri()
        other_app = re.fullmatch(re.escape(SERVER_URL) + r'open-app/(\w+)', address)
        if other_app:
            self.open_other_app(other_app[1])
        else:
            self.open_in_browser(address)
        return None   # never a second window of this kind

    def on_navigation(self, view, decision, kind):
        """Links that would leave our pages open in the browser, and the page stays."""
        if kind != WebKit2.PolicyDecisionType.NAVIGATION_ACTION:
            return False
        address = decision.get_navigation_action().get_request().get_uri()
        if address.startswith(SERVER_URL) or address == 'about:blank':
            return False
        decision.ignore()
        self.open_in_browser(address)
        return True

    def open_in_browser(self, address):
        """Only http and https, nothing else."""
        if re.match(r'https?://', address):
            Gtk.show_uri_on_window(self, address, Gdk.CURRENT_TIME)

    def open_other_app(self, name):
        folder = APP['otherApps'].get(name)
        program = APP_DIR / (folder or '') / 'window' / 'window.py'
        if not folder or not program.exists():
            self.show_error(f'Could not find the app "{name}" next to {APP["title"]}.')
            return
        # If it is open already, this only brings its window to the front
        subprocess.Popen([sys.executable, str(program)], start_new_session=True,
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def on_context_menu(self, view, menu, event, hit):
        """The right-click menu: keep cut, copy, paste; leave out what belongs to a browser."""
        wanted = {WebKit2.ContextMenuAction.CUT, WebKit2.ContextMenuAction.COPY, WebKit2.ContextMenuAction.PASTE,
                  WebKit2.ContextMenuAction.SELECT_ALL, WebKit2.ContextMenuAction.COPY_LINK_TO_CLIPBOARD,
                  WebKit2.ContextMenuAction.COPY_IMAGE_TO_CLIPBOARD}
        for item in menu.get_items():
            if item.get_stock_action() not in wanted:
                menu.remove(item)
        return menu.get_n_items() == 0   # True: show no menu at all

    def show_error(self, message):
        dialog = Gtk.MessageDialog(transient_for=self, modal=True, message_type=Gtk.MessageType.ERROR,
                                   buttons=Gtk.ButtonsType.OK, text=message)
        dialog.run()
        dialog.destroy()

    # ---------- Size and place ----------

    def restore_place(self):
        """As last time, or the default size in the middle of the screen."""
        try:
            place = json.loads(WINDOW_FILE.read_text(encoding='utf-8'))
            width, height = int(place['width']), int(place['height'])
            left, top = int(place['x']), int(place['y'])
        except (OSError, ValueError, KeyError, TypeError):
            self.set_default_size(*DEFAULT_SIZE)
            self.set_position(Gtk.WindowPosition.CENTER)
            return
        self.set_default_size(width, height)
        if self.is_on_a_screen(left, top, width, height):
            self.move(left, top)
        if place.get('maximized'):
            self.maximize()

    @staticmethod
    def is_on_a_screen(left, top, width, height):
        """A screen may have been unplugged since last time."""
        window_area = Gdk.Rectangle()
        window_area.x, window_area.y, window_area.width, window_area.height = left, top, width, height
        display = Gdk.Display.get_default()
        return any(display.get_monitor(number).get_workarea().intersect(window_area)[0]
                   for number in range(display.get_n_monitors()))

    def save_place(self):
        place = {}
        try:
            place = json.loads(WINDOW_FILE.read_text(encoding='utf-8'))
        except (OSError, ValueError):
            pass
        place['maximized'] = self.is_maximized()
        if not place['maximized']:   # keep the size from before it was maximized
            (place['x'], place['y']), (place['width'], place['height']) = self.get_position(), self.get_size()
        WINDOW_FILE.write_text(json.dumps(place), encoding='utf-8')

    def on_close(self, *_):
        GLib.source_remove(self.hello_timer)
        try:
            self.save_place()
        except OSError:
            pass   # not worth keeping the window open for
        # Tell the control server the app is closed: it then stops (Llama Chat's also
        # ejects the model)
        ask_server('api/closing')
        return False   # go on closing


# ---------- Start ----------

def on_activate(application):
    """Runs when the app starts, and when it is started again while it is open: GTK allows one
    running copy for each windowId, and hands the second start to the first."""
    window = application.get_active_window()
    if window:
        window.present_with_time(Gdk.CURRENT_TIME)
        return
    Gtk.Settings.get_default().set_property('gtk-application-prefer-dark-theme', desktop_prefers_dark())
    if not start_server_if_needed():
        dialog = Gtk.MessageDialog(message_type=Gtk.MessageType.ERROR, buttons=Gtk.ButtonsType.OK,
                                   text=f'{APP["title"]} could not start.')
        dialog.format_secondary_text(f'Its control server does not answer. The reason may be in:\n'
                                     f'{DATA_DIR / "control-server.log"}')
        dialog.run()
        dialog.destroy()
        return
    window = AppWindow(application)
    window.show_all()
    window.present()


def main():
    # The name the desktop uses to match the window with its menu entry and icon
    GLib.set_prgname(APP['windowId'])
    Gdk.set_program_class(APP['windowId'])
    application = Gtk.Application(application_id=APP['windowId'])
    application.connect('activate', on_activate)
    application.run(None)


if __name__ == '__main__':
    main()
