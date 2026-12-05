#include <Arduino.h>
#include <WiFi.h>
#include <WiFiMulti.h>
#include <WiFiUdp.h>
#include <ESPmDNS.h>
#include <WebServer.h>
#include <ArduinoJson.h>

// BLE Mouse with NimBLE backend
#define USE_NIMBLE
#include <BleMouse.h>

#include "config.h"
#include "input_protocol.h"

// Hardware & Service instances
BleMouse bleMouse(BLE_DEVICE_NAME, BLE_MANUFACTURER, BLE_BATTERY_LEVEL);
WiFiMulti wifiMulti;
WiFiUDP udp;
WebServer server(HTTP_PORT);

// Buffer for incoming UDP packets
char packetBuffer[PACKET_BUFFER_SIZE];

// Track connection state
bool isSoftAPMode = false;
bool previousBleState = false;
unsigned long lastTelemetryLog = 0;
unsigned long httpBatches = 0;
unsigned long httpPackets = 0;
unsigned long clickPackets = 0;
struct InputSession { String id; uint32_t sequence = 0; };
InputSession inputSessions[4];
size_t nextInputSession = 0;

void sendResponse(int code, const char* type, const String& body) {
    server.send(code, type, body);
    // WebServer serves one client at a time. Do not let a Watch/iPhone proxy
    // hold that slot through HTTP_MAX_CLOSE_WAIT after a complete response.
    server.client().stop();
}

void applyMousePacket(const MousePacket& packet) {
    if (!bleMouse.isConnected()) return;
    if (packet.dx || packet.dy || packet.scroll)
        bleMouse.move(packet.dx, packet.dy, packet.scroll);
    if (packet.click >= 1 && packet.click <= 3) ++clickPackets;
    if (packet.click == 1) bleMouse.click(MOUSE_LEFT);
    else if (packet.click == 2) bleMouse.click(MOUSE_RIGHT);
    else if (packet.click == 3) bleMouse.click(MOUSE_MIDDLE);
}

// Supported by normal watchOS apps through URLSession. A bounded CSV batch
// retains input ordering while avoiding a separate request for every gesture frame.
void handleInput() {
    String client = server.header("X-WatchMouse-Session");
    String sequenceText = server.header("X-WatchMouse-Sequence");
    uint64_t sequence = 0;
    bool validClient = client.length() > 0 && client.length() <= 36;
    for (size_t i = 0; i < client.length(); ++i)
        validClient &= isalnum(static_cast<unsigned char>(client[i])) || client[i] == '-';
    if (!validClient || sequenceText.isEmpty() || sequenceText.length() > 10) {
        sendResponse(400, "text/plain", "Missing or invalid session/sequence"); return;
    }
    for (size_t i = 0; i < sequenceText.length(); ++i) {
        char c = sequenceText[i];
        if (c < '0' || c > '9') { sendResponse(400, "text/plain", "Invalid sequence"); return; }
        sequence = sequence * 10 + c - '0';
    }
    if (sequence == 0 || sequence > UINT32_MAX) {
        sendResponse(400, "text/plain", "Invalid sequence"); return;
    }
    const String& body = server.arg("plain");
    if (body.length() > 1024) { sendResponse(413, "text/plain", "Batch too large"); return; }
    MousePacket packets[16];
    size_t count = 0;
    if (!parseMouseBatch(body.c_str(), body.length(), packets, 16, count)) {
        sendResponse(400, "text/plain", "Expected up to 16 dx,dy,scroll,click lines"); return;
    }
    InputSession* session = nullptr;
    for (auto& existing : inputSessions) if (existing.id == client) session = &existing;
    if (session && sequence <= session->sequence) {
        sendResponse(200, "application/json", "{\"duplicate\":true}"); return;
    }
    if (!bleMouse.isConnected()) {
        sendResponse(409, "text/plain", "Pair WatchMouse Bridge to the iPhone and enable AssistiveTouch"); return;
    }
    if (!session) {
        session = &inputSessions[nextInputSession++ % 4];
        session->id = client;
    }
    session->sequence = sequence;
    for (size_t i = 0; i < count; ++i) applyMousePacket(packets[i]);
    ++httpBatches;
    httpPackets += count;
    sendResponse(200, "application/json", "{\"accepted\":" + String(count) + "}");
}

