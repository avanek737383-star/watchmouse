# Watch-to-iPhone BLE Mouse & Wi-Fi Bridge

A monorepo bridging an **Apple Watch** trackpad and crown scroll into a **BLE HID Mouse** for an **iPhone** (using AssistiveTouch) via an **ELEGOO ESP-WROOM-32** development board, plus a live 2.4 GHz Wi-Fi RSSI probe endpoint.

```
[Apple Watch SE 2] ──(Wi-Fi UDP: dx,dy,scroll,click)──► [ESP-WROOM-32 Bridge] ──(BLE HID Mouse)──► [iPhone AssistiveTouch]
                                                              │
                                                      (HTTP GET /status)
                                                              ▼
                                                   [Mac / Browser Telemetry]
```

---

## Repository Structure

```
watch-ble-mouse-bridge/
├── README.md
├── firmware-esp32/             # PlatformIO firmware for ELEGOO ESP-WROOM-32
│   ├── platformio.ini          # Board: esp32dev, NimBLE-Arduino + BleMouse
│   ├── include/
│   │   └── config.h            # Wi-Fi SSID/password, UDP port (4210), BLE device name
│   └── src/
│       └── main.cpp            # Wi-Fi + UDP listener, NimBLE HID Mouse, HTTP /status
└── app-watchos/                # Xcode SwiftUI project for Apple Watch
    ├── WatchMouseRemote.xcodeproj
    └── WatchMouseRemote/
        ├── WatchMouseRemoteApp.swift
        ├── ContentView.swift   # Full-screen trackpad DragGesture + Digital Crown scroll
        ├── UDPClient.swift     # Network.framework NWConnection (UDP) streamer
        ├── SettingsView.swift  # Host IP, sensitivity slider, clutch mode toggle
        └── Info.plist
```

---

## 1. Quick Start: ESP32 Firmware

### Network Modes (Smart Fallback)
1. **Home Wi-Fi (Station Mode):**
   The ESP32 tries to connect to your configured 2.4 GHz Wi-Fi for 8 seconds. If found, it gets a local IP (e.g., `192.168.1.xxx`) and enables `esp32-mouse.local`.
2. **Private Hotspot (SoftAP Fallback — for Campus/Travel):**
   If away from home (or at GVSU on `GV-Student`/`GV-Visitor` where AP Client Isolation blocks device-to-device UDP), the ESP32 automatically boots its own private Wi-Fi network:
   - **SSID:** `WatchMouse-Bridge`
   - **Password:** `'<your bridge AP password here>'`
   - **Bridge IP:** `192.168.4.1`
   Connect your Apple Watch directly to this network to bypass all campus captive portals and firewalls!

### Steps
1. **Configure Wi-Fi (Optional for Home):**
   Open `firmware-esp32/include/config.h` and update your 2.4 GHz credentials if desired:
   ```c
   #define WIFI_SSID       "YourWiFiNetwork"
   #define WIFI_PASSWORD   "YourWiFiPassword"
   ```

2. **Build and Upload:**
   ```bash
   cd firmware-esp32
   pio run -t upload
   ```
   *(Your port `/dev/cu.usbserial-0001` is preconfigured in `platformio.ini`)*

3. **Open the Serial Monitor:**
   ```bash
   pio device monitor -b 115200
   ```
   You will see:
   ```text
   [Wi-Fi] Connected! Local IP: 192.168.1.xxx
   [mDNS] Responder started: http://esp32-mouse.local
   [BLE] Starting BLE HID Mouse as 'WatchMouse Bridge'...
   [UDP] Listening on port 4210...
   ```

---

## 2. iPhone Configuration (AssistiveTouch)

1. On your iPhone:
   - Go to **Settings > Accessibility > Touch > AssistiveTouch** and toggle it **ON**.
2. Pair the ESP32:
   - Go to **Settings > Bluetooth**.
   - Look for **WatchMouse Bridge** in the Other Devices list and tap to pair.
3. Adjust Sensitivity:
   - Return to **Settings > Accessibility > Touch > AssistiveTouch > Tracking Speed** to adjust pointer responsiveness to your liking.

---

## 3. Apple Watch App Setup

