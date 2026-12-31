#!/usr/bin/env python3
"""Run one command on the Mac while holding the hull machine lease.

Usage: machine_lease.py --machine NAME -- COMMAND [ARGUMENT...]

The hull wrappers start their dedicated Podman Machine for a session and stop
it when the last session ends. A host tool that needs the machine outside a
session joins the same lease, which hull documents for host tools in the
"Machine lease for host tools" section of docs/templates/macos.md.tmpl, the
docs/macos.md of every product:

- join: lock lifecycle.lock, refuse another running machine and a missing or
  rootful one, create and lock a private session file, start the machine when
  it is stopped, and release lifecycle.lock;
- run the command with standard input from /dev/null;
- leave, also after a failure or an interrupt: lock lifecycle.lock, remove the
  session file, remove stale session files, and stop the machine when no other
  session file is locked.

The exit status is the command's (128 + N when signal N ended it), or 1 when
the lease cannot be joined. The helper needs only the Python 3.9 standard
library. The al2023-systemd-toolchain, docgen-toolchain and powershell-toolchain
kits carry the same file.
"""

import fcntl
import json
import os
from pathlib import Path
import re
import signal
import stat
import subprocess
import sys
import uuid

PREFIX = "build.sh: "
MACHINE_NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,62}")
CONNECTION_VARIABLES = ("CONTAINER_HOST", "CONTAINER_CONNECTION", "DOCKER_HOST")
PROBE_TIMEOUT = 30
START_TIMEOUT = 180
STOP_TIMEOUT = 90
CHILD_GRACE = 30
USAGE = "usage: machine_lease.py --machine NAME -- COMMAND [ARGUMENT...]"


class LeaseError(Exception):
    """A refusal or failure that ends the helper with status 1."""


class Interrupted(Exception):
    """SIGTERM or SIGHUP arrived before the command started."""

    def __init__(self, signum):
        super().__init__(signum)
        self.signum = signum


def lease_root(home, machine):
    """The lease directory of a machine, as the hull wrappers use it."""
    return Path(home) / ".local" / "state" / "hull" / "machines" / machine


def podman_env(env):
    return {name: value for name, value in env.items() if name not in CONNECTION_VARIABLES}


def podman(args, env, timeout):
    """Run one podman command with standard input closed, without connection variables."""
    options = {"env": podman_env(env), "stdin": subprocess.DEVNULL, "capture_output": True, "text": True}
    try:
        return subprocess.run(["podman", *args], timeout=timeout, check=False, **options)
    except FileNotFoundError:
        raise LeaseError("podman is not installed; install Podman and run --hull-setup with a hull wrapper") from None
    except subprocess.TimeoutExpired:
        raise LeaseError(f"podman {' '.join(args[:3])} did not finish in {timeout} seconds") from None


def detail(result):
    return (result.stderr or result.stdout or "").strip()


def checked_path(path):
    """Refuse paths whose components belong to another user or are group- or world-writable."""
    path = Path(path)
    if not path.is_absolute():
        raise LeaseError(f"the machine lease path {path} is not absolute")
    physical = path.resolve(strict=True)
    for candidate in {path, *path.parents, physical, *physical.parents}:
        info = candidate.stat()
        if info.st_uid not in (0, os.getuid()) or info.st_mode & 0o022:
            message = f"the machine lease path {candidate} must belong to you or root and must not be group- or "
            raise LeaseError(message + "world-writable")
    return physical


def trusted_location(path):
    existing = Path(path)
    while not os.path.lexists(existing):
        existing = existing.parent
    checked_path(existing)


def private_dir(path):
    """Create a private 0700 directory, or check an existing one."""
    path = Path(path)
    trusted_location(path)
    if os.path.lexists(path):
        info = path.lstat()
        unsafe = stat.S_ISLNK(info.st_mode) or not stat.S_ISDIR(info.st_mode) or info.st_mode & 0o077
        if unsafe or info.st_uid != os.getuid():
            raise LeaseError(f"the machine lease directory {path} must be a private directory that you own")
        return checked_path(path)
    old = os.umask(0o077)
    try:
        path.mkdir(mode=0o700, parents=True, exist_ok=True)
    finally:
        os.umask(old)
    return checked_path(path)


