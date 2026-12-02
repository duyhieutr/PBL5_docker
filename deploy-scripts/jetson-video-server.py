"""Serve videos concurrently with Python 3.6 on the Jetson."""

import os
import sys
from http.server import HTTPServer, SimpleHTTPRequestHandler
from socketserver import ThreadingMixIn


class VideoHTTPServer(ThreadingMixIn, HTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def handle_error(self, request, client_address):
        error = sys.exc_info()[1]
        if isinstance(error, (BrokenPipeError, ConnectionResetError)):
            return
        super().handle_error(request, client_address)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 jetson-video-server.py VIDEO_DIRECTORY")
    os.chdir(sys.argv[1])
    server = VideoHTTPServer(("0.0.0.0", 8080), SimpleHTTPRequestHandler)
    print("Serving videos from {} on port 8080".format(os.getcwd()), flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
