#!/usr/bin/env python3
"""A slow successful input request must discard stale queued input."""
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess, threading, time
packets=[]
posts=0
class Handler(BaseHTTPRequestHandler):
 def reply(self,data):
  self.send_response(200);self.send_header('Content-Length',str(len(data)))
  self.end_headers();self.wfile.write(data)
 def do_GET(self):self.reply(b'{"protocol_version":2,"ble_connected":true}')
 def do_POST(self):
  global posts
  posts+=1
  packets.extend(self.rfile.read(int(self.headers['Content-Length'])).decode().splitlines())
  if posts==1:time.sleep(1.1)
  self.reply(b'{}')
 def log_message(self,*args):pass
server=ThreadingHTTPServer(('127.0.0.1',0),Handler)
server.daemon_threads=True
threading.Thread(target=server.serve_forever,daemon=True).start()
with TemporaryDirectory() as tmp:
 harness=Path(tmp)/'Harness.swift'
 harness.write_text('''import Foundation
import Combine
import Darwin
struct BridgeStatusResponse: Decodable { let protocol_version: Int?; let ble_connected: Bool? }
@main struct Test {
 static func main() {
  let client = HTTPMouseClient()
  client.updateTarget(host: "http://127.0.0.1:PORT")
  DispatchQueue.main.asyncAfter(deadline: .now()+0.1) { client.send(dx: 1, dy: 0) }
  DispatchQueue.main.asyncAfter(deadline: .now()+0.2) { client.send(dx: 0, dy: 0, scroll: 2) }
  DispatchQueue.main.asyncAfter(deadline: .now()+0.25) { client.send(dx: 9, dy: 0) }
  DispatchQueue.main.asyncAfter(deadline: .now()+0.3) { client.send(dx: 0, dy: 0, click: 1) }
  DispatchQueue.main.asyncAfter(deadline: .now()+0.35) { client.send(dx: 0, dy: 0, scroll: 3) }
  DispatchQueue.main.asyncAfter(deadline: .now()+1.8) {
   precondition(client.isReady && client.lastError == nil)
   print("Slow request completed without replaying stale queued input"); exit(0)
  }
  RunLoop.main.run()
 }
}
'''.replace('PORT',str(server.server_port)))
 binary=Path(tmp)/'test'
 source=Path(__file__).resolve().parents[1]/'app-watchos/WatchMouseRemote/Watch/HTTPMouseClient.swift'
 subprocess.run(['swiftc',str(source),str(harness),'-o',str(binary)],check=True,capture_output=True)
 run=subprocess.run([str(binary)],check=True,capture_output=True,text=True,timeout=5)
 print(run.stdout.strip())
server.shutdown()
parsed=[tuple(map(int,p.split(','))) for p in packets]
assert sum(p[2] for p in parsed)==0,parsed
assert sum(p[0] for p in parsed)==1,parsed
assert not any(p[3] for p in parsed),parsed
print('Stale wheel, pointer movement and click discarded to prevent delayed backlog')
