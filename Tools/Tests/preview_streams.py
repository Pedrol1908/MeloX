"""Loopback-only audio fixtures for the iPhone simulator."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

audio = Path("vendor/AudioStreaming/Tests/AudioStreamingTests/Fixtures/cbr.mp3").read_bytes()
sample = Path("build/fixtures/fixture.wav").read_bytes()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        requested = self.headers.get("Range", "full")
        print(self.path, requested, flush=True)
        if self.path == "/drop-probe" and requested == "bytes=0-1":
            # The preliminary connection ends without any HTTP headers.
            self.close_connection = True
            return
        if self.path == "/fixture.wav":
            data, mime = sample, "audio/wav"
        elif self.path in ("/direct.mp3", "/drop-probe"):
            data, mime = audio, "audio/mpeg"
        else:
            self.send_error(404)
            return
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
