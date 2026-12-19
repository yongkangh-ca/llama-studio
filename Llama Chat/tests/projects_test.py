# =====================================================================
#  Projects and chats in Llama Chat's control server: making a project,
#  saving files into it (safe names, never replacing a file, the size limit),
#  reading its files and nothing outside it, deleting it (to the trash), and
#  saving, renaming and reading chats.
#
#  Run:  python3 "Llama Chat/tests/projects_test.py"
# =====================================================================

import base64
import json
import sys
from pathlib import Path
from urllib.parse import quote

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tests'))
from test_helpers import TestStudio, check, check_error, finish   # noqa: E402

LONG_CHINESE_NAME = '\u4e2d' * 120   # 360 bytes: more than Linux allows in a file name (255)
MB = 1024 ** 2


def upload(server, project, name, text):
    content = base64.b64encode(text if isinstance(text, bytes) else text.encode()).decode()
    return server.call('/api/projects/upload', {'project': project, 'name': name, 'base64': content})


def read(server, project, path):
    return server.call('/api/files/read', {'project': project, 'path': str(path)}, raw=True).decode()


def test_making(server, projects):
    print('--- Making projects')
    check('a project is made', server.call('/api/projects/create', {'name': 'Biology'}).get('name') == 'Biology'
          and (projects / 'Biology').is_dir())
    check_error('the same name twice is refused', server.call('/api/projects/create', {'name': 'Biology'}), 'already exists')
    other = server.call('/api/projects/create', {'name': 'Other/..\\x?'}).get('name')
    check('an unsafe name is made safe', other == 'Other-..-x-', str(other))
    check_error('an empty name is refused', server.call('/api/projects/create', {'name': '  '}), 'name')
    check_error('".." is refused', server.call('/api/projects/create', {'name': '..'}), 'name')
    listed = {project['name']: project for project in server.call('/api/projects')['projects']}
    check('the list has both, with their file count', listed['Biology']['files'] == 0 and other in listed)
    return other


def test_uploading(server, projects):
    print('--- Saving files into a project')
    check('a file is saved', upload(server, 'Biology', 'notes.txt', 'first notes').get('name') == 'notes.txt')
    check('the same name never replaces a file', upload(server, 'Biology', 'notes.txt', 'second').get('name') == 'notes (2).txt')
    check('the first file is unchanged', (projects / 'Biology' / 'notes.txt').read_text() == 'first notes')
    for path in ('../../escape.txt', '..\\..\\escape.txt', '/tmp/escape.txt'):
        saved = upload(server, 'Biology', path, 'x').get('name', '')
        check(f'{path} stays in the project', saved.startswith('escape') and (projects / 'Biology' / saved).is_file(), saved)
        (projects / 'Biology' / saved).unlink()
    long_name = upload(server, 'Biology', LONG_CHINESE_NAME + '.txt', 'x').get('name', '')
    check('a long Chinese name is cut, and keeps its ending', long_name.endswith('\u4e2d.txt') and len(long_name.encode()) < 255)
    (projects / 'Biology' / long_name).unlink()
    check_error('no real project: refused', upload(server, '..', 'x.txt', 'x'), 'Not a project name')
    check_error('over 30 MB: refused', upload(server, 'Biology', 'big.bin', bytes(31 * MB)), 'Too big')


def test_reading(server, projects, other):
    print('--- Reading the files of a project')
    project = projects / 'Biology'
    (project / 'week 1').mkdir()
    (project / 'week 1' / 'slides.txt').write_text('week one')
    (projects / other / 'secret.txt').write_text('other project')
    (project / 'link.txt').symlink_to('/etc/passwd')
    (project / 'linked folder').symlink_to('/etc')

    names = [entry['name'] for entry in server.call('/api/files/list', {'project': 'Biology', 'path': ''})['entries']]
    check('no path lists the project folder', {'notes.txt', 'week 1'} <= set(names), str(names))
    inside = server.call('/api/files/list', {'project': 'Biology', 'path': 'week 1'})['entries']
    check('a folder inside can be listed', [entry['name'] for entry in inside] == ['slides.txt'])
    check('a file inside can be read', read(server, 'Biology', 'week 1/slides.txt') == 'week one')
    check('also by its full path', read(server, 'Biology', project / 'notes.txt') == 'first notes')
    for path in (f'../{other}/secret.txt', projects / other / 'secret.txt', '/etc/passwd', '../../config/app.json',
                 'week 1/../../../config/app.json', 'link.txt', 'linked folder/passwd', 'notes.txt\0'):
        answer = server.call('/api/files/read', {'project': 'Biology', 'path': str(path)})
        check_error(f'refused: {str(path)!r}', answer, 'Not allowed')
    check_error('a linked folder is not listed', server.call('/api/files/list', {'project': 'Biology', 'path': 'linked folder'}), 'Not allowed')
    check_error('a chat without a project reads nothing', server.call('/api/files/list', {'project': '', 'path': ''}), 'Not a project name')


def test_deleting(studio, server, projects, other):
    print('--- Deleting a project')
    check('it answers ok', server.call('/api/projects/delete', {'name': 'Biology'}).get('ok') is True)
    check('its folder is gone', not (projects / 'Biology').exists())
    check('it is in the trash, not lost', (studio.trash / 'Biology' / 'notes.txt').is_file())
    check_error('its files can no longer be read', server.call('/api/files/list', {'project': 'Biology'}), 'no project named')
    check('the other project is still there', (projects / other / 'secret.txt').is_file())


def test_chats(server):
    print('--- Chats')
    chats = server.folder / 'data' / 'chats'

    def save(name, old='', title='Trip'):
        text = json.dumps({'title': title, 'msgs': []}, ensure_ascii=False)
        return server.call(f'/api/chats/save?name={quote(name)}&old={quote(old)}', text.encode())

    first = save('2026-01-01 Trip').get('file', '')
    check('a chat is saved', (chats / first).is_file(), first)
    check('and read back', server.call(f'/api/chats/read?file={quote(first)}').get('title') == 'Trip')
    second = save('2026-01-01 Trip to Rome', first).get('file', '')
    check('a new title renames its file', (chats / second).is_file() and not (chats / first).exists(), second)
    long = save('2026-01-01 ' + LONG_CHINESE_NAME, title=LONG_CHINESE_NAME)
    check('a long Chinese title works', (chats / long.get('file', 'nothing')).is_file(), str(long))
    check('the list has both', len(server.call('/api/chats')['files']) == 2)
    for name in ('../../config/app.json', '/etc/passwd', '..', 'x.txt'):
        answer = server.call(f'/api/chats/read?file={quote(name)}')
        check(f'refused: {name}', bool(answer.get('error')), str(answer)[:100])
    server.call('/api/chats/delete', {'file': second})
    check('a deleted chat is gone', not (chats / second).exists())


with TestStudio() as studio:
    server = studio.start('Llama Chat')
    projects = server.folder / 'Projects'
    other = test_making(server, projects)
    test_uploading(server, projects)
    test_reading(server, projects, other)
    test_deleting(studio, server, projects, other)
    test_chats(server)

finish()
