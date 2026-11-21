#!/usr/bin/env python3
"""Runs SakuraAgent's private SearXNG instance over a Unix domain socket.

Invoked as `<venv>/bin/python3 searxng_launcher.py <settings_path>
<socket_path>` by `SearxngServiceController`, which is this process's
parent. Nothing here listens on any TCP port — the socket is a file only
this app's own user account can open, and `verify_request` additionally
rejects every accepted connection whose peer process ID isn't this
process's parent, so no other program running as the same user can use it
either.

The parent-PID check uses the Darwin-specific `getsockopt(SOL_LOCAL,
LOCAL_PEERPID)`, which returns the PID of the process on the other end of
a Unix domain socket — there is no portable equivalent, but this app only
ever runs on macOS.
"""
import os
import struct
import sys
import threading
import time
from socketserver import ThreadingMixIn
from wsgiref.simple_server import WSGIRequestHandler, WSGIServer

SOL_LOCAL = 0
LOCAL_PEERPID = 2


def main() -> None:
    sys.stdout.reconfigure(line_buffering=True)
    if len(sys.argv) != 3:
        print("usage: searxng_launcher.py <settings_path> <socket_path>", file=sys.stderr)
        sys.exit(1)
    settings_path, socket_path = sys.argv[1], sys.argv[2]
    os.environ["SEARXNG_SETTINGS_PATH"] = settings_path

    try:
        os.remove(socket_path)
    except FileNotFoundError:
        pass
    os.makedirs(os.path.dirname(socket_path), exist_ok=True)

    # Imported only after SEARXNG_SETTINGS_PATH is set, since SearXNG reads
    # it at import time.
    from searx.webapp import app

    parent_pid = os.getppid()

    class UnixSocketWSGIServer(ThreadingMixIn, WSGIServer):
        import socket as _socket
        address_family = _socket.AF_UNIX
        daemon_threads = True

        def server_bind(self):
            # The base `WSGIServer`/`HTTPServer` chain assumes a (host, port)
            # address and calls `getsockname()`-based naming that doesn't
            # apply to `AF_UNIX`, so this binds directly instead of calling
            # `super().server_bind()`.
            previous_umask = os.umask(0o177)
            try:
                self.socket.bind(self.server_address)
            finally:
                os.umask(previous_umask)
            self.server_name = "localhost"
            self.server_port = 0
            self.setup_environ()

        def get_request(self):
            # A connecting `AF_UNIX` client has no bound path, so `accept()`
            # reports its address as an empty string. `wsgiref` reads
            # `client_address[0]` for REMOTE_ADDR and raised `IndexError`,
            # closing every connection with no reply. Report a fixed
            # (host, port)-shaped address instead.
            request, _ = self.socket.accept()
            return request, ("unix-socket", 0)

        def verify_request(self, request, client_address):
            try:
                raw = request.getsockopt(SOL_LOCAL, LOCAL_PEERPID, struct.calcsize("i"))
                peer_pid = struct.unpack("i", raw)[0]
            except OSError:
                return False
            return peer_pid == parent_pid

    class QuietHandler(WSGIRequestHandler):
        def log_message(self, format, *args):
            pass

    def watch_parent() -> None:
        while True:
            time.sleep(1)
            if os.getppid() != parent_pid:
                os._exit(0)

    threading.Thread(target=watch_parent, daemon=True).start()

    httpd = UnixSocketWSGIServer(socket_path, QuietHandler)
    httpd.set_app(app)
    print("ok", flush=True)
    httpd.serve_forever()


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(f"searxng_launcher failed: {error}", file=sys.stderr, flush=True)
        sys.exit(1)
