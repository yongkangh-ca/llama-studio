# =====================================================================
#  "Does it fit this PC?" in Llama Explore: an n-gram table that several versions
#  share stays on the drive, so it must not count as memory.
#  Without the internet: Hugging Face's answers are made up.
#
#  Run:  python3 "Llama Explore/tests/fit_test.py"
# =====================================================================

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tests'))
from test_helpers import TestStudio, check, finish   # noqa: E402

GB = 1024 ** 3


def hub_file(path, size_in_gb, checksum):
    return {'path': path, 'size': size_in_gb * GB, 'lfs': {'oid': checksum}}


def two_parts(version, size_in_gb, checksum, second_size_in_gb, second_checksum):
    return [hub_file(f'{version}/M-{version}-00001-of-00002.gguf', size_in_gb, checksum),
            hub_file(f'{version}/M-{version}-00002-of-00002.gguf', second_size_in_gb, second_checksum)]


with TestStudio() as studio:
    studio.load_server_code('Llama Explore')
    import hugging_face

    # A computer with 8 GB graphics memory and 16 GB memory
    hugging_face.get_hardware = lambda: {'vram': 8 * GB, 'ram': 16 * GB}
    hugging_face.ask_hub = lambda path: ('{"id": "maker/M-GGUF"}', {})

    def versions_of(files):
        hugging_face.list_hub_files = lambda repo: files
        return {version['name']: version for version in hugging_face.get_hub_versions('maker/M-GGUF')['versions']}

    found = versions_of([*two_parts('Q3', 16, 'a', 11, 'table'), *two_parts('Q4', 30, 'b', 11, 'table')])
    check('a shared table does not count: Q3 runs', found['M-Q3']['fit'] == 'partial' and found['M-Q3']['onDrive'] == 11 * GB)
    check('the whole size is still shown (for the download)', found['M-Q3']['size'] == 27 * GB)
    check('a model that is too big without the table stays too big', found['M-Q4']['fit'] == 'toobig')

    found = versions_of([*two_parts('Q3', 16, 'a', 11, 'b'), *two_parts('Q4', 20, 'c', 11, 'd')])
    check('normal parts all count', found['M-Q3']['fit'] == 'toobig' and found['M-Q3']['onDrive'] == 0)

    found = versions_of([*two_parts('Q3', 16, 'a', 11, 'b'), *two_parts('Copy', 16, 'a', 11, 'b')])
    check('the same model twice: all its parts count', found['M-Q3']['onDrive'] == 0 and found['M-Q3']['fit'] == 'toobig')

finish()
