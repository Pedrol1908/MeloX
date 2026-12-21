"""Loopback-only audio fixtures for the iPhone simulator."""
from collections import Counter
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
from threading import Lock
from time import monotonic, sleep

audio = Path("vendor/AudioStreaming/Tests/AudioStreamingTests/Fixtures/cbr.mp3").read_bytes()
sample = Path("build/fixtures/fixture.wav").read_bytes()
requests = Counter()
log_lock = Lock()
started = monotonic()


class Handler(BaseHTTPRequestHandler):
    def record(self, kind):
        # Multiple connections can overlap at the track boundary.
        with log_lock:
            print(f"{self.path} {kind}", flush=True)
            with Path("build/probe/timing.log").open("a") as times:
                print(f"{monotonic() - started:.3f} {self.path} {kind}", file=times)
            requests[self.path] += 1
            return requests[self.path]

    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length", 0)))
        count = self.record("resolve")
        paths = {"/resolve/1111": "direct.mp3", "/resolve/1112": "drop-probe",
                 "/resolve/1113": "stall.mp3" if count == 1 else "recovered.mp3"}
        if self.path not in paths:
            self.send_error(404)
            return
        body = {"id": int(self.path.split("/")[-1]), "br": 96000, "type": "mp3", "level": "standard",
                "url": "http://127.0.0.1:8916/" + paths[self.path]}
        self.respond(json.dumps({"data": [body]}).encode(), "application/json")

    def do_GET(self):
        requested = self.headers.get("Range", "full")
        self.record(requested)
        if self.path == "/drop-probe" and requested == "bytes=0-1":
            # The preliminary connection ends without any HTTP headers.
            self.close_connection = True
            return
        if self.path == "/stall.mp3":
            # Accept the request but never produce audio before the deck deadline.
            sleep(40)
            self.close_connection = True
            return
        if self.path == "/fixture.wav":
            data, mime = sample, "audio/wav"
        elif self.path in ("/direct.mp3", "/drop-probe", "/recovered.mp3"):
            data, mime = audio, "audio/mpeg"
        else:
            self.send_error(404)
            return
        self.respond(data, mime)

    def respond(self, data, mime):
        self.send_response(200)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Accept-Ranges", "bytes")
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 8916), Handler).serve_forever()
