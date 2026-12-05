import SwiftUI

struct iOSContentView: View {
    @AppStorage("targetHost") private var targetHost: String = "192.168.4.1"
    @AppStorage("targetPort") private var targetPort: Int = 4210
    @State private var pingStatus: String = "Ready"

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Image(systemName: "applewatch.radiowaves.left.and.right")
                    .font(.system(size: 60))
                    .foregroundColor(.blue)

                VStack(spacing: 8) {
                    Text("WatchMouse Bridge Companion")
                        .font(.title2)
                        .fontWeight(.bold)
                    Text("This iPhone app hosts and syncs the WatchMouse app to your Apple Watch.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("BRIDGE CONFIGURATION")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    HStack {
                        Text("ESP32 Target:")
                        Spacer()
                        TextField("IP", text: $targetHost)
                            .multilineTextAlignment(.trailing)
                            .font(.system(.body, design: .monospaced))
                    }
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(10)
                }
                .padding(.horizontal)

                Button(action: testConnection) {
                    HStack {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                        Text("Test ESP32 /status Probe")
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(12)
                }
                .padding(.horizontal)

                Text(pingStatus)
                    .font(.caption)
                    .foregroundColor(.secondary)

                Spacer()

                Text("Check your Apple Watch screen to launch the wrist trackpad!")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .padding(.bottom)
            }
            .padding(.top, 40)
            .navigationTitle("WatchMouse")
        }
    }

    private func testConnection() {
        pingStatus = "Testing..."
        guard let url = URL(string: "http://\(targetHost)/status") else {
            pingStatus = "Invalid URL"
            return
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 3.0

        URLSession.shared.dataTask(with: req) { data, _, err in
            DispatchQueue.main.async {
                if let err = err {
                    self.pingStatus = "Failed: \(err.localizedDescription)"
                } else if let data = data, let str = String(data: data, encoding: .utf8) {
                    self.pingStatus = "Connected! \(str)"
                } else {
                    self.pingStatus = "No response"
                }
            }
        }.resume()
    }
}