1. Open `app-watchos/WatchMouseRemote.xcodeproj` in Xcode.
2. Select your Apple Watch or an Apple Watch Simulator as the build destination.
3. Build and Run (**Cmd + R**).
4. In the app:
   - Tap the **Gear** icon in the top right to open **Settings**.
   - Enter your ESP32's IP or `esp32-mouse.local`.
   - Tap **"Test /status Probe"** to verify communication.
   - Adjust sensitivity (default 1.2x) and toggle **Clutch Mode** (hold-to-move) if desired.
5. Use the Watch face as a trackpad:
   - **Swipe:** Moves pointer.
   - **Tap / L-CLICK:** Primary click.
   - **R-CLICK:** Secondary click (opens AssistiveTouch context menu).
   - **Rotate Digital Crown:** Smooth vertical page scroll.

---

## 4. Wi-Fi Telemetry & Signal Mapping Probe

The firmware runs a lightweight HTTP server on port 80. You can query it from any browser or terminal on your network:

```bash
curl http://esp32-mouse.local/status
```
Example JSON Response:
```json
{
  "ip": "192.168.1.145",
  "rssi_dbm": -52,
  "channel": 6,
  "ble_connected": true,
  "uptime_s": 320,
  "free_heap": 182400
}
```
Or open `http://esp32-mouse.local` in your browser for a live web dashboard showing signal strength.

---

## 5. Wire Protocol Specification

UDP packets sent from Apple Watch to ESP32 on port `4210`:
```
dx,dy,scroll,click\n
```
- `dx`: Frame delta X (-127 to 127)
- `dy`: Frame delta Y (-127 to 127)
- `scroll`: Vertical scroll ticks (-127 to 127)
- `click`: `0` = None, `1` = Left Click, `2` = Right Click, `3` = Middle Click

## watchOS transport update (November 22, 2026)

The active iOS + Watch companion project uses `Watch/HTTPMouseClient.swift`.
The root-level Swift files predate that project layout and are not built by its Watch target.

