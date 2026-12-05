# WatchMouse — archive snapshot

Clean snapshot pushed December 5, 2026. The source of truth remains the
originals on Andrew's ONEFIVE share (`30. Stuff to Send to iPhone (iPAs build
enhanced)/WatchMouse/`). This snapshot was staged from the verified rescue
copy on the NUC's SSD after the ONEFIVE drive's USB link began faulting on
December 5, 2026; the original drive was not touched.

WatchMouse lets an Apple Watch drive a mouse pointer on an iPhone: the Watch
app sends input over HTTP/UDP to an ESP32 bridge, which forwards BLE HID
mouse reports to the iPhone for AssistiveTouch. The project's own detailed
README is at `watch-ble-mouse-bridge/README.md`.

## What's in this snapshot

- `WatchMouse-Weekly-Renewal-Prompt.txt` — the standing prompt for the
  weekly re-signing/renewal of the sideloaded iPhone + Watch apps (free
  Personal Team profiles expire after seven days).
- `watch-ble-mouse-bridge/app-watchos/` — the Xcode project
  (WatchMouseRemote) with the watchOS, iOS companion, and shared Swift
  sources.
- `watch-ble-mouse-bridge/firmware-esp32/` — the ESP32 bridge firmware
  (PlatformIO): `src/main.cpp`, the BleMouse library, headers, and
  `platformio.ini`.
- `watch-ble-mouse-bridge/ESP32Case/` — the OpenSCAD source and notes for
  the 3D-printed ESP32 case.
- `watch-ble-mouse-bridge/scripts/` — the HTTP/UDP/input-protocol test
  scripts used during development.

## Excluded from this snapshot

- `firmware-esp32/.pio/` — the PlatformIO build tree (~920 generated
  files: object files and downloaded libraries).
- `backups/` — dated pre-change source backups kept inside the project.
- `output/` — runtime outputs, including the compiled `firmware.bin` and
  deployment manifests.
- The three `ESP32Case/*.stl` models and the six `ESP32Case/*.avif`
  product photos — binary files this text snapshot can't carry; the
  `.scad` source that generates the case is included.
- Xcode `xcuserdata/` state and `.DS_Store` files.

## Secrets audit

- `firmware-esp32/include/config.h` in the originals holds live credential
  values (a phone-hotspot SSID and password, and the bridge SoftAP
  password). In this snapshot only, those values are replaced with
  `<...>` placeholders — the same placeholders are applied where the
  bridge README quoted the SoftAP password. The home Wi-Fi entries were
  already placeholders. Live files were not modified.
- `WatchMouse-Weekly-Renewal-Prompt.txt` and the Xcode project named
  Andrew's Apple Personal Team ID and the iPhone/Watch device UDIDs. In
  this snapshot only, those are replaced with `<...>` placeholders.
- `ESP32Case/README.md` contains GVSU Tech Showcase's public 3D-print
  submission email and phone — published institutional contact info, not
  a secret, kept as-is.
- No API keys or tokens were found anywhere else in the snapshot.
