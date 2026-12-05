import Foundation
import Network
import Combine

/// UDP Client using Apple's Network.framework to stream mouse delta packets to ESP32
final class UDPClient: ObservableObject {
    @Published var isReady: Bool = false
    @Published var lastError: String? = nil

    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "com.watchmouse.udp.queue", qos: .userInteractive)
    
    private var currentHost: String = ""
    private var currentPort: UInt16 = 4210

    init(host: String = "esp32-mouse.local", port: UInt16 = 4210) {
        updateTarget(host: host, port: port)
    }

    deinit {
        disconnect()
    }

    func updateTarget(host: String, port: UInt16) {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedHost != currentHost || port != currentPort || connection == nil else {
            return
        }
        
        currentHost = trimmedHost
        currentPort = port
        reconnect()
    }

    private func reconnect() {
        disconnect()

        guard !currentHost.isEmpty else { return }

        let nwHost = NWEndpoint.Host(currentHost)
        let nwPort = NWEndpoint.Port(rawValue: currentPort) ?? NWEndpoint.Port(integerLiteral: 4210)
        let params = NWParameters.udp
        
        // Fast transmission, no keepalive required for pure UDP
        params.allowFastOpen = true

        let conn = NWConnection(host: nwHost, port: nwPort, using: params)
        
        conn.stateUpdateHandler = { [weak self] state in
            DispatchQueue.main.async {
                switch state {
                case .ready:
                    self?.isReady = true
                    self?.lastError = nil
                case .failed(let error):
                    self?.isReady = false
                    self?.lastError = error.localizedDescription
                case .cancelled:
                    self?.isReady = false
                case .waiting(let error):
                    self?.isReady = false
                    self?.lastError = error.localizedDescription
                default:
                    self?.isReady = false
                }
            }
        }

        conn.start(queue: queue)
        self.connection = conn
    }

    func disconnect() {
        if let conn = connection {
            conn.cancel()
            connection = nil
            DispatchQueue.main.async {
                self.isReady = false
            }
        }
    }

    /// Sends a mouse packet formatted as "dx,dy,scroll,click\n"
    /// Clamps dx/dy to -127...127
    func send(dx: Int, dy: Int, scroll: Int = 0, click: Int = 0) {
        guard let connection = connection else { return }

        let clampedDx = max(-127, min(127, dx))
        let clampedDy = max(-127, min(127, dy))
        let clampedScroll = max(-127, min(127, scroll))

        let payload = "\(clampedDx),\(clampedDy),\(clampedScroll),\(click)\n"
        guard let data = payload.data(using: .utf8) else { return }

        connection.send(content: data, completion: .contentProcessed { [weak self] error in
            if let error = error {
                DispatchQueue.main.async {
                    self?.lastError = error.localizedDescription
                }
            }
        })
    }
}
