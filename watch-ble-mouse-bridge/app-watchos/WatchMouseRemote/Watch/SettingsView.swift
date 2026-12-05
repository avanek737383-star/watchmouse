import SwiftUI

struct BridgeStatusResponse: Codable {
    let ip: String?
    let rssi_dbm: Int?
    let channel: Int?
    let ble_connected: Bool?
    let uptime_s: Int?
    let free_heap: Int?
    let protocol_version: Int?
    let http_packets: Int?
    let click_packets: Int?
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var mouseClient: HTTPMouseClient

    @AppStorage("targetHost") private var targetHost: String = "192.168.4.1"
    @AppStorage("mouseSensitivity") private var sensitivity: Double = 1.2
    @AppStorage("reverseCrownScroll") private var reverseCrownScroll: Bool = true
    @AppStorage("crownScrollSpeed") private var crownScrollSpeed: Double = 4
    @AppStorage("clutchMode") private var clutchMode: Bool = false

    // Live HTTP probe test state
    @State private var isTestingConnection: Bool = false
    @State private var testResult: String? = nil
    @State private var bridgeStatus: BridgeStatusResponse? = nil
    @State private var activeProbe = UUID()

    var body: some View {
        Form {
                // Bridge Connection Section
                Text("ESP32 BRIDGE")
                    .font(.caption2)
                    .foregroundColor(.secondary)

                TextField("Host (IP or mDNS)", text: $targetHost)
                    .textContentType(.none)
                    .font(.system(size: 13, design: .monospaced))

                // Sensitivity
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Sensitivity")
                            .font(.caption)
                        Spacer()
                        Text(String(format: "%.1fx", sensitivity))
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.blue)
                    }
                    HStack(spacing: 12) {
                        Button {
                            sensitivity = max(0.5, (sensitivity * 10 - 1).rounded() / 10)
                        } label: {
                            Image(systemName: "minus")
                                .frame(maxWidth: .infinity, minHeight: 32)
                        }
                        .disabled(sensitivity <= 0.5)
                        .accessibilityLabel("Decrease sensitivity")

                        Button {
                            sensitivity = min(3.0, (sensitivity * 10 + 1).rounded() / 10)
                        } label: {
                            Image(systemName: "plus")
                                .frame(maxWidth: .infinity, minHeight: 32)
                        }
                        .disabled(sensitivity >= 3.0)
                        .accessibilityLabel("Increase sensitivity")
                    }
                    .buttonStyle(.bordered)
                }

                // Toggles
                Toggle("Clutch Mode", isOn: $clutchMode)
                    .font(.caption)

                Toggle("Reverse Crown Scroll", isOn: $reverseCrownScroll)
                    .font(.caption)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Crown Scroll Speed").font(.caption)
                        Spacer()
                        Text(String(format: "%.1fx", crownScrollSpeed))
                            .font(.caption.monospacedDigit())
                    }
                    HStack(spacing: 12) {
                        Button {
                            crownScrollSpeed = max(0.5, crownScrollSpeed - 1)
                        } label: {
                            Image(systemName: "minus").frame(maxWidth: .infinity, minHeight: 32)
                        }
                        .disabled(crownScrollSpeed <= 0.5)
                        .accessibilityLabel("Decrease Crown scroll speed")
                        Button {
                            crownScrollSpeed = min(64, crownScrollSpeed + 1)
                        } label: {
                            Image(systemName: "plus").frame(maxWidth: .infinity, minHeight: 32)
                        }
                        .disabled(crownScrollSpeed >= 64)
                        .accessibilityLabel("Increase Crown scroll speed")
                    }
                    .buttonStyle(.bordered)
                }

                Divider()

                // Diagnostic Wi-Fi & BLE Status Probe
                Button(action: probeBridgeStatus) {
                    HStack {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                        Text("Test /status Probe")
                            .font(.caption)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                // Stable button focus while the request runs: duplicate taps are ignored.
                if isTestingConnection {
                    Text("Testing… You can keep scrolling.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                if let status = bridgeStatus {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("IP: \(status.ip ?? "Unknown")")
                        Text("RSSI: \(status.rssi_dbm ?? 0) dBm (Ch \(status.channel ?? 0))")
                        Text("BLE Connected: \(status.ble_connected == true ? "YES" : "NO")")
                        Text("Uptime: \(status.uptime_s ?? 0)s")
                        Text("HTTP packets: \(status.http_packets ?? 0)")
                        if let clicks = status.click_packets { Text("Click packets: \(clicks)") }
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .padding(8)
                    .background(Color.green.opacity(0.15))
                    .cornerRadius(8)
                } else if let error = testResult {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundColor(.red)
                }

                Button("Done") {
                    mouseClient.updateTarget(host: targetHost)
                    dismiss()
                }
                .frame(maxWidth: .infinity)
        }
        .navigationTitle("Settings")
        .toolbar(.visible, for: .navigationBar)
        .persistentSystemOverlays(.visible)
        .onDisappear {
            activeProbe = UUID()
            mouseClient.cancelStatusProbe()
            isTestingConnection = false
        }
    }

    private func probeBridgeStatus() {
        guard !isTestingConnection else { return }
        guard !targetHost.isEmpty else {
            testResult = "Error: Enter a host/IP first"
            return
        }

        isTestingConnection = true
        let requestID = UUID()
        activeProbe = requestID
        testResult = nil
        bridgeStatus = nil

        mouseClient.updateTarget(host: targetHost)
        mouseClient.probeStatus(host: targetHost) { result in
            guard activeProbe == requestID else { return }
            isTestingConnection = false
            switch result {
            case .success(let status): bridgeStatus = status
            case .failure(let error): testResult = "Failed: \(error.localizedDescription)"
            }
        }
    }
}