// Helper: clamp values to signed 8-bit range (-127 to 127)
static inline int clamp8(int val) {
    if (val < CLAMP_MIN) return CLAMP_MIN;
    if (val > CLAMP_MAX) return CLAMP_MAX;
    return val;
}

// ---------------------------------------------------------------------------
// HTTP Endpoint: /status (JSON Telemetry & Signal Probe)
// ---------------------------------------------------------------------------
void handleStatus() {
    StaticJsonDocument<512> doc;
    
    IPAddress currentIP = isSoftAPMode ? WiFi.softAPIP() : WiFi.localIP();
    doc["mode"] = isSoftAPMode ? "SoftAP" : "Station";
    doc["ssid"] = isSoftAPMode ? AP_SSID : WiFi.SSID();
    doc["ip"] = currentIP.toString();
    doc["rssi_dbm"] = isSoftAPMode ? 0 : WiFi.RSSI();
    doc["channel"] = isSoftAPMode ? AP_CHANNEL : WiFi.channel();
    doc["ble_connected"] = bleMouse.isConnected();
    doc["uptime_s"] = millis() / 1000;
    doc["free_heap"] = ESP.getFreeHeap();
    doc["input_transport"] = "http";
    doc["protocol_version"] = 2;
    doc["http_batches"] = httpBatches;
    doc["http_packets"] = httpPackets;
    doc["click_packets"] = clickPackets;

    String jsonResponse;
    serializeJson(doc, jsonResponse);
    
    server.sendHeader("Access-Control-Allow-Origin", "*");
    sendResponse(200, "application/json", jsonResponse);
}

// ---------------------------------------------------------------------------
// HTTP Endpoint: / (Web Dashboard)
// ---------------------------------------------------------------------------
void handleRoot() {
    IPAddress currentIP = isSoftAPMode ? WiFi.softAPIP() : WiFi.localIP();

    String html = "<!DOCTYPE html><html><head><title>WatchMouse Bridge</title>";
    html += "<meta name='viewport' content='width=device-width, initial-scale=1'>";
    html += "<style>body{font-family:-apple-system,sans-serif;margin:40px;background:#121212;color:#eee;}";
    html += ".card{background:#1e1e1e;border-radius:12px;padding:24px;max-width:480px;margin:auto;box-shadow:0 8px 24px rgba(0,0,0,0.5);}";
    html += "h1{font-size:20px;margin-bottom:16px;color:#4da3ff;}";
    html += ".metric{display:flex;justify-content:space-between;padding:8px 0;border-bottom:1px solid #333;}";
    html += ".badge{padding:4px 8px;border-radius:6px;font-weight:600;}";
    html += ".ok{background:#1e4620;color:#66bb6a;} .err{background:#4a1c1c;color:#ef5350;}";
    html += "</style></head><body><div class='card'>";
    html += "<h1>WatchMouse Bridge Status</h1>";
    
    html += "<div class='metric'><span>Wi-Fi Mode:</span><b>" + String(isSoftAPMode ? "Standalone Hotspot (SoftAP)" : "Connected (Station)") + "</b></div>";
    html += "<div class='metric'><span>Connected SSID:</span><b>" + String(isSoftAPMode ? AP_SSID : WiFi.SSID()) + "</b></div>";
    html += "<div class='metric'><span>IP Address:</span><b>" + currentIP.toString() + "</b></div>";
    if (!isSoftAPMode) {
        html += "<div class='metric'><span>Signal (RSSI):</span><b>" + String((long)WiFi.RSSI()) + " dBm</b></div>";
    }
    html += "<div class='metric'><span>Channel:</span><b>" + String((long)(isSoftAPMode ? AP_CHANNEL : WiFi.channel())) + "</b></div>";
    html += "<div class='metric'><span>BLE Mouse:</span><span class='badge " + String(bleMouse.isConnected() ? "ok'>Connected" : "err'>Advertising...") + "</span></div>";
    html += "<div class='metric'><span>Uptime:</span><b>" + String(millis() / 1000) + " s</b></div>";
    html += "<p style='margin-top:20px;font-size:12px;color:#888;'>Watch input: POST /input (HTTP)<br>HTTP packets: " + String(httpPackets) + "<br>Legacy UDP Port: " + String(UDP_PORT) + "<br>mDNS: " + String(MDNS_HOSTNAME) + ".local</p>";
    html += "</div></body></html>";
    
    sendResponse(200, "text/html", html);
}

