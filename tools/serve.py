"""Minimal static server for testing a Godot Web export locally.

Usage: python tools/serve.py build/web [port]
Serves over http://localhost with correct .wasm MIME type and compression.
No COOP/COEP headers are needed because the export is single-threaded.
"""
import functools
import http.server
import mimetypes
import sys
from pathlib import Path

mimetypes.add_type("application/wasm", ".wasm")
mimetypes.add_type("application/octet-stream", ".pck")

ROOT = Path(sys.argv[1] if len(sys.argv) > 1 else "build/web").resolve()
PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 8080

if not ROOT.is_dir():
    raise SystemExit(f"Directory not found: {ROOT}")

handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(ROOT))


class Server(http.server.ThreadingHTTPServer):
    allow_reuse_address = True


if __name__ == "__main__":
    print(f"Serving {ROOT} at http://localhost:{PORT}/")
    print("Press Ctrl+C to stop.")
    with Server(("0.0.0.0", PORT), handler) as httpd:
        try:
            httpd.serve_forever()
        except KeyboardInterrupt:
            pass
