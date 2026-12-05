"""Run with python3 -sP inside the target root, like firewalld."""

import os
import signal
import sys
import sysconfig
from pathlib import Path

from gi.repository import GLib


def check_signal(register, signum):
    loop = GLib.MainLoop()
    received = []

    def on_signal(value):
        received.append(value)
        loop.quit()
        return GLib.SOURCE_REMOVE

    if register(GLib.PRIORITY_HIGH, signum, on_signal, signum) <= 0:
        raise RuntimeError(f"could not register {signum.name}")
    os.kill(os.getpid(), signum)
    loop.run()
    if received != [signum]:
        raise RuntimeError(f"expected {signum.name} callback, got {received!r}")


if __name__ == "__main__":
    expected = Path(sysconfig.get_path("purelib", "rpm_prefix")) / "sitecustomize.py"
    loaded = getattr(sys.modules.get("sitecustomize"), "__file__", None)
    if loaded is None or not expected.samefile(loaded):
        sys.exit(f"expected Python to load {expected}, got {loaded}")
    signal.alarm(10)  # Bound the test even if a GLib source never dispatches.
    check_signal(GLib.unix_signal_add, signal.SIGHUP)
    check_signal(GLib.unix_signal_add_full, signal.SIGTERM)
    signal.alarm(0)
    print("OK: GLib dispatched SIGHUP and SIGTERM")