// ---------------------------------------------------------------------------
// SoftAP Starter (Fallback Mode)
// ---------------------------------------------------------------------------
void startSoftAP() {
    isSoftAPMode = true;
    WiFi.disconnect(true);
    WiFi.mode(WIFI_AP);
    
    IPAddress gateway(192, 168, 4, 1);
    IPAddress subnet(255, 255, 255, 0);
    WiFi.softAPConfig(AP_STATIC_IP, gateway, subnet);

    bool apCreated = false;
    if (strlen(AP_PASSWORD) >= 8) {
        apCreated = WiFi.softAP(AP_SSID, AP_PASSWORD, AP_CHANNEL);
    } else {
        apCreated = WiFi.softAP(AP_SSID, NULL, AP_CHANNEL);
    }

    if (apCreated) {
        Serial.println("\n[SoftAP] Standalone Private Hotspot Active!");
        Serial.printf("        SSID:     %s\n", AP_SSID);
        Serial.printf("        Password: %s\n", strlen(AP_PASSWORD) >= 8 ? AP_PASSWORD : "(Open)");
        Serial.print("        IP:       ");
        Serial.println(WiFi.softAPIP());
    } else {
        Serial.println("[SoftAP] Error starting hotspot!");
    }
}

// ---------------------------------------------------------------------------
// Wi-Fi Multi-Network Routine (Home Wi-Fi -> iPhone Hotspot -> SoftAP)
// ---------------------------------------------------------------------------
void initWiFi() {
    Serial.println("\n[Wi-Fi] Initializing Tri-Architecture Network Manager...");
    WiFi.mode(WIFI_STA);

    // Register known networks
    if (strlen(WIFI_SSID) > 0 && strcmp(WIFI_SSID, "YOUR_HOME_WIFI_SSID") != 0) {
        wifiMulti.addAP(WIFI_SSID, WIFI_PASSWORD);
        Serial.printf("[Wi-Fi] Added Profile: Home ('%s')\n", WIFI_SSID);
    }
    if (strlen(HOTSPOT_SSID) > 0) {
        wifiMulti.addAP(HOTSPOT_SSID, HOTSPOT_PASSWORD);
        Serial.printf("[Wi-Fi] Added Profile: Hotspot ('%s')\n", HOTSPOT_SSID);
    }

    // Attempt connecting to strongest known network
    Serial.print("[Wi-Fi] Scanning for known networks");
    unsigned long startTime = millis();
    while (wifiMulti.run() != WL_CONNECTED && millis() - startTime < SCAN_TIMEOUT_MS) {
        delay(500);
        Serial.print(".");
    }

    if (WiFi.status() == WL_CONNECTED) {
        isSoftAPMode = false;
        WiFi.setSleep(false); // Favor interactive latency when powered over USB.
        Serial.printf("\n[Wi-Fi] Connected to '%s'!\n", WiFi.SSID().c_str());
        Serial.print("[Wi-Fi] Assigned IP: ");
        Serial.println(WiFi.localIP());
        Serial.printf("[Wi-Fi] Signal: %ld dBm, Channel: %ld\n", (long)WiFi.RSSI(), (long)WiFi.channel());
    } else {
        Serial.println("\n[Wi-Fi] No known networks in range. Falling back to SoftAP...");
        startSoftAP();
    }

    // Start mDNS Responder
    if (MDNS.begin(MDNS_HOSTNAME)) {
        Serial.printf("[mDNS] Responder started: http://%s.local\n", MDNS_HOSTNAME);
        MDNS.addService("http", "tcp", HTTP_PORT);
        MDNS.addService("watchmouse", "udp", UDP_PORT);
    } else {
        Serial.println("[mDNS] Failed to start responder");
    }
}

