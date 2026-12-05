#!/usr/bin/env python3
"""Recover without gestures, cancel retries when inactive, never replay clicks."""
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path
from tempfile import TemporaryDirectory
import socket, subprocess, threading, time
packets=[]
gets=[]
started=0
class Handler(BaseHTTPRequestHandler):
 def do_GET(self):
  gets.append(time.monotonic()-started)
  data=b'{"protocol_version":2,"ble_connected":true}'
  self.send_response(200);self.send_header('Content-Length',str(len(data)))
  self.end_headers();self.wfile.write(data)
 def do_POST(self):
  packets.extend(self.rfile.read(int(self.headers['Content-Length'])).decode().splitlines())
  if len(packets)<=2:
   self.connection.shutdown(socket.SHUT_RDWR);self.connection.close();return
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
  client.updateTarget(host: "http://127.0.0.1:PORT")
  DispatchQueue.main.asyncAfter(deadline: .now()+1.2) {
   precondition(client.isReady); client.send(dx: 0, dy: 0, click: 1)
  }
  DispatchQueue.main.asyncAfter(deadline: .now()+2.3) {
   precondition(client.isReady, "Must reconnect without another tap")
   client.send(dx: 0, dy: 0, click: 2)
  }
  DispatchQueue.main.asyncAfter(deadline: .now()+2.5) { client.setForegroundActive(false) }
  DispatchQueue.main.asyncAfter(deadline: .now()+3.5) {
   precondition(!client.isReady); client.setForegroundActive(true)
  }
  DispatchQueue.main.asyncAfter(deadline: .now()+4.2) {
   precondition(client.isReady, "Must reconnect on returning to app")
   client.send(dx: 0, dy: 0, click: 1)
  }
  DispatchQueue.main.asyncAfter(deadline: .now()+4.7) {
   precondition(client.isReady && client.lastError == nil)
   print("Automatic recovery and foreground lifecycle passed"); exit(0)
  }
  RunLoop.main.run()
 }
}
'''.replace('PORT',str(server.server_port)))
 binary=Path(tmp)/'test'
 source=Path(__file__).resolve().parents[1]/'app-watchos/WatchMouseRemote/Watch/HTTPMouseClient.swift'
 subprocess.run(['swiftc',str(source),str(harness),'-o',str(binary)],check=True,capture_output=True)
 started=time.monotonic()
 run=subprocess.run([str(binary)],check=True,capture_output=True,text=True,timeout=8)
 print(run.stdout.strip())
server.shutdown()
assert packets==['0,0,0,1','0,0,0,2','0,0,0,1'],packets
assert len(gets)>=3,gets
assert not any(2.7<t<3.4 for t in gets),gets
print('Failed clicks were not replayed; inactive app stopped retries')
