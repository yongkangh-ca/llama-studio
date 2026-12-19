# =====================================================================
#  The web tools open only public web sites (server/web_pages.py):
#  addresses on this computer or the home network are refused, also when
#  written in a tricky way (IPv4 inside IPv6, VPN ranges...).
#  No server, no model, no internet.
#
#  Run:  python3 "Llama Chat/tests/web_addresses_test.py"
# =====================================================================

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tests'))
from test_helpers import TestStudio, check, check_error, finish   # noqa: E402

NOT_PUBLIC = ['127.0.0.1', '10.1.2.3', '172.16.0.1', '172.31.255.255', '192.168.1.1', '169.254.169.254',
              '100.64.0.1', '100.127.255.255', '0.0.0.0', '255.255.255.255', '224.0.0.1',
              '::1', '::', '::ffff:127.0.0.1', '::ffff:192.168.1.1', 'fd12:3456::1', 'fe80::1', 'fe80::1%eth0', 'ff02::1']
PUBLIC = ['8.8.8.8', '1.1.1.1', '172.15.0.1', '172.32.0.1', '100.63.0.1', '100.128.0.1', '::ffff:8.8.8.8', '2606:4700::1111']
# 2130706433 and 0x7f.1 are other ways to write 127.0.0.1
REFUSED_URLS = ['http://localhost:8787/api/quit', 'http://127.0.0.1/', 'http://[::ffff:127.0.0.1]/', 'http://[::1]:8787/',
                'http://2130706433/', 'http://0x7f.1/', 'https://192.168.1.1/', 'http://user@127.0.0.1/']
NOT_WEB_URLS = ['file:///etc/passwd', 'ftp://example.com/', 'javascript:alert(1)', '', 'http://', 'http://[bad/']

with TestStudio() as studio:
    studio.load_server_code('Llama Chat')
    import web_pages

    for address in NOT_PUBLIC:
        check(f'{address} is refused', web_pages.is_non_public(address))
    for address in PUBLIC:
        check(f'{address} is allowed', not web_pages.is_non_public(address))
    for url in REFUSED_URLS:
        check_error(f'{url} is refused', web_pages.get_web_page(url), 'Only public web sites')
    for url in NOT_WEB_URLS:
        check_error(f'"{url}" is not a web address', web_pages.get_web_page(url), 'Not a web address')

    print('--- The request goes to the address that was checked')
    connected_to = []
    web_pages.socket.create_connection = lambda address, **_: connected_to.append(address)
    connection = web_pages.open_connection('http://some.site:8000/page', '93.184.215.14')
    check('to the checked IP address, not asked by name again', connected_to == [('93.184.215.14', 8000)], str(connected_to))
    check('and the site still hears its name', connection.host == 'some.site')

finish()
