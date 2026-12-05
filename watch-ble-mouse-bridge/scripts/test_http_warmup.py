#!/usr/bin/env python3
"""A four-second route setup must not block the UI or replay initial clicks."""
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess, threading, time
packets=[]
class Handler(BaseHTTPRequestHandler):
 def do_GET(self):
  time.sleep(4)
  data=b'{"protocol_version":2,"ble_connected":true}'
  self.send_response(200);self.send_header('Content-Length',str(len(data)))
  self.end_headers();self.wfile.write(data)
 def do_POST(self):
  packets.extend(self.rfile.read(int(self.headers['Content-Length'])).decode().splitlines())
  self.send_response(200);self.send_header('Content-Length','2');self.end_headers();self.wfile.write(b'{}')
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
  var heartbeatCount = 0
  let timer = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { _ in heartbeatCount += 1 }
  client.updateTarget(host: "http://127.0.0.1:PORT")
  DispatchQueue.main.asyncAfter(deadline: .now()+0.1) { client.send(dx: 0, dy: 0, click: 1) }
  DispatchQueue.main.asyncAfter(deadline: .now()+2.5) {
   precondition(client.isConnecting && !client.isReady)
   precondition(heartbeatCount > 80, "UI event loop stalled during connection setup")
  }
  DispatchQueue.main.asyncAfter(deadline: .now()+4.4) {
   precondition(client.isReady && !client.isConnecting, "Slow connection must be allowed to finish")
   client.send(dx: 7, dy: 0)
  }
  DispatchQueue.main.asyncAfter(deadline: .now()+5.2) {
   precondition(client.isReady && client.lastError == nil)
   timer.invalidate(); print("Slow route warm-up remained responsive and recovered"); exit(0)
  }
  RunLoop.main.run()
 }
}
'''.replace('PORT',str(server.server_port)))
 binary=Path(tmp)/'test'
 source=Path(__file__).resolve().parents[1]/'app-watchos/WatchMouseRemote/Watch/HTTPMouseClient.swift'
 subprocess.run(['swiftc',str(source),str(harness),'-o',str(binary)],check=True,capture_output=True)
 run=subprocess.run([str(binary)],check=True,capture_output=True,text=True,timeout=8)
 print(run.stdout.strip())
server.shutdown()
assert packets==['7,0,0,0'],packets
print('No click queued during warm-up; fresh movement delivered after readiness')
