# =====================================================================
#  Every app's control server starts, serves its page with the security
#  rules, refuses /api/ calls that do not come from its page, and stops.
#
#  Run:  python3 tests/servers_test.py
# =====================================================================

import http.client
import json

from test_helpers import APP_NAMES, TestStudio, check, check_error, finish, wait_until

PAGE_HEADER = {'X-Llama-Studio': '1'}


def ask_raw(server, path, method='GET', headers=None):
    """The status of a request sent exactly as written (urllib would tidy the path and Host)."""
    connection = http.client.HTTPConnection('127.0.0.1', server.port, timeout=10)
    connection.request(method, path, headers=headers or {})
    status = connection.getresponse().status
    connection.close()
    return status


def check_page(app_name, server):
    status, headers, text = server.get('/')
    check('serves its page', status == 200 and f'<title>{app_name}</title>' in text)
    check('sends a Content-Security-Policy', 'default-src' in (headers['Content-Security-Policy'] or ''))
    check('the page gets its JavaScript', server.get('/js/main.js')[0] == 200)


def check_refusals(server):
    check('refuses /api/ without the header', ask_raw(server, '/api/models', 'POST') == 403)
    check('refuses another web site (Origin)',
          ask_raw(server, '/api/models', 'POST', {**PAGE_HEADER, 'Origin': 'https://evil.example'}) == 403)
    check('refuses another host name (DNS rebinding)',
          ask_raw(server, '/api/models', 'POST', {**PAGE_HEADER, 'Host': 'evil.example'}) in (400, 403))
    for climb in ('/../config/app.json', '/..%2fconfig%2fapp.json', '/css/..%2f..%2fconfig%2fapp.json',
                  '/%2fetc%2fpasswd', '//etc/passwd', '/..%5cconfig%5capp.json'):
        check(f'refuses {climb}', ask_raw(server, climb) in (400, 403, 404))


def check_config(studio, server):
    config = server.call('/api/config')
    limits_file = server.folder / 'config' / 'limits.json'
    limits = json.loads(limits_file.read_text())
    about = limits.pop('_about', {})
    check('/api/config has its port and the numbers of limits.json',
          config['port'] == server.port and all(config['limits'].get(name) == value for name, value in limits.items()))
    check('limits.json explains every number in "_about"', all(about.get(name) for name in limits))
    models = server.call('/api/models')
    check('finds the models folder through config/app.json', models.get('dir') == str(studio.models), str(models))


def check_loading_outside(server):
    """Only a model from the models folder may be loaded."""
    outside = server.folder.parent / 'outside.gguf'
    outside.write_bytes(b'x')
    models = server.folder.parent / 'models'
    for path in ('/etc/passwd', outside, models / '..' / 'outside.gguf', models, ''):
        check_error(f'refuses to load "{path}"',
                    server.call('/api/load', {'model': str(path), 'ctx': 4096}), 'models folder')


with TestStudio() as studio:
    for app_name in APP_NAMES:
        print(f'--- {app_name}')
        server = studio.start(app_name)
        check_page(app_name, server)
        check_refusals(server)
        check_config(studio, server)
        check('an unknown address is not found', ask_raw(server, '/api/nothing', 'POST', PAGE_HEADER) == 404)
        if 'modelPort' in server.app and app_name != 'Llama Explore':
            check_loading_outside(server)
        server.call('/api/quit')
        check('stops when asked', wait_until(lambda: not server.is_running()))

finish()
