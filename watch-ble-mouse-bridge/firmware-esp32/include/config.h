#pragma once

#include <Arduino.h>

// =========================================================================
// Network 1: Home / Primary 2.4 GHz Wi-Fi
// =========================================================================
#define WIFI_SSID           "YOUR_HOME_WIFI_SSID"
#define WIFI_PASSWORD       "YOUR_HOME_WIFI_PASSWORD"

// =========================================================================
// Network 2: iPhone Personal Hotspot (Full 5G/LTE Cellular Internet on the go)
// Enable "Maximize Compatibility" in iPhone Settings > Personal Hotspot
// =========================================================================
#define HOTSPOT_SSID        "<your hotspot SSID here>"
#define HOTSPOT_PASSWORD    "<your hotspot password here>"

// Time to scan for known networks before falling back to SoftAP (milliseconds)
#define SCAN_TIMEOUT_MS     8000

// =========================================================================
// Network 3: Standalone SoftAP Fallback (Offline / No cellular in range)
// ESP32 creates its own isolated private hotspot with zero external dependencies.
// =========================================================================
#define AP_SSID             "WatchMouse-Bridge"
#define AP_PASSWORD         "<your bridge AP password here>"      // Min 8 chars
#define AP_CHANNEL          6
#define AP_STATIC_IP        IPAddress(192, 168, 4, 1)

// =========================================================================
// Network & UDP Settings
// =========================================================================
#define UDP_PORT            4210
#define MDNS_HOSTNAME       "esp32-mouse"       // Reachable at esp32-mouse.local
#define HTTP_PORT           80

// =========================================================================
// Bluetooth HID Settings
// =========================================================================
#define BLE_DEVICE_NAME     "WatchMouse Bridge"
#define BLE_MANUFACTURER    "ELEGOO / ESP32"
#define BLE_BATTERY_LEVEL   100

// =========================================================================
// Packet Parsing Constraints
// =========================================================================
#define PACKET_BUFFER_SIZE  128
#define CLAMP_MIN           -127
#define CLAMP_MAX           127
