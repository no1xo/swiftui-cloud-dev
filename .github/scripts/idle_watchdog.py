#!/usr/bin/env python3
"""Run a command and terminate its process group after output and CPU activity stop."""
from __future__ import annotations

import argparse
import os
import selectors
import signal
import subprocess
import sys
import time


def _parse_process_time(value: str) -> float:
    """Parse ps TIME values on macOS and Linux (MM:SS[.cc] or HH:MM:SS)."""
    days = 0
    if "-" in value:
        day_part, value = value.split("-", 1)
        days = int(day_part)

    fields = value.split(":")
    if len(fields) == 2:
        hours = 0
        minutes = int(fields[0])
        seconds = float(fields[1])
    elif len(fields) == 3:
        hours = int(fields[0])
        minutes = int(fields[1])
        seconds = float(fields[2])
    else:
        raise ValueError(f"unsupported ps TIME value: {value!r}")

    return days * 86400 + hours * 3600 + minutes * 60 + seconds


def _process_group_activity(process_group_id: int) -> tuple[float, int] | None:
    """Return total CPU seconds and process count for a child process group."""
    try:
        result = subprocess.run(
            ["ps", "-axo", "pgid=,time="],
            capture_output=True,
            text=True,
            check=False,
            timeout=2,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None
    if result.returncode != 0:
        return None

    total_cpu_seconds = 0.0
    process_count = 0
    for line in result.stdout.splitlines():
        fields = line.split()
        if len(fields) < 2:
            continue
        try:
            group_id = int(fields[0])
            cpu_seconds = _parse_process_time(fields[1])
        except ValueError:
            continue
        if group_id == process_group_id:
            total_cpu_seconds += cpu_seconds
            process_count += 1

    if process_count == 0:
        return None
    return total_cpu_seconds, process_count


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--idle-seconds", type=float, default=180.0)
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    command = args.command[1:] if args.command[:1] == ["--"] else args.command
    if not command:
        parser.error("a command is required after --")
    if args.idle_seconds <= 0:
        parser.error("--idle-seconds must be positive")

    print(
        f"[idle-watchdog] inactivity limit: {args.idle_seconds:g}s; "
        f"activity sources: output and process-group CPU; command: {command[0]}",
        flush=True,
    )
    process = subprocess.Popen(
        command,
        stdin=None,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        bufsize=0,
        start_new_session=True,
    )
    assert process.stdout is not None
    selector = selectors.DefaultSelector()
    selector.register(process.stdout, selectors.EVENT_READ)
    last_activity = time.monotonic()
    previous_group_activity = _process_group_activity(process.pid)

    try:
        while True:
            remaining = args.idle_seconds - (time.monotonic() - last_activity)
            if remaining <= 0:
                print(
                    f"\n[idle-watchdog] no output or process-group activity for "
                    f"{args.idle_seconds:g}s; terminating the process group.",
                    flush=True,
                )
                break

            events = selector.select(timeout=min(remaining, 0.5))
            for key, _ in events:
                chunk = os.read(key.fd, 65536)
                if chunk:
                    last_activity = time.monotonic()
                    sys.stdout.buffer.write(chunk)
                    sys.stdout.buffer.flush()
                else:
                    selector.unregister(key.fileobj)

            return_code = process.poll()
            if return_code is not None:
                return return_code

            current_group_activity = _process_group_activity(process.pid)
            if current_group_activity is not None:
                if previous_group_activity is not None:
                    previous_cpu, previous_count = previous_group_activity
                    current_cpu, current_count = current_group_activity
                    if current_cpu > previous_cpu + 0.005 or current_count != previous_count:
                        last_activity = time.monotonic()
                previous_group_activity = current_group_activity

    except KeyboardInterrupt:
        print("\n[idle-watchdog] interrupted; terminating process group.", flush=True)
    finally:
        selector.close()

    try:
        os.killpg(process.pid, signal.SIGTERM)
    except ProcessLookupError:
        pass
    try:
        process.wait(timeout=10)
    except subprocess.TimeoutExpired:
        pass
    # Kill the whole process group even if the direct child exited first;
    # descendants must not survive a watchdog timeout.
    try:
        os.killpg(process.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    if process.poll() is None:
        process.wait()
    return 124


if __name__ == "__main__":
    raise SystemExit(main())
