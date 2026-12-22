#!/usr/bin/env python3
"""Run a child process and terminate its process group after 180s without output."""
from __future__ import annotations

import argparse
import os
import selectors
import signal
import subprocess
import sys
import time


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
        f"[idle-watchdog] inactivity limit: {args.idle_seconds:g}s; command: {command[0]}",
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
    last_output = time.monotonic()

    try:
        while True:
            remaining = args.idle_seconds - (time.monotonic() - last_output)
            if remaining <= 0:
                print(
                    f"\n[idle-watchdog] no output for {args.idle_seconds:g}s; "
                    "terminating the process group.",
                    flush=True,
                )
                break
            events = selector.select(timeout=min(remaining, 1.0))
            for key, _ in events:
                chunk = os.read(key.fd, 65536)
                if chunk:
                    last_output = time.monotonic()
                    sys.stdout.buffer.write(chunk)
                    sys.stdout.buffer.flush()
                else:
                    selector.unregister(key.fileobj)
            return_code = process.poll()
            if return_code is not None:
                # Drain any bytes buffered after process exit.
                tail = process.stdout.read()
                if tail:
                    sys.stdout.buffer.write(tail)
                    sys.stdout.buffer.flush()
                return return_code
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
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        process.wait()
    return 124


if __name__ == "__main__":
    raise SystemExit(main())