def list_machines(env):
    result = podman(["machine", "list", "--format", "json"], env, PROBE_TIMEOUT)
    if result.returncode != 0:
        raise LeaseError("cannot list Podman Machines: " + (detail(result) or "podman machine list failed"))
    raw = (result.stdout or "").strip()
    if not raw or raw == "null":
        return []
    try:
        items = json.loads(raw)
    except ValueError:
        raise LeaseError("Podman returned invalid JSON for the machine list") from None
    if not isinstance(items, list):
        raise LeaseError("Podman returned unexpected machine list metadata")
    machines = []
    for item in items:
        if isinstance(item, dict) and isinstance(item.get("Name"), str):
            machines.append(dict(item, Name=item["Name"].rstrip("*")))
    return machines


def inspect_machine(name, env):
    result = podman(["machine", "inspect", name], env, PROBE_TIMEOUT)
    if result.returncode != 0:
        reason = detail(result) or "podman machine inspect failed"
        raise LeaseError(f"cannot inspect Podman Machine {name}: {reason}")
    try:
        data = json.loads(result.stdout)
    except ValueError:
        raise LeaseError(f"Podman returned invalid metadata for machine {name}") from None
    if not isinstance(data, list) or len(data) != 1 or not isinstance(data[0], dict):
        raise LeaseError(f"Podman returned unexpected metadata for machine {name}")
    return data[0]


def other_live_sessions(sessions):
    """Whether another session file is locked; unlocked ones are stale and removed."""
    live = False
    for candidate in sorted(Path(sessions).glob("*.lock")):
        if candidate.is_symlink() or not candidate.is_file():
            continue
        try:
            fd = os.open(candidate, os.O_RDWR | getattr(os, "O_CLOEXEC", 0))
        except FileNotFoundError:
            continue
        except OSError:
            live = True
            continue
        try:
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except OSError:
                live = True
                continue
            try:
                candidate.unlink()
            except FileNotFoundError:
                pass
            finally:
                fcntl.flock(fd, fcntl.LOCK_UN)
        finally:
            os.close(fd)
    return live


