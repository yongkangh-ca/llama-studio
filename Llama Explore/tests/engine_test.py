# =====================================================================
#  Llama Explore installs and updates llama.cpp: which build it picks from
#  GitHub's list, unpacking and checking it, keeping the build before it, and
#  leaving everything as it was when something is wrong.
#  Without the internet: made-up release lists and small pretend builds.
#
#  Run:  python3 "Llama Explore/tests/engine_test.py"
# =====================================================================

import hashlib
import io
import sys
import tarfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tests'))
from test_helpers import TestStudio, check, finish, wait_until   # noqa: E402


def release(build, *kinds):
    """One release as GitHub's list has it."""
    names = [f'llama-b{build}-bin-{kind}.tar.gz' for kind in kinds]
    names += [f'cudart-llama-b{build}-bin-{kind}.tar.gz' for kind in kinds if 'cuda' in kind]
    return {'tag_name': f'b{build}', 'html_url': '', 'published_at': '', 'assets': [
        {'name': name, 'browser_download_url': f'https://example.invalid/{name}', 'size': 10, 'digest': 'sha256:00'} for name in names]}


def test_picking():
    print('--- Picking a build')
    releases = [release(99, 'ubuntu-x64', 'ubuntu-cuda-13.5-x64'), release(101, 'win-cuda-13.5-x64', 'ubuntu-arm64'),
                release(100, 'ubuntu-x64', 'ubuntu-vulkan-x64', 'ubuntu-cuda-12.4-x64', 'ubuntu-cuda-13.6-x64', 'win-x64')]
    cuda = r'ubuntu-cuda-[\d.]+-x64'

    def picked(*arguments, **options):
        latest = updates.pick_build(releases, *arguments, **options)
        return (latest['build'], latest['kind']) if latest else None

    check('the newest build that has this kind', picked('ubuntu-x64') == (100, 'ubuntu-x64'))
    check('never a Windows build', picked('win-cuda-11-x64') is None and picked(cuda) == (100, 'ubuntu-cuda-13.6-x64'))
    check('the same CUDA version when there is one', picked(cuda, exact_kind='ubuntu-cuda-12.4-x64') == (100, 'ubuntu-cuda-12.4-x64'))
    check('no newer CUDA than the driver knows', picked(cuda, newest_cuda=(13, 5)) == (100, 'ubuntu-cuda-12.4-x64'))
    check('the CUDA files come along', updates.pick_build(releases, cuda)['runtime'] is not None)


def make_archive(file, build, starts=True, extra_name=None):
    """A .tar.gz as GitHub has it: one folder, with a llama-server that only knows its build number."""
    script = f'#!/bin/sh\necho "version: 1.0 (build {build if starts else 1}, commit test)"\n'.encode()
    with tarfile.open(file, 'w:gz') as tar:
        for name in [f'llama-b{build}/llama-server', *([extra_name] if extra_name else [])]:
            entry = tarfile.TarInfo(name)
            entry.size, entry.mode = len(script), 0o755
            tar.addfile(entry, io.BytesIO(script))


def install(build, checksum=None, **archive_options):
    """Installs a pretend build, as the Install button does. Returns how it ended."""
    name = f'llama-b{build}-bin-ubuntu-x64.tar.gz'
    part = updates.WORK_DIR / f'{name}.part'   # downloaded already: curl has nothing left to do
    make_archive(part, build, **archive_options)
    updates.save_setting('engine', {'latest': {
        'build': build, 'kind': 'ubuntu-x64', 'page': '', 'published': '', 'runtime': None,
        'archive': {'name': name, 'url': f'https://example.invalid/{name}', 'size': part.stat().st_size,
                    'sha256': checksum or hashlib.sha256(part.read_bytes()).hexdigest()}}})
    updates.start_update()
    return wait_until(lambda: (progress := updates.get_update_progress())['state'] in ('done', 'failed') and progress)


def installed(studio):
    return sorted(folder.name for folder in studio.bin.iterdir() if folder.is_dir())


def test_installing(studio):
    print('--- Installing')
    check('nothing installed yet', updates.get_status()['current'] is None)
    ended = install(100)
    check('the first build is installed', ended['state'] == 'done' and installed(studio) == ['llama-b100-bin-ubuntu-x64'], str(ended))
    updates.clear_update()
    check('the download is deleted', list(updates.WORK_DIR.iterdir()) == [])
    for build in (101, 102):
        install(build)
        updates.clear_update()
    check('the newest two builds are kept', installed(studio) == ['llama-b101-bin-ubuntu-x64', 'llama-b102-bin-ubuntu-x64'])
    check('the newest is used', updates.get_status()['current']['build'] == 102)


def test_problems(studio):
    print('--- When something is wrong, the old build stays')
    before = installed(studio)
    for what, words, options in (('a wrong checksum', 'damaged', {'checksum': '0' * 64}),
                                 ('a build that does not start', 'did not start properly', {'starts': False}),
                                 ('an archive that writes outside its folder', '', {'extra_name': '../../../escaped'})):
        ended = install(103, **options)
        check(f'{what} is refused', ended['state'] == 'failed' and words in ended['message'], str(ended))
        updates.clear_update()
    check('nothing changed in bin', installed(studio) == before, str(installed(studio)))
    check('nothing was written outside', not list(studio.folder.rglob('escaped')))


def test_linked_build(studio):
    print('--- A build that is only linked into bin')
    real = studio.folder / 'my own llama.cpp'
    real.mkdir()
    (real / 'llama-server').write_text('#!/bin/sh\n')
    (studio.bin / 'llama-b50-bin-ubuntu-x64').symlink_to(real)
    updates.remove_old_engines()
    check('an old one: only the link goes, the real folder stays',
          not (studio.bin / 'llama-b50-bin-ubuntu-x64').exists() and (real / 'llama-server').exists())


with TestStudio() as studio:
    studio.load_server_code('Llama Explore')
    import engine_updates as updates

    updates.find_llama_servers = lambda: []   # a model the user runs has nothing to do with this test
    test_picking()
    test_installing(studio)
    test_problems(studio)
    test_linked_build(studio)

finish()
