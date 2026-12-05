import SwiftUI

struct BridgeStatusResponse: Codable {
    let ip: String?
    let rssi_dbm: Int?
    let channel: Int?
    let ble_connected: Bool?
    let uptime_s: Int?
    let free_heap: Int?
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var udpClient: UDPClient

    @AppStorage("targetHost") private var targetHost: String = "192.168.4.1"
    @AppStorage("targetPort") private var targetPort: Int = 4210
    @AppStorage("mouseSensitivity") private var sensitivity: Double = 1.2
    @AppStorage("invertScroll") private var invertScroll: Bool = false
    @AppStorage("clutchMode") private var clutchMode: Bool = false

    // Live HTTP probe test state
    @State private var isTestingConnection: Bool = false
    @State private var testResult: String? = nil
    @State private var bridgeStatus: BridgeStatusResponse? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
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
                    Slider(value: $sensitivity, in: 0.5...3.0, step: 0.1)
                }

                // Toggles
                Toggle("Clutch Mode", isOn: $clutchMode)
                    .font(.caption)

                Toggle("Invert Scroll", isOn: $invertScroll)
                    .font(.caption)

                Divider()

                // Diagnostic Wi-Fi & BLE Status Probe
                Button(action: probeBridgeStatus) {
                    HStack {
                        if isTestingConnection {
                            ProgressView()
                                .scaleEffect(0.7)
                        } else {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                        }
                        Text("Test /status Probe")
                            .font(.caption)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                if let status = bridgeStatus {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("IP: \(status.ip ?? "Unknown")")
                        Text("RSSI: \(status.rssi_dbm ?? 0) dBm (Ch \(status.channel ?? 0))")
                        Text("BLE Connected: \(status.ble_connected == true ? "YES" : "NO")")
                        Text("Uptime: \(status.uptime_s ?? 0)s")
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

                Spacer(minLength: 10)

                Button("Done") {
                    udpClient.updateTarget(host: targetHost, port: UInt16(targetPort))
                    dismiss()
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 8)
        }
        .navigationTitle("Settings")
    }

    private func probeBridgeStatus() {
        guard !targetHost.isEmpty else {
            testResult = "Error: Enter a host/IP first"
            return
        }

        isTestingConnection = true
        testResult = nil
        bridgeStatus = nil

        let urlString: String
        if targetHost.contains("://") {
            urlString = "\(targetHost)/status"
        } else {
            urlString = "http://\(targetHost)/status"
        }

        guard let url = URL(string: urlString) else {
            testResult = "Invalid URL"
            isTestingConnection = false
            return
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 3.0

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                self.isTestingConnection = false
                if let error = error {
                    self.testResult = "Failed: \(error.localizedDescription)"
                    return
                }

                guard let data = data else {
                    self.testResult = "No data received"
                    return
                }

                do {
                    let decoded = try JSONDecoder().decode(BridgeStatusResponse.self, from: data)
                    self.bridgeStatus = decoded
                } catch {
                    self.testResult = "JSON Parse error: \(error.localizedDescription)"
                }
            }
        }.resume()
    }
}
