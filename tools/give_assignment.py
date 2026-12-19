# =====================================================================
#  Gives an assignment to the model loaded in Llama Code (port 8081) and keeps
#  a log the user can read: one file per assignment in Llama Code/logs/
#  (<date>-<name>.md) with the task, the answer and, later, the review.
#  For AI helpers (the skill .claude/skills/local-model-helper). It never
#  loads, ejects or changes a model: the user loads one in Llama Code.
#
#  Run (from the Llama Studio folder):
#    python3 tools/give_assignment.py --check
#        is a model loaded? Prints its name and context length.
#    python3 tools/give_assignment.py --name format-size --task-file task.md
#        sends the task (a UTF-8 text file), prints the answer and writes the log.
#        Prints the log's name for the review.
#    python3 tools/give_assignment.py --log 2026-12-15-1710-format-size.md --review-file review.md
#        adds your review to that log.
#  More: --think (let the model think first: better, slower; small models may think
#  until --max-tokens and write nothing), --max-tokens 4096, --timeout-minutes 15.
#
#  Exit codes: 0 done, 2 no model loaded, 1 another error (also: no answer text).
# =====================================================================

import argparse
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime
from pathlib import Path

STUDIO_DIR = Path(__file__).resolve().parent.parent
# Tests use another address and log folder, so they never mix with the real ones
MODEL_PORT = json.loads((STUDIO_DIR / 'Llama Code' / 'config' / 'app.json').read_text())['modelPort']
BASE_URL = os.environ.get('ASSIGNMENT_MODEL_URL') or f'http://127.0.0.1:{MODEL_PORT}'
LOG_DIR = Path(os.environ.get('ASSIGNMENT_LOG_DIR') or STUDIO_DIR / 'Llama Code' / 'logs')

EXIT_NO_MODEL = 2
QUICK_TIMEOUT_SECONDS = 5


def ask_model(path, body=None, timeout=QUICK_TIMEOUT_SECONDS):
    """One request to llama-server. Returns its JSON answer."""
    request = urllib.request.Request(BASE_URL + path, headers={'Content-Type': 'application/json'},
                                     data=json.dumps(body).encode() if body else None)
    try:
        with urllib.request.urlopen(request, timeout=timeout) as answer:
            return json.load(answer)
    except urllib.error.HTTPError as error:
        # llama-server says why in the body, e.g. "the request exceeds the available context"
        raise OSError(f'{error} {error.read().decode(errors="replace")}') from None


def add_review(log_name, review_file):
    log_file = LOG_DIR / Path(log_name).name if log_name else None
    if not log_file or not log_file.is_file():
        sys.exit(f'Give --log: the log name the assignment printed (in {LOG_DIR}).')
    with open(log_file, 'a', encoding='utf-8') as log:
        log.write(f'\n## Review (by Claude)\n\n{Path(review_file).read_text(encoding="utf-8").strip()}\n')
    print(f'Review added: {log_file}')


def find_model():
    """The loaded model's name and context length. Stops the program when there is none."""
    try:
        ask_model('/health')   # answers 200 only when the model is ready
        props = ask_model('/props')
    except (OSError, ValueError):
        print(f'NO MODEL: nothing answers on {BASE_URL}. Ask the user to load a model in Llama Code.')
        sys.exit(EXIT_NO_MODEL)
    return Path(props['model_path']).name, int(props['default_generation_settings']['n_ctx'])


def guess_tokens(text):
    """A rough size: about 3 characters per token for code and English, but about one
    token per character for other scripts (Chinese, for example)."""
    other_characters = len(re.findall(r'[^\x00-\x7f]', text))
    return (len(text) - other_characters) // 3 + other_characters


def give_assignment(name, task, model, choices):
    started_at = datetime.now()
    log_name = f'{started_at:%Y-%m-%d-%H%M}-{name}.md'

    # The log is written in every case, so a failed assignment can be read too
    def write_log(result, answer_text):
        LOG_DIR.mkdir(parents=True, exist_ok=True)
        (LOG_DIR / log_name).write_text(
            f'# {name}\n\n- Given: {started_at:%Y-%m-%d %H:%M}\n- Model: {model}\n- Result: {result}\n\n'
            f'## Task\n\n{task.strip()}\n\n## Answer\n\n{answer_text.strip()}\n', encoding='utf-8')

    start = time.monotonic()
    try:
        answer = ask_model('/v1/chat/completions', {
            'messages': [{'role': 'user', 'content': task}],
            'max_tokens': choices.max_tokens,
            'temperature': 0.2,   # low: the same task should get much the same answer
            'chat_template_kwargs': {'enable_thinking': choices.think},
        }, timeout=choices.timeout_minutes * 60)
    except (OSError, ValueError) as error:
        write_log('failed', f'(no answer: {error})')
        sys.exit(f'FAILED: {error}\nLog: {log_name}')

    message, why = answer['choices'][0]['message'], answer['choices'][0]['finish_reason']
    written = answer['usage']['completion_tokens']
    numbers = (f'read {answer["usage"]["prompt_tokens"]} tokens, wrote {written} in '
               f'{time.monotonic() - start:.1f} s, stopped because: {why}')

    # With --think the model can spend every token on thinking.
    # Say so instead of taking an empty answer as done.
    text = message.get('content') or ''
    if not text.strip():
        problem = f'the model wrote nothing ({numbers}).'
        if message.get('reasoning_content'):
            problem = f'the model only thought ({written} tokens). Try without --think, or a bigger --max-tokens.'
        write_log(f'no answer ({numbers})', f'(no answer: {problem})')
        sys.exit(f'NO ANSWER: {problem}\nLog: {log_name}')

    write_log(numbers, text)
    print(f'--- Answer\n{text}\n---\n{numbers[0].upper() + numbers[1:]}')
    if why == 'length':
        print('WARNING: the answer was cut off. Give a bigger --max-tokens or a smaller task.')
    print(f'Log: {log_name}  (add the review: --log {log_name} --review-file review.md)')


def read_choices():
    parser = argparse.ArgumentParser(description='Gives an assignment to the model loaded in Llama Code.')
    parser.add_argument('--check', action='store_true', help='only look if a model is loaded')
    parser.add_argument('--name', default='', help='small letters, digits and "-", e.g. format-size')
    parser.add_argument('--task-file', help='the assignment, a UTF-8 text file')
    parser.add_argument('--log', help='the log to add a review to')
    parser.add_argument('--review-file', help='the review, a UTF-8 text file')
    parser.add_argument('--think', action='store_true', help='let the model think first')
    parser.add_argument('--max-tokens', type=int, default=4096)
    parser.add_argument('--timeout-minutes', type=int, default=15)
    return parser.parse_args()


def main():
    choices = read_choices()
    if choices.review_file:
        add_review(choices.log, choices.review_file)
        return

    model, context_size = find_model()
    print(f'Model: {model}, context {context_size} tokens')
    if choices.check:
        return

    if not re.fullmatch(r'[a-z0-9-]+', choices.name):
        sys.exit('Give --name: small letters, digits and "-" only, e.g. format-size.')
    if not choices.task_file:
        sys.exit('Give --task-file: the assignment, a UTF-8 text file.')
    task = Path(choices.task_file).read_text(encoding='utf-8')
    task_tokens = guess_tokens(task)
    if task_tokens + choices.max_tokens > context_size:
        sys.exit(f'TOO BIG: the task is about {task_tokens} tokens, plus {choices.max_tokens} for the answer, '
                 f'but the context is {context_size}. Make the task smaller.')
    give_assignment(choices.name, task, model, choices)


main()