Ordinary watchOS apps cannot open direct UDP or WebSocket connections. The original
UDP design above is superseded by **Watch URLSession HTTP → ESP32 → BLE HID → iPhone**.
See [Apple TN3135](https://developer.apple.com/documentation/technotes/tn3135-low-level-networking-on-watchos).
No custom iPhone relay is involved. watchOS may choose to route URLSession traffic
through the paired iPhone; keep the iPhone on a network that can reach the bridge too.

### Firmware v2 HTTP commands

- `GET /status`: existing telemetry plus `protocol_version: 2`, `input_transport: "http"`,
  `http_batches`, and `http_packets`. Packet counters count applied HTTP input only.
- `POST /input`, `Content-Type: text/plain`: one to sixteen `dx,dy,scroll,click` lines.
- Required headers: `X-WatchMouse-Session` (a per-launch UUID) and
  `X-WatchMouse-Sequence` (a positive, increasing 32-bit integer).
- All movement/scroll values must be integers in `-127...127`; clicks are `0...3`.
  The whole batch is validated before any mouse input is applied.
- `200`: accepted, or `{"duplicate":true}` for a repeated/older sequence in one
  of the four remembered client sessions. `400`: invalid packet/header. `413`:
  payload exceeds 1024 bytes. `409`: the bridge is not connected to a BLE host.
- Legacy UDP remains available for the existing Mac diagnostic sender.

The Watch batches movement at up to 30 requests per second, keeps one input request
in flight, combines adjacent small movements, and discards input older than half a
second. It never automatically replays failed requests, so delayed clicks are not
repeated after a timeout. HTTP latency still needs to be measured on the real Watch.
The orange trackpad message now reports HTTP/BLE failures; green indicates a
successful input request or a status response confirming compatible firmware and BLE.

### Bring-up after flashing

1. Keep the ESP32 powered. With no configured home Wi-Fi, it creates `WatchMouse-Bridge`
   (password `'<your bridge AP password here>'`, IP `192.168.4.1`); this hotspot does not provide internet.
2. Pair `WatchMouse Bridge` in the iPhone's Bluetooth settings and enable AssistiveTouch.
3. Install the updated Watch target while the Watch is reachable from Xcode.
4. Join the board hotspot on the Watch and iPhone, keeping Bluetooth enabled. Alternatively,
   configure a shared 2.4 GHz home network and use the board's assigned IP.
5. In Watch Settings, set the board IP and run the status probe. Check `BLE Connected: YES`.
6. Return to the trackpad and swipe; check pointer motion on the iPhone and increasing
   `HTTP packets` in the next probe. Test clicks on an empty area, then Crown scrolling.

Settings uses a native watchOS Form and tap-only sensitivity buttons so the Crown
scrolls the page. Trackpad Crown focus is released when navigating to Settings.
Screen wake duration remains controlled by watchOS; disabling autorotation does not
keep the display awake, and extended runtime sessions do not guarantee an always-lit screen.

### Checks

```sh
clang++ -std=c++11 -Wall -Wextra -Werror scripts/test_input_protocol.cpp -o /tmp/watchmouse-test-input
/tmp/watchmouse-test-input
cd firmware-esp32
pio run
pio run -t upload
```

From a Mac on the board network, run `python3 scripts/test_http_bridge.py 192.168.4.1`.
It tests protocol telemetry and malformed-input rejection; if BLE is connected, it
also sends zero movement and verifies duplicate suppression. It never clicks.
The pre-HTTP firmware and source snapshot are under `backups/before-http-*`.


## Remote-prepared update — deployed after approval

These changes were prepared locally while Andrew was remote. He subsequently
returned home and explicitly authorized redeployment. The ESP32 upload completed
with flash verification, and Xcode confirmed the updated app running on the physical
Watch. The debugger was detached before network testing. Device interaction and
connectivity acceptance checks remain in progress. The firmware image and deployment
record are in `output/pending-deployment/manifest.json` and `firmware.bin`.

Prepared changes:
- Crown wheel direction is reversed by default. `Reverse Crown Scroll` in Settings
  can switch it back. The new `reverseCrownScroll` preference intentionally starts
  enabled, independently of the old `invertScroll` preference. Wraparound and
  fractional Crown input are handled without an artificial large scroll jump.
- The main trackpad's title/navigation bar is removed. Settings remains accessible
  through the native toolbar gear, kept outside the trackpad hit-test area. The main page requests hidden persistent system overlays;
  Settings restores normal navigation. watchOS may retain the clock despite this
  supported preference, so clock removal is not yet confirmed on the physical Watch.
- The status button keeps its focus and label while a separate text row reports
  progress. Requests are prepared off the main thread, independent of input traffic,
  cancellable on leaving Settings, and bounded by a three-second deadline. Slow
  probe responses cannot clear a newer input error.
- Input requests have a separate deadline with request identity checks, so a late
  callback cannot clear a newer request. Failed clicks are still never replayed.
- The ESP32 closes each fully written HTTP response immediately. Its single-client
  server otherwise may wait up to five seconds for a proxy/client to close. Station
  mode disables Wi-Fi sleep to favor interactive latency while powered by USB.

Local validation passed: generic watchOS build, ESP32 build (without upload),
`scripts/test_http_client.py`, and the Crown mapping tests:

```sh
swiftc app-watchos/WatchMouseRemote/Watch/CrownScroll.swift scripts/test_crown_scroll.swift -o /tmp/watchmouse-test-crown
/tmp/watchmouse-test-crown
python3 scripts/test_http_client.py
```

Post-deployment acceptance checks on hardware: the native toolbar gear opens
Settings; Settings remains scrollable during a status request; Crown down/up maps
to the desired opposite page motion; system clock visibility; sustained pointer
motion with both Watch and iPhone able to reach the board. Network/VPN routing may
still cause timeouts and has not been changed remotely.


### Follow-up from physical testing

The inline Settings gear conflicted with trackpad hit-testing on the physical Watch.
It has been returned to the native toolbar, with an empty title to minimize chrome.
The shared Watch scheme now has Debug executable disabled for independent hardware
trials; re-enable it explicitly when a debugger is needed. Network changes disrupted
previous attached sessions, so do not pause/detach a live trial after changing Wi-Fi.

Opening the USB serial port also reset the board during bring-up, briefly dropping
its hotspot. Avoid reopening the monitor while measuring connection reliability.
The iPhone Safari `/status` check was reliable. The offline Mac test joined the AP
but did not capture a valid status response and yielded no latency measurements.

The input URLSession now performs a longer asynchronous GET `/status` warm-up before
sending mouse input. It allows up to ten seconds for route setup; the three-second
input watchdog still bounds stale commands. Input during warm-up is discarded, not
replayed later. A network failure automatically schedules another warm-up while the app is active, with retry delays increasing from 0.5 to 8 seconds. Returning to the app also starts a fresh warm-up. The
trackpad displays `Connecting to bridge…` while this occurs. This is a targeted
network recovery change; sustained physical reliability is still being checked.

`python3 scripts/test_http_warmup.py` verifies that a four-second connection setup
keeps the main event loop responsive and does not replay clicks collected earlier.


### Tap-to-click and automatic recovery

The main trackpad uses tap-to-left-click; dedicated left/right click buttons were
removed to leave more surface area. Tap and drag gestures are exclusive, so a
pointer drag does not also trigger a click. Decorative overlays do not intercept
input. The optional clutch control remains available.

Crown speed defaults to 4x and is adjustable in Settings from 0.5x to 10x.
Fractional motion from the old direction is cleared when reversing the Crown.

Network failures trigger asynchronous reconnect attempts without another tap.
Retries stop while the app is inactive and restart on return. This is foreground
recovery, not an unrestricted watchOS background service. Failed/ambiguous clicks
are discarded and never replayed on reconnect. Hardware Wi-Fi routing remains a
separate limitation; local tests cannot establish end-to-end reliability.

`python3 scripts/test_http_reconnect.py` checks automatic recovery, inactive-state
cancellation, return-to-app recovery, and absence of click replay.


### 23 November: click delivery and stronger scrolling

Physical testing confirmed the Watch vibrates on tap, so tap recognition fires.
The BLE mouse implementation now holds a click for 40 ms before release, then
leaves 20 ms released before another click. This replaces immediate back-to-back
press/release reports; it is a targeted timing change pending physical acceptance.
Only click packets incur this delay (at most 960 ms for a 16-click HTTP batch).
`/status.click_packets` and the Watch status probe expose the count of click packets
processed while BLE was connected. This counter does not prove the iPhone acted
on a report; AssistiveTouch button assignments still apply.

The existing stored Crown gain is doubled once, with a new upper limit of 24x.
Fresh installs consequently start at 8x. The one-time migration flag is
`crownSpeedUpgradeV2`; subsequent manual adjustments are preserved.

No system-wide screen-awake workaround was added. UIApplication's idle timer
setting applies to the companion app, and cannot keep other apps awake. The
owner is open to changing iPhone Auto-Lock if input still does not prevent sleep.
Auto-Lock has not been changed as part of this update.


Physical acceptance: owner confirmed tap-to-click working after the 40 ms press
update. Requested more scrolling again: `crownSpeedUpgradeV3` triples the stored
gain once (8x becomes 24x), raises the maximum to 64x, and changes Settings gain
steps to 1x. This is a Watch-only update; click firmware is retained.

Owner also confirmed mouse movement reawakens the iPhone. Auto-Lock remains unchanged.


### Scroll latency follow-up

A successful input request taking longer than 0.5 seconds could cause queued
wheel distance to expire. Scroll-only packets now get a bounded two-second queue
lifetime; pointer movement and clicks keep their 0.5-second expiry. Scroll packets
merge only with other scroll-only packets, updating the merged timestamp to the
latest contribution. Failed requests still clear all pending input, and input
collected during warm-up is still discarded. Existing reconnect logic and BLE
click timing are unchanged.

`test_http_scroll_latency.py` reproduces a 1.1-second successful request and checks
that all five queued wheel ticks arrive while stale pointer movement and a click
are discarded. `crownSpeedUpgradeV4` doubles stored Crown gain once (24x becomes
48x), within the existing 64x limit. The previous deployed Watch sources are saved
under `backups/working-clicks-before-scroll-queue-20261123-212741/Watch`, verified
against the recorded deployed hashes before testing this follow-up.


The owner reported worse scrolling after the V4 queue experiment. It is being
rolled back: HTTPMouseClient restored byte-for-byte from the previous deployed
source, all pending input again expires after 0.5 seconds, and V5 resets persisted
Crown gain once to the previous 24x. Click firmware and automatic reconnection
are unchanged. The two-second queue experiment was not accepted on hardware.
`test_http_scroll_latency.py` now checks that old wheel input is discarded after
a slow request, protecting against a possible delayed backlog; the exact cause of the worse hardware behavior is unconfirmed.
