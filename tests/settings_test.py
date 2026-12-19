# =====================================================================
#  settings.py (the same in every app): the user's choices are kept in
#  config/settings.json. A damaged file must not stop the app.
#
#  Run:  python3 tests/settings_test.py
# =====================================================================

from test_helpers import TestStudio, check, finish

with TestStudio() as studio:
    server = studio.start('Llama Code')
    file = server.folder / 'config' / 'settings.json'

    check('without a file: no choices yet', server.call('/api/pagesettings').get('settings') in (None, {}))
    server.call('/api/pagesettings', {'model': 'first choice'})
    check('saved in config/settings.json', 'first choice' in file.read_text())
    check('and read again', server.call('/api/pagesettings')['settings']['model'] == 'first choice')

    server.stop()
    server.start()
    check('still there after a restart', server.call('/api/pagesettings')['settings']['model'] == 'first choice')

    file.write_text('{ damaged')
    check('a damaged file: no choices, no crash', server.call('/api/pagesettings').get('settings') in (None, {}))
    server.call('/api/pagesettings', {'model': 'second choice'})
    check('saving works again', server.call('/api/pagesettings')['settings']['model'] == 'second choice')
    check('no temporary file left', [item.name for item in file.parent.iterdir() if 'tmp' in item.name] == [])

finish()
