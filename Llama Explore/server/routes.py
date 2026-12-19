# =====================================================================
#  Llama Explore's addresses: what each /api/... address does  (used by server.py)
#
#  Each entry is an address and the function that answers it. The function gets
#  a Request (http_server.py): request.body (the JSON the page sent), request.query
#  (the part after "?") and request.text (the body as text).
# =====================================================================

import os

import engine_updates
import hugging_face
import model_downloads
from model_files import describe_models_folder, find_llama_servers


def list_models(request):
    """The models and helper files on this computer. "inUse": the model that runs now, in any app."""
    folder = describe_models_folder()
    # The same file may be known by two paths, when the models folder is a link
    running = {os.path.realpath(server['model']) for server in find_llama_servers() if server['model']}
    folder['inUse'] = next((model['path'] for model in folder['models'] if os.path.realpath(model['path']) in running), None)
    return folder


def search(request):
    body = request.body
    return hugging_face.search_hub(body.get('query'), body.get('sort'), body.get('next'))


def start_download(request):
    body = request.body
    files = [str(file) for file in body.get('files') or []]
    model_downloads.start_download(str(body.get('repo') or ''), str(body.get('version') or ''), files)
    return {'ok': True}


def do(function, *names):
    """An answer that calls a function with values from the body, and then says ok."""
    def answer(request):
        function(*[request.body.get(name) or '' for name in names])
        return {'ok': True}
    return answer


ROUTES = {
    '/api/models': list_models,

    # Hugging Face (hugging_face.py)
    '/api/hub/search': search,
    '/api/hub/versions': lambda request: hugging_face.get_hub_versions(request.body.get('repo') or ''),
    '/api/hub/card': lambda request: hugging_face.get_hub_card(request.body.get('repo') or ''),
    '/api/hub/hardware': lambda request: hugging_face.get_hardware(),

    # Downloads and deleting models (model_downloads.py)
    '/api/downloads': lambda request: {'downloads': model_downloads.list_downloads()},
    '/api/downloads/start': start_download,
    '/api/downloads/pause': do(model_downloads.pause_download, 'id'),
    '/api/downloads/resume': do(model_downloads.resume_download, 'id'),
    '/api/downloads/cancel': do(model_downloads.cancel_download, 'id'),
    '/api/downloads/clear': do(model_downloads.forget_download, 'id'),
    '/api/models/delete': do(model_downloads.delete_model, 'path'),

    # llama.cpp: which build, is there a newer one, installing it (engine.py, engine_updates.py)
    '/api/engine': lambda request: engine_updates.get_status(),
    '/api/engine/check': lambda request: engine_updates.find_update(),
    '/api/engine/due': lambda request: engine_updates.update_when_due(),
    '/api/engine/options': lambda request: engine_updates.save_options(request.body),
    '/api/engine/update': do(engine_updates.start_update),
    '/api/engine/cancel': do(engine_updates.cancel_update),
    '/api/engine/clear': do(engine_updates.clear_update),
}

# These may take long (they ask Hugging Face) and change nothing here, so other
# requests don't wait for them
SLOW_ROUTES = ['/api/hub/search', '/api/hub/versions', '/api/hub/card']

# What to do when the app closes
WHEN_CLOSING = [model_downloads.pause_all_downloads, engine_updates.pause_update]