// ---------------------------------------------------------------------------
// Arduino Setup
// ---------------------------------------------------------------------------
void setup() {
    Serial.begin(115200);
    delay(1000);
    Serial.println("\n==========================================");
    Serial.println("  Watch-to-iPhone BLE Mouse & Wi-Fi Bridge");
    Serial.println("==========================================");

    // 1. Initialize BLE HID Mouse
    Serial.printf("[BLE] Starting BLE HID Mouse as '%s'...\n", BLE_DEVICE_NAME);
    bleMouse.begin();

    // 2. Connect Wi-Fi (Multi-Network -> SoftAP Fallback)
    initWiFi();

    // 3. Start UDP Listener on specified port
    Serial.printf("[UDP] Listening on port %d...\n", UDP_PORT);
    udp.begin(UDP_PORT);

    // 4. Setup HTTP Status Server
    server.on("/", HTTP_GET, handleRoot);
    server.on("/status", HTTP_GET, handleStatus);
    const char* inputHeaders[] = {"X-WatchMouse-Session", "X-WatchMouse-Sequence"};
    server.collectHeaders(inputHeaders, 2);
    server.on("/input", HTTP_POST, handleInput);
    server.begin();
    Serial.printf("[HTTP] Web server started on port %d\n", HTTP_PORT);
    Serial.println("[HTTP] Watch input protocol v2: POST /input, up to 16 CSV packets per batch");
}

// ---------------------------------------------------------------------------
// Arduino Main Loop
// ---------------------------------------------------------------------------
void loop() {
    // 1. Handle HTTP client requests
    server.handleClient();

    // 2. Monitor BLE connection changes
    bool isConnected = bleMouse.isConnected();
    if (isConnected != previousBleState) {
        if (isConnected) {
            Serial.println("[BLE] Device connected to iPhone!");
        } else {
            Serial.println("[BLE] iPhone disconnected. Advertising...");
        }
        previousBleState = isConnected;
    }

    // 3. Parse incoming UDP Mouse Packets
    // Expected wire format: dx,dy,scroll,click\n (e.g., "12,-4,0,0\n")
    int packetSize = udp.parsePacket();
    if (packetSize > 0) {
        int len = udp.read(packetBuffer, PACKET_BUFFER_SIZE - 1);
        if (len > 0) {
            packetBuffer[len] = '\0';
            
            int rawDx = 0, rawDy = 0, rawScroll = 0, clickCode = 0;
            int parsed = sscanf(packetBuffer, "%d,%d,%d,%d", &rawDx, &rawDy, &rawScroll, &clickCode);
            
            if (parsed >= 4) {
                int dx = clamp8(rawDx);
                int dy = clamp8(rawDy);
                int scroll = clamp8(rawScroll);

                applyMousePacket({dx, dy, scroll, clickCode});
            }
        }
    }

    // 4. Periodic Console Telemetry (every 10 seconds)
    if (millis() - lastTelemetryLog > 10000) {
        lastTelemetryLog = millis();
        Serial.printf("[HTTP] Batches: %lu | Mouse packets: %lu\n", httpBatches, httpPackets);
        if (!isSoftAPMode) {
            if (WiFi.status() == WL_CONNECTED) {
                Serial.printf("[Probe] RSSI: %ld dBm | Ch: %ld | BLE: %s | FreeHeap: %lu B\n",
                              (long)WiFi.RSSI(),
                              (long)WiFi.channel(),
                              bleMouse.isConnected() ? "CONNECTED" : "ADVERTISING",
                              (unsigned long)ESP.getFreeHeap());
            } else {
                Serial.println("[Probe] Wi-Fi lost. Attempting multi-network reconnection...");
                wifiMulti.run();
            }
        } else {
            Serial.printf("[SoftAP] Clients: %d | BLE: %s | FreeHeap: %lu B\n",
                          WiFi.softAPgetStationNum(),
                          bleMouse.isConnected() ? "CONNECTED" : "ADVERTISING",
                          (unsigned long)ESP.getFreeHeap());
        }
    }
}
