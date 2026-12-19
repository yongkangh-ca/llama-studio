# =====================================================================
#  computer: this computer's memory and graphics card, as they are now
#
#  The model part of the page compares them with the size of a model before
#  it is loaded; the dashboard shows them while it runs. Only looks.
# =====================================================================

import subprocess
from pathlib import Path

KB = 1024
MB = 1024 ** 2


def get_computer_memory():
    """Memory and graphics memory, in bytes. gpuName is '' (and the gpu numbers 0)
    without an NVIDIA card."""
    memory = read_memory_numbers('/proc/meminfo')
    info = {
        # "Available", not "Free": Linux uses free memory to keep files at hand,
        # and gives it back when a program needs it
        'freeMemory': memory.get('MemAvailable', 0),
        'totalMemory': memory.get('MemTotal', 0),
        'gpuName': '', 'gpuTotal': 0, 'gpuUsed': 0,
    }
    try:
        # e.g. "NVIDIA GeForce RTX 3070 Laptop GPU, 8192, 1034" (MB)
        answer = subprocess.run(
            ['nvidia-smi', '--query-gpu=name,memory.total,memory.used', '--format=csv,noheader,nounits'],
            capture_output=True, text=True, timeout=5)
        name, total_mb, used_mb = answer.stdout.splitlines()[0].rsplit(',', 2)
        info.update(gpuName=name.strip(), gpuTotal=float(total_mb) * MB, gpuUsed=float(used_mb) * MB)
    except (OSError, subprocess.SubprocessError, IndexError, ValueError):
        pass   # no nvidia-smi: no NVIDIA card
    return info


def get_process_memory(process_id):
    """How much of the computer's memory a program uses, in bytes (0 if it is gone)."""
    return read_memory_numbers(f'/proc/{process_id}/status').get('VmRSS', 0)


def read_memory_numbers(file):
    """Reads lines like "MemTotal:  16204296 kB" into {'MemTotal': bytes}."""
    numbers = {}
    try:
        for line in Path(file).read_text().splitlines():
            name, _, value = line.partition(':')
            if value.endswith('kB'):
                numbers[name] = int(value.split()[0]) * KB
    except OSError:
        pass
    return numbers
