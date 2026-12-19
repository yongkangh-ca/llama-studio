# =====================================================================
#  request_log: the history of requests the model answered
#
#  llama-server writes a few lines into its log (data/server.log) for every
#  request it answers, for example:
#
#    0.12.191.088 I slot launch_slot_: id  0 | task 12 | processing task
#    0.12.434.543 I slot print_timing: id  0 | task 12 | prompt eval time =   81.19 ms /     4 tokens (...)
#    0.12.434.548 I slot print_timing: id  0 | task 12 |        eval time =  162.24 ms /     8 tokens (...)
#    0.12.434.549 I slot print_timing: id  0 | task 12 |       total time =  243.43 ms /    12 tokens
#    0.12.434.582 I slot      release: id  0 | task 12 | stop processing: n_tokens = 1243, ...
#
#  The time at the start of a line is minutes.seconds.milliseconds.microseconds
#  since llama-server started. "prompt eval" is reading the request (only the
#  tokens not taken from the cache), "eval" is writing the answer.
#
#  update_request_log reads the lines added since last time and keeps the last
#  50 requests in data/requests.json, so the dashboard can show them, also
#  after the model was ejected. It must run before the model is stopped
#  (the log is started again with the next model): the eject address and
#  WHEN_CLOSING in routes.py call it first.
# =====================================================================

import json
import re
from datetime import timedelta

import model_runner
from app_config import DATA_DIR, get_limit
from settings import write_file_safely

REQUESTS_FILE = DATA_DIR / 'requests.json'

STARTED = re.compile(r'\| task (\d+) \| processing task')
TASK_LINE = re.compile(r'(\d+)\.(\d+)\.(\d+)\.\d+ .*\| task (\d+) \|(.*)')
# The speed is llama-server's own number at the end of the line ("... tokens per second")
READING = re.compile(r'prompt eval time =\s*[\d.]+ ms /\s*(\d+) tokens.*?([\d.]+) tokens per second')
WRITING = re.compile(r'^\s*eval time =\s*[\d.]+ ms /\s*(\d+) tokens.*?([\d.]+) tokens per second')
TOTAL = re.compile(r'total time =\s*([\d.]+) ms')
RELEASED = re.compile(r'stop processing: n_tokens = (\d+)')


class LogReader:
    """Where reading stopped in the log of one llama-server."""

    def __init__(self, process_id=None):
        self.process_id = process_id
        self.offset = 0          # bytes read so far
        self.unfinished = b''    # a line cut in half at the end
        self.tasks = {}          # requests seen but not finished yet


_reader = LogReader()


def update_request_log():
    global _reader
    model = model_runner.MODEL
    if not model.process:
        return
    if _reader.process_id != model.process.pid:
        _reader = LogReader(model.process.pid)   # a new llama-server: its log starts from the beginning
    try:
        with open(model_runner.LOG_FILE, 'rb') as log:
            log.seek(_reader.offset)
            new_bytes = log.read()
    except OSError:
        return

    _reader.offset += len(new_bytes)
    *lines, _reader.unfinished = (_reader.unfinished + new_bytes).split(b'\n')
    finished = []
    for line in lines:
        record = read_log_line(line.decode('utf-8', 'replace').rstrip('\r'), _reader.tasks, model)
        if record:
            finished.append(record)
    if finished:
        add_requests(finished)


def read_log_line(line, tasks, model):
    """Reads one log line. Returns a finished request (at its "release" line), or None."""
    if started := STARTED.search(line):
        tasks[started[1]] = {}
        return None
    parts = TASK_LINE.match(line)
    if not parts or parts[4] not in tasks:   # not about a request, or it started before we began reading
        return None
    seconds_since_start = int(parts[1]) * 60 + int(parts[2]) + int(parts[3]) / 1000
    task_id, rest = parts[4], parts[5]
    task = tasks[task_id]

    if found := READING.search(rest):
        task['read_tokens'], task['read_per_second'] = int(found[1]), float(found[2])
    elif found := WRITING.search(rest):
        task['written_tokens'], task['write_per_second'] = int(found[1]), float(found[2])
    elif found := TOTAL.search(rest):
        task['total_ms'] = float(found[1])
    elif found := RELEASED.search(rest):
        del tasks[task_id]
        if 'total_ms' in task:   # else it was stopped before it answered
            return make_record(task, int(found[1]), seconds_since_start, model)
    return None


def make_record(task, context_tokens, seconds_since_start, model):
    """One request as the dashboard shows it."""
    finished_at = model.started_at + timedelta(seconds=seconds_since_start)
    read = task.get('read_tokens', 0)
    written = task.get('written_tokens', 0)
    return {
        'at': finished_at.strftime('%Y-%m-%d %H:%M:%S'),
        'model': model.name,
        'readTokens': read,   # read now
        # Taken from the cache. The log has no exact number: the conversation in the
        # context at the end, less what was read and written. The last written token
        # is usually not in the context yet (+ 1), so it can be off by one token.
        'cachedTokens': max(0, context_tokens - read - written + 1),
        'writtenTokens': written,
        'readPerSecond': round(task.get('read_per_second', 0), 1),
        'writePerSecond': round(task.get('write_per_second', 0), 1),
        'seconds': round(task['total_ms'] / 1000, 2),
        'contextTokens': context_tokens,   # the whole conversation after it
    }


def add_requests(new_requests):
    """Adds requests to data/requests.json and keeps only the newest (keepRequests in limits.json)."""
    newest = (get_request_history() + new_requests)[-int(get_limit('keepRequests')):]
    write_file_safely(REQUESTS_FILE, json.dumps(newest, ensure_ascii=False, indent=1))


def get_request_history():
    """The saved requests, oldest first."""
    try:
        history = json.loads(REQUESTS_FILE.read_text(encoding='utf-8'))
        return history if isinstance(history, list) else []
    except (OSError, ValueError):
        return []
