# =====================================================================
#  model_activity: what the loaded model is doing right now
#
#  Asks llama-server's /slots address. A "slot" is one conversation the model
#  can work on. llama-server opens 4 by default; they share one context (its
#  memory for conversations), and a request (from a coding agent, for example) goes to
#  any of them. So all slots are looked at: the one working now, or else the
#  one that worked last.
# =====================================================================

import json
import urllib.request

from app_config import MODEL_PORT

TIMEOUT_SECONDS = 0.8   # the page asks every 2 seconds: never wait long


def get_model_activity():
    """{ working, phase, contextUsed, contextSize, written }, or None if llama-server
    does not answer (still loading, or not running).
      phase        'reading' (the request) or 'writing' (the answer) while working; '' when idle
      contextUsed  tokens of the current (or last) conversation: the request, and the answer so far
      written      tokens written so far for the request being worked on"""
    try:
        with urllib.request.urlopen(f'http://127.0.0.1:{MODEL_PORT}/slots', timeout=TIMEOUT_SECONDS) as answer:
            slots = json.load(answer)
    except (OSError, ValueError):
        return None
    if not isinstance(slots, list) or not slots:
        return None

    # The slot working now; else the one with the newest task (a higher task number is newer)
    working_slots = [slot for slot in slots if slot.get('is_processing')]
    slot = working_slots[0] if working_slots else max(slots, key=lambda one: one.get('id_task') or -1)

    next_token = slot.get('next_token') or {}
    if isinstance(next_token, list):
        next_token = next_token[0]
    written = int(next_token.get('n_decoded') or 0)
    is_working = bool(slot.get('is_processing'))
    phase = ''
    if is_working:
        phase = 'writing' if written > 0 else 'reading'
    return {
        'working': is_working,
        'phase': phase,
        'contextUsed': int(slot.get('n_prompt_tokens') or 0) + (written if is_working else 0),
        'contextSize': int(slot.get('n_ctx') or 0),
        'written': written,
    }
