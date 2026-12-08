#!/usr/bin/env python3
"""Preview server with clean URLs: /status serves status.html, /status.html redirects to /status."""
import http.server, os, sys
from functools import partial
from urllib.parse import urlsplit

ROOT = os.path.dirname(os.path.abspath(__file__))

class Handler(http.server.SimpleHTTPRequestHandler):
    def send_head(self):
        u = urlsplit(self.path)
        path = "/" + u.path.lstrip("/")  # never emit a //host redirect
        query = "?" + u.query if u.query else ""
        if path.endswith(".html"):
            clean = path[:-5]
            if clean.endswith("/index"):
                clean = clean[:-5]
            self.send_response(301)
            self.send_header("Location", clean + query)
            self.end_headers()
            return None
        if path == "/faq":  # FAQ lives on the homepage
            self.send_response(301)
            self.send_header("Location", "/#faq")
            self.end_headers()
            return None
        if path != "/" and os.path.isfile(self.translate_path(path) + ".html"):
            self.path = path + ".html" + query
        return super().send_head()

    def end_headers(self):
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()

port = int(sys.argv[1]) if len(sys.argv) > 1 else 8795
http.server.ThreadingHTTPServer(("127.0.0.1", port), partial(Handler, directory=ROOT)).serve_forever()
