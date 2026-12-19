# =====================================================================
#  Llama Explore's server files: deleting models (only what belongs to the
#  model, never outside the models folder), and downloading: the checks before
#  it starts, the download program itself, pausing, cancelling.
#  Without the internet: the files are "downloaded" already (as .part files),
#  and Hugging Face's answers are made up.
#
#  Run:  python3 "Llama Explore/tests/models_test.py"
# =====================================================================

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tests'))
from test_helpers import TestStudio, check, finish, wait_until   # noqa: E402

HUB_FILES = [{'path': 'Tiny-Q4_0.gguf', 'size': 1000}, {'path': 'Tiny-Q8_0-00001-of-00002.gguf', 'size': 1000},
             {'path': 'Tiny-Q8_0-00002-of-00002.gguf', 'size': 1000}, {'path': 'Huge-Q4_0.gguf', 'size': 10 ** 18},
             {'path': 'mmproj-F16.gguf', 'size': 500}, {'path': 'mtp/mtp-Tiny-Q8_0.gguf', 'size': 300}]


def refuses(function, *arguments):
    """The error message of a call that must be refused ('' when it was not)."""
    try:
        function(*arguments)
        return ''
    except UserError as error:
        return str(error)


def test_deleting(studio):
    print('--- Deleting')
    q2 = [studio.add_model(f'maker/Split-GGUF/Split-Q2-0000{part}-of-00002.gguf') for part in (1, 2)]
    q4 = studio.add_model('maker/Split-GGUF/Split-Q4_0.gguf')
    table = studio.add_model('maker/Split-GGUF/ngram/Split-ngram-BF16.gguf')
    vision = studio.add_model('maker/Split-GGUF/mmproj-F16.gguf')
    downloads.delete_model(str(q2[0]))
    check('all parts go, the other version stays', not any(file.exists() for file in q2) and q4.exists() and vision.exists())
    downloads.delete_model(str(q4))
    check('the n-gram table stays: it is big, and serves every version', table.exists())
    downloads.delete_model(str(table))
    check('after the last file the folder goes, and the empty author folder', not (studio.models / 'maker').exists())

    outside = studio.folder / 'outside.gguf'
    outside.write_text('x')
    for path in (outside, studio.models / '..' / 'outside.gguf', studio.models, '', 'outside.gguf'):
        check(f'refused: "{path}"', 'inside the models folder' in refuses(downloads.delete_model, str(path)))
    check('nothing outside was deleted', outside.exists())

    elsewhere = studio.folder / 'elsewhere'
    elsewhere.mkdir()
    (elsewhere / 'Linked-Q4_0.gguf').write_text('x')
    (elsewhere / 'notes.txt').write_text('mine')
    (studio.models / 'linked').mkdir()
    (studio.models / 'linked' / 'Linked-GGUF').symlink_to(elsewhere)
    downloads.delete_model(str(studio.models / 'linked' / 'Linked-GGUF' / 'Linked-Q4_0.gguf'))
    check('in a linked folder only the model goes', (elsewhere / 'notes.txt').exists())


def test_refused_downloads():
    print('--- Downloads that are refused')
    check('a strange model name', 'Not a model name' in refuses(downloads.start_download, '../x', 'Q4_0', ['Tiny-Q4_0.gguf']))
    for path in ('../Tiny-Q4_0.gguf', '/etc/x.gguf', 'setup.exe', 'a\\b.gguf'):
        check(f'the file {path}', 'Not a model file' in refuses(downloads.start_download, 'maker/Tiny-GGUF', 'Q4_0', [path]))
    check('a file that is not on Hugging Face', 'not found' in refuses(downloads.start_download, 'maker/Tiny-GGUF', 'Q5', ['Tiny-Q5.gguf']))
    check('more than fits on the drive', 'Not enough room' in refuses(downloads.start_download, 'maker/Tiny-GGUF', 'Q4', ['Huge-Q4_0.gguf']))


def prepare_parts(folder, files):
    """Puts the whole content in place as .part files, so curl has nothing left to do."""
    folder.mkdir(parents=True, exist_ok=True)
    for name, size in files.items():
        (folder / f'{name}.part').write_bytes(b'x' * size)


def wait_done(version):
    return wait_until(lambda: next((item for item in downloads.list_downloads()
                                    if item['version'] == version and item['state'] in ('done', 'failed')), None))


def test_download(studio):
    print('--- A download')
    folder = studio.models / 'maker' / 'Tiny-GGUF'
    parts = {'Tiny-Q8_0-00001-of-00002.gguf': 1000, 'Tiny-Q8_0-00002-of-00002.gguf': 1000}
    prepare_parts(folder, {**parts, 'mmproj-F16.gguf': 500})
    downloads.start_download('maker/Tiny-GGUF', 'Q8_0', list(parts))
    finished = wait_done('Q8_0')
    check('it finishes', finished and finished['state'] == 'done' and finished['done'] == finished['total'] == 2500, str(finished))
    check('both parts and the vision file are there', all((folder / name).is_file() for name in [*parts, 'mmproj-F16.gguf']))

    helper_folder = studio.models / 'maker' / 'helper' / 'Tiny-GGUF'
    prepare_parts(helper_folder, {'mtp-Tiny-Q8_0.gguf': 300})
    downloads.start_download('maker/Tiny-GGUF', 'mtp', ['mtp/mtp-Tiny-Q8_0.gguf'])
    check('a helper file goes to the helper folder', wait_done('mtp') and (helper_folder / 'mtp-Tiny-Q8_0.gguf').is_file())

    downloads.delete_model(str(folder / 'Tiny-Q8_0-00001-of-00002.gguf'))
    check('a deleted model leaves the download list', all(item['version'] != 'Q8_0' for item in downloads.list_downloads()))


def test_pause_and_cancel(studio):
    print('--- Pausing and cancelling')
    # A pretend job that never ends, in the place of the real download program
    (downloads.background_job.JOBS_DIR / 'download_model.py').write_text('import time\ntime.sleep(600)\n')
    folder = studio.models / 'maker' / 'Tiny-GGUF'
    prepare_parts(folder, {'Tiny-Q4_0.gguf': 400})
    downloads.start_download('maker/Tiny-GGUF', 'Q4_0', ['Tiny-Q4_0.gguf'])

    def current():
        return next(item for item in downloads.list_downloads() if item['version'] == 'Q4_0')

    check('it is downloading, 400 bytes done', current()['state'] == 'downloading' and current()['done'] == 400, str(current()))
    check('the same version twice is refused',
          'already in the download list' in refuses(downloads.start_download, 'maker/Tiny-GGUF', 'Q4_0', ['Tiny-Q4_0.gguf']))
    downloads.pause_all_downloads()
    check('closing the app pauses it', current()['state'] == 'paused')
    check('what was downloaded is kept', (folder / 'Tiny-Q4_0.gguf.part').stat().st_size == 400)
    downloads.resume_download(current()['id'])
    check('it continues', current()['state'] == 'downloading')
    downloads.cancel_download(current()['id'])
    check('cancelling removes it and its files', not (folder / 'Tiny-Q4_0.gguf.part').exists()
          and all(item['version'] != 'Q4_0' for item in downloads.list_downloads()))


with TestStudio() as studio:
    studio.load_server_code('Llama Explore')
    import model_downloads as downloads
    from http_server import UserError

    downloads.list_hub_files = lambda repo: HUB_FILES
    test_deleting(studio)
    test_refused_downloads()
    test_download(studio)
    test_pause_and_cancel(studio)

finish()
