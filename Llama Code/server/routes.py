# =====================================================================
#  Llama Code's addresses: what each /api/... address does  (used by server.py)
#
#  Each entry is an address and the function that answers it. The function gets
#  a Request (http_server.py): request.body (the JSON the page sent), request.query
#  (the part after "?") and request.text (the body as text).
#
#  The model addresses are the same as Llama Chat's, so both pages can load a
#  model the same way. Llama Code's model runs on port 8081 ("modelPort").
# =====================================================================

import model_runner
from app_config import MODEL_PORT
from computer import get_computer_memory, get_process_memory
from model_activity import get_model_activity
from model_files import describe_models_folder
from request_log import get_request_history, update_request_log
from settings import page_settings


def status(request):
    answer = model_runner.get_model_status()
    answer['modelPort'] = MODEL_PORT   # the page shows it: coding agents must use this port
    # Working on a request? How full is its context? (model_activity.py)
    answer['activity'] = get_model_activity() if answer['ready'] else None
    return answer


def load_model(request):
    update_request_log()   # a model still running: keep its last answers
    return model_runner.load_model(request)


def unload_model(request):
    update_request_log()   # read the last answers before the model (and its log) goes
    model_runner.stop_model()
    return {'ok': True}


def dashboard(request):
    """Everything the dashboard shows, asked every 2 seconds while the window is open:
    what the model does, the computer's memory, and the last answers."""
    update_request_log()
    answer = model_runner.get_model_status()
    return {
        'running': answer['running'],
        'ready': answer['ready'],
        'model': answer['model'],
        'activity': get_model_activity() if answer['ready'] else None,
        'computer': get_computer_memory(),
        # llama-server's own memory (the part in the computer's memory, not the GPU)
        'modelMemory': get_process_memory(model_runner.MODEL.process.pid) if answer['running'] else 0,
        'requests': get_request_history(),
    }


ROUTES = {
    # The models on this computer, and the helper files (for the speed-up) (model_files.py)
    '/api/models': lambda request: describe_models_folder(),

    # The model: load, eject, status (model_runner.py)
    '/api/status': status,
    '/api/load': load_model,
    '/api/unload': unload_model,
    '/api/log': lambda request: {'log': model_runner.get_log_tail()},

    # Memory and graphics memory now (computer.py): the hint before loading
    '/api/computer': lambda request: get_computer_memory(),
    '/api/dashboard': dashboard,

    # The page's choices (the model, context length...). With a body: save them. (settings.py)
    '/api/pagesettings': page_settings,
}

# Addresses other requests don't have to wait for (none here: see server.py)
SLOW_ROUTES = []

# What to do when the app closes
WHEN_CLOSING = [update_request_log, model_runner.stop_model]
