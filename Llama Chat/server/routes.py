# =====================================================================
#  Llama Chat's addresses: what each /api/... address does  (used by server.py)
#
#  Each entry is an address and the function that answers it. The function gets
#  a Request (http_server.py): request.body (the JSON the page sent), request.query
#  (the part after "?") and request.text (the body as text).
# =====================================================================

import chats
import model_runner
import project_files
import projects
import web_pages
from file_names import open_folder
from http_server import JsonText
from model_files import describe_models_folder
from settings import page_settings

OK = {'ok': True}


def unload_model(request):
    model_runner.stop_model()
    return OK


def save_chat(request):
    return {'file': chats.save_chat(request.query.get('name'), request.query.get('old'), request.text)}


def delete_chat(request):
    chats.delete_chat(request.body.get('file'))
    return OK


def open_chats_folder(request):
    open_folder(chats.CHATS_DIR)
    return OK


def delete_project(request):
    projects.delete_project(request.body.get('name'))
    return OK


def open_project_folder(request):
    open_folder(projects.project_path(request.body.get('name')))
    return OK


def upload_project_file(request):
    body = request.body
    return {'name': projects.save_project_file(body.get('project'), body.get('name'), body.get('base64'))}


ROUTES = {
    # The models on this computer, and the helper files (for the speed-up) (model_files.py)
    '/api/models': lambda request: describe_models_folder(),

    # The model: load, eject, status (model_runner.py)
    '/api/status': lambda request: model_runner.get_model_status(),
    '/api/load': model_runner.load_model,
    '/api/unload': unload_model,
    '/api/log': lambda request: {'log': model_runner.get_log_tail()},

    # Chats: one file each in data/chats (chats.py)
    '/api/chats': lambda request: {'files': chats.list_chat_files()},
    '/api/chats/read': lambda request: JsonText(chats.read_chat(request.query.get('file'))),
    '/api/chats/save': save_chat,
    '/api/chats/delete': delete_chat,
    '/api/chats/folder': open_chats_folder,

    # The Settings window and the toggles. With a body: save them. (settings.py)
    '/api/pagesettings': page_settings,

    # Projects: a folder of files shared by a group of chats, in Llama Chat/Projects (projects.py)
    '/api/projects': lambda request: {'projects': projects.list_projects()},
    '/api/projects/create': lambda request: {'name': projects.create_project(request.body.get('name'))},
    '/api/projects/delete': delete_project,
    '/api/projects/upload': upload_project_file,
    '/api/projects/folder': open_project_folder,

    # The model's tools: web pages (web_pages.py) and the files of the chat's project (project_files.py)
    '/api/fetch': lambda request: web_pages.get_web_page(request.body.get('url'), request.body.get('form')),
    '/api/files/list': lambda request: project_files.list_folder(request.body.get('path'), request.body.get('project')),
    '/api/files/read': lambda request: project_files.read_file(request.body.get('path'), request.body.get('project')),
}

# These may take long (they ask other web sites) and change nothing here, so other
# requests don't wait for them
SLOW_ROUTES = ['/api/fetch']

# What to do when the app closes
WHEN_CLOSING = [model_runner.stop_model]