class Lease:
    """One host-tool session of the machine lease."""

    def __init__(self, machine, home, env):
        self.machine = machine
        self.env = env
        self.root = lease_root(home, machine)
        self.session_fd = None
        self.session_path = None

    def lifecycle(self):
        base = private_dir(self.root)
        sessions = private_dir(base / "sessions")
        lock_path = base / "lifecycle.lock"
        if os.path.lexists(lock_path) and (lock_path.is_symlink() or not lock_path.is_file()):
            raise LeaseError(f"unsafe lifecycle lock file: {lock_path}")
        fd = os.open(lock_path, os.O_CREAT | os.O_RDWR | getattr(os, "O_CLOEXEC", 0), 0o600)
        try:
            info = os.fstat(fd)
            if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
                raise LeaseError(f"the lifecycle lock {lock_path} must be a private file that you own")
            fcntl.flock(fd, fcntl.LOCK_EX)
        except BaseException:
            os.close(fd)
            raise
        return fd, sessions

    @staticmethod
    def release(fd):
        try:
            fcntl.flock(fd, fcntl.LOCK_UN)
        finally:
            os.close(fd)

    def join(self):
        fd, sessions = self.lifecycle()
        try:
            target = None
            for item in list_machines(self.env):
                if item["Name"] == self.machine:
                    target = item
                elif item.get("Running") or item.get("Starting"):
                    other = item["Name"]
                    stop = f"stop it with podman machine stop {other} and retry"
                    raise LeaseError(f"another Podman Machine ({other}) is running; {stop}")
            if target is None:
                setup = "run --hull-setup with a hull wrapper to create it, or pass --machine"
                raise LeaseError(f"Podman Machine {self.machine} does not exist; {setup}")
            if inspect_machine(self.machine, self.env).get("Rootful") is not False:
                raise LeaseError(f"Podman Machine {self.machine} must use rootless Podman")
            path = sessions / f"{os.getpid()}-{uuid.uuid4().hex}.lock"
            flags = os.O_CREAT | os.O_EXCL | os.O_RDWR | getattr(os, "O_CLOEXEC", 0)
            self.session_fd = os.open(path, flags, 0o600)
            self.session_path = path
            fcntl.flock(self.session_fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            if not target.get("Running"):
                print(f"Starting the Podman Machine {self.machine}...", flush=True)
                result = podman(["machine", "start", self.machine], self.env, START_TIMEOUT)
                if result.returncode != 0 and "already running" not in (result.stderr or "").lower():
                    reason = detail(result) or "podman machine start failed"
                    raise LeaseError(f"cannot start Podman Machine {self.machine}: {reason}")
        finally:
            self.release(fd)

    def leave(self):
        """Give up the session; stop the machine when no other session holds it."""
        if self.session_fd is None:
            return
        fd, sessions = self.lifecycle()
        try:
            try:
                if self.session_path is not None:
                    self.session_path.unlink()
            except FileNotFoundError:
                pass
            finally:
                try:
                    fcntl.flock(self.session_fd, fcntl.LOCK_UN)
                finally:
                    os.close(self.session_fd)
                    self.session_fd = None
            if other_live_sessions(sessions):
                return
            print(f"Stopping the Podman Machine {self.machine}...", flush=True)
            try:
                result = podman(["machine", "stop", self.machine], self.env, STOP_TIMEOUT)
            except LeaseError as error:
                print(f"{PREFIX}warning: {error}", file=sys.stderr, flush=True)
                return
            lower = (result.stderr or "").lower()
            if result.returncode != 0 and "already stopped" not in lower and "not running" not in lower:
                reason = detail(result) or "podman machine stop failed"
                print(f"{PREFIX}warning: cannot stop Podman Machine {self.machine}: {reason}", file=sys.stderr)
        finally:
            self.release(fd)


def run_command(command, state):
    """Run the command, forwarding SIGTERM and SIGHUP; return its exit status."""
    try:
        child = subprocess.Popen(command, stdin=subprocess.DEVNULL)
    except OSError as error:
        raise LeaseError(f"cannot run {command[0]}: {error}") from None
    state["child"] = child
    interrupted = None
    try:
        code = child.wait()
    except KeyboardInterrupt:
        # The terminal sent SIGINT to the whole group; give the command time to end.
        interrupted = signal.SIGINT
        try:
            child.send_signal(signal.SIGINT)
            code = child.wait(timeout=CHILD_GRACE)
        except subprocess.TimeoutExpired:
            child.kill()
            code = child.wait()
    state["child"] = None
    if interrupted is not None:
        return 128 + int(interrupted)
    if state.get("signal"):
        return 128 + int(state["signal"])
    if code < 0:
        return 128 - code
    return code


def parse(argv):
    if argv in (["-h"], ["--help"]):
        print(__doc__.strip())
        sys.exit(0)
    if len(argv) < 4 or argv[0] != "--machine" or argv[2] != "--":
        raise LeaseError(USAGE)
    machine = argv[1]
    if not MACHINE_NAME.fullmatch(machine):
        raise LeaseError(f"invalid Podman Machine name: {machine}")
    return machine, argv[3:]


def main(argv=None, env=None):
    env = dict(os.environ if env is None else env)
    try:
        machine, command = parse(list(sys.argv[1:] if argv is None else argv))
    except LeaseError as error:
        print(f"{PREFIX}{error}", file=sys.stderr)
        return 1
    home = env.get("HOME") or os.path.expanduser("~")
    lease = Lease(machine, home, env)
    state = {"child": None, "signal": None, "leaving": False}

    def forward(signum, _frame):
        state["signal"] = signum
        child = state.get("child")
        if child is not None:
            child.send_signal(signum)
        elif not state.get("leaving"):
            raise Interrupted(signum)

    previous = {sig: signal.signal(sig, forward) for sig in (signal.SIGTERM, signal.SIGHUP)}
    try:
        try:
            lease.join()
            return run_command(command, state)
        except LeaseError as error:
            print(f"{PREFIX}{error}", file=sys.stderr, flush=True)
            return 1
        except Interrupted as stop:
            return 128 + int(stop.signum)
        except KeyboardInterrupt:
            return 128 + int(signal.SIGINT)
        finally:
            # Leaving must finish: later signals only end the helper afterwards.
            state["leaving"] = True
            previous_int = signal.signal(signal.SIGINT, signal.SIG_IGN)
            try:
                lease.leave()
            except LeaseError as error:
                print(f"{PREFIX}warning: {error}", file=sys.stderr, flush=True)
            finally:
                signal.signal(signal.SIGINT, previous_int)
    finally:
        for sig, handler in previous.items():
            signal.signal(sig, handler)


if __name__ == "__main__":
    sys.exit(main())
