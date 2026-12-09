import http.server, functools
class H(http.server.SimpleHTTPRequestHandler):
    extensions_map = {**http.server.SimpleHTTPRequestHandler.extensions_map, '.wasm':'application/wasm', '.pck':'application/octet-stream', '.js':'application/javascript'}
    def end_headers(self):
        self.send_header('Cache-Control','no-cache'); super().end_headers()
http.server.ThreadingHTTPServer(('127.0.0.1',8765), functools.partial(H, directory='/workspace/gore-shooter/web')).serve_forever()
