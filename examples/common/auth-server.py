"""Tiny HTTP server that requires Basic auth (user "ada", password "secret"); used by the sign-in dialog test.
Usage: python3 auth-server.py <port>"""
import base64
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        header = self.headers.get("Authorization", "")
        if header.startswith("Basic "):
            user, _, password = base64.b64decode(header[6:]).decode().partition(":")
            if (user, password) == ("ada", "secret"):
                body = b"<!doctype html><title>authenticated:ada</title><body>welcome"
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
                return
        self.send_response(401)
        self.send_header("WWW-Authenticate", 'Basic realm="test realm"')
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *args):
        pass


HTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
