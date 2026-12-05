#!/usr/bin/env python3
"""Exercise the actual Swift sender against a local HTTP server (no board input)."""
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess, threading, time, json
records=[]
active=0
max_active=0
get_count=0
warmup_delay=.05
class Handler(BaseHTTPRequestHandler):
 def do_GET(self):
  global get_count
  if self.headers.get("X-WatchMouse-Check")=="warmup":
   time.sleep(warmup_delay)
  else:
   get_count+=1
   time.sleep(.7 if get_count==1 else 4)
  payload=b'{"protocol_version":2,"ble_connected":true}'
  try:
   self.send_response(200); self.send_header('Content-Length',str(len(payload)))
   self.end_headers(); self.wfile.write(payload)
  except (BrokenPipeError, ConnectionResetError): pass
 def do_POST(self):
  global active,max_active
  body=self.rfile.read(int(self.headers['Content-Length'])).decode()
  active+=1; max_active=max(active,max_active)
  packets=[tuple(map(int,line.split(','))) for line in body.splitlines()]
  records.append((self.headers.get('X-WatchMouse-Session'),int(self.headers.get('X-WatchMouse-Sequence','0')),packets))
  time.sleep(.08)
  self.send_response(409 if any(p[0]==99 for p in packets) else 200)
  payload=b'{}'; self.send_header('Content-Length',str(len(payload))); self.end_headers(); self.wfile.write(payload)
  active-=1
 def log_message(self,*args): pass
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
  let host = "http://127.0.0.1:PORT"
  client.updateTarget(host: host)
  var probeSucceeded = false
  var probeTimedOut = false
  var cancelledProbeCalledBack = false
  var heartbeats = 0
  let heartbeat = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { _ in heartbeats += 1 }
  DispatchQueue.main.asyncAfter(deadline: .now()+0.9) {
   client.probeStatus(host: host) { result in
    if case .success = result { probeSucceeded = true }
   }
  }
  DispatchQueue.main.asyncAfter(deadline: .now()+0.1) {
   for _ in 0..<40 { client.send(dx: 1, dy: 0) }
   client.send(dx: 0, dy: 0, click: 1)
   for _ in 0..<20 { client.send(dx: -1, dy: 0) }
  }
  DispatchQueue.main.asyncAfter(deadline: .now()+1.0) {
   client.send(dx: 99, dy: 0, click: 2)
   client.send(dx: 0, dy: 0, click: 3)
  }
  DispatchQueue.main.asyncAfter(deadline: .now()+1.3) {
   precondition(client.lastError != nil, "HTTP 409 must become a visible error")
  }
  DispatchQueue.main.asyncAfter(deadline: .now()+1.8) {
   precondition(probeSucceeded, "A probe must complete independently")
   precondition(client.lastError != nil, "An older status response must not clear a newer input error")
  }
  DispatchQueue.main.asyncAfter(deadline: .now()+2.0) { client.send(dx: 2, dy: 0) }
  DispatchQueue.main.asyncAfter(deadline: .now()+2.2) { client.send(dx: 2, dy: 0) }
  DispatchQueue.main.asyncAfter(deadline: .now()+2.5) {
   client.probeStatus(host: host) { _ in cancelledProbeCalledBack = true }
  }
  DispatchQueue.main.asyncAfter(deadline: .now()+2.6) { client.cancelStatusProbe() }
  DispatchQueue.main.asyncAfter(deadline: .now()+3.0) {
   client.probeStatus(host: host) { result in
    if case .failure(let error) = result {
     probeTimedOut = (error as? URLError)?.code == .timedOut
    }
   }
  }
  DispatchQueue.main.asyncAfter(deadline: .now()+6.5) {
   precondition(probeTimedOut, "An unresponsive status endpoint must release the UI within three seconds")
   precondition(!cancelledProbeCalledBack, "A dismissed probe must not update the old screen")
   precondition(heartbeats > 200, "The main run loop must stay responsive during status requests")
   heartbeat.invalidate()
   precondition(client.isReady && client.lastError == nil, "Input must recover after a failure")
   print("Swift HTTP sender recovered from HTTP 409")
   exit(0)
  }
  RunLoop.main.run()
 }
}
'''.replace('PORT',str(server.server_port)))
 binary=Path(tmp)/'client-test'
 source=str(Path(__file__).resolve().parents[1]/'app-watchos/WatchMouseRemote/Watch/HTTPMouseClient.swift')
 subprocess.run(['swiftc',source,str(harness),'-o',str(binary)],check=True,stdout=subprocess.PIPE,stderr=subprocess.PIPE)
 result=subprocess.run([str(binary)],check=True,capture_output=True,text=True,timeout=10)
 print(result.stdout.strip())
server.shutdown()
assert max_active==1, max_active
assert len({r[0] for r in records})==1, records
assert [r[1] for r in records]==list(range(1,len(records)+1)),records
packets=[p for _,_,ps in records for p in ps]
assert sum(p[0] for p in packets if p[0]!=99)==22,packets
assert sum(p[3]==1 for p in packets)==1,packets
assert all(p[3]!=3 for p in packets),packets
print('Ordered input, failure recovery, independent/cancellable probes, stale-response protection and main-run-loop responsiveness passed')
