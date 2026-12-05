import Foundation
import Combine

/// URLSession HTTP is supported for ordinary watchOS apps; raw UDP is not.
final class HTTPMouseClient: ObservableObject {
    @Published private(set) var isReady = false
    @Published private(set) var isConnecting = false
    @Published private(set) var lastError: String?
    @Published private(set) var lastRequestMS: Int?

    private struct Packet {
        var dx: Int
        var dy: Int
        var scroll: Int
        let click: Int
        let created: TimeInterval
        var line: String { "\(dx),\(dy),\(scroll),\(click)\n" }
    }

    private let queue = DispatchQueue(label: "com.watchmouse.http", qos: .userInteractive)
    private let session: URLSession
    private let probeSession: URLSession
    private var timer: DispatchSourceTimer?
    private var endpoint: URL?
    private var pending: [Packet] = []
    private var activeTask: URLSessionDataTask?
    private var activeInputID: UUID?
    private var probeTask: URLSessionDataTask?
    private var probeID: UUID?
    private var probeCompletion: ((Result<BridgeStatusResponse, Error>) -> Void)?
    private var inputRevision: UInt64 = 0
    private var probeInputRevision: UInt64 = 0
    private var generation = UUID()
    private var sessionID = UUID().uuidString
    private var sequence: UInt32 = 0
    private var retryAfter: TimeInterval = 0
    private var warmingUp = false
    private var connectionConfirmed = false
    private var foregroundActive = true
    private var recoveryDelay: TimeInterval = 0.5

    init() {
        session = URLSession(configuration: Self.configuration(resourceTimeout: 12))
        // A probe must not queue behind a stalled movement request.
        probeSession = URLSession(configuration: Self.configuration())
    }

    private static func configuration(resourceTimeout: TimeInterval = 3) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 2
        config.timeoutIntervalForResource = resourceTimeout
        config.httpMaximumConnectionsPerHost = 1
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.allowsCellularAccess = false
        return config
    }

    deinit {
        timer?.cancel()
        session.invalidateAndCancel()
        probeSession.invalidateAndCancel()
    }

    static func url(host: String, path: String) -> URL? {
        let text = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty,
              var parts = URLComponents(string: text.contains("://") ? text : "http://\(text)"),
              parts.scheme == "http" || parts.scheme == "https",
              let name = parts.host, !name.isEmpty,
              parts.user == nil, parts.password == nil else { return nil }
        parts.path = path
        parts.query = nil
        parts.fragment = nil
        return parts.url
    }

    func updateTarget(host: String) {
        let nextEndpoint = Self.url(host: host, path: "/input")
        queue.async { [weak self] in
            guard let self = self else { return }
            guard self.endpoint != nextEndpoint || self.timer == nil else { return }
            self.activeTask?.cancel()
            self.activeTask = nil
            self.activeInputID = nil
            self.warmingUp = false
            self.connectionConfirmed = false
            self.cancelProbeOnQueue()
            self.generation = UUID()
            self.sessionID = UUID().uuidString
            self.sequence = 0
            self.endpoint = nextEndpoint
            self.pending.removeAll()
            self.retryAfter = 0
            self.publish(ready: false, error: nextEndpoint == nil ? "Enter a valid bridge host" : nil)
            if self.timer == nil {
                let timer = DispatchSource.makeTimerSource(queue: self.queue)
                timer.schedule(deadline: .now(), repeating: 1.0 / 30.0)
                timer.setEventHandler { [weak self] in self?.flush() }
                self.timer = timer
                timer.resume()
            }
            self.beginWarmup()
        }
    }

    private func beginWarmup() {
        guard foregroundActive, activeTask == nil, !warmingUp, let endpoint = endpoint else { return }
        warmingUp = true
        pending.removeAll()
        let requestID = UUID()
        let token = generation
        activeInputID = requestID
        publish(ready: false, error: nil, connecting: true)
        var request = URLRequest(url: endpoint.deletingLastPathComponent().appendingPathComponent("status"))
        request.timeoutInterval = 10
        request.setValue("warmup", forHTTPHeaderField: "X-WatchMouse-Check")
        let task = session.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }
            self.queue.async {
                guard self.generation == token, self.activeInputID == requestID else { return }
                self.activeTask = nil
                self.activeInputID = nil
                self.warmingUp = false
                do {
                    if let error = error { throw error }
                    guard (response as? HTTPURLResponse)?.statusCode == 200, let data = data else {
                        throw URLError(.badServerResponse)
                    }
                    let status = try JSONDecoder().decode(BridgeStatusResponse.self, from: data)
                    guard (status.protocol_version ?? 0) >= 2 else {
                        self.failInput("Bridge needs HTTP input firmware")
                        return
                    }
                    self.connectionConfirmed = true
                    self.recoveryDelay = 0.5
                    self.publish(ready: status.ble_connected == true,
                                 error: status.ble_connected == true ? nil : "Pair the bridge to iPhone Bluetooth")
                } catch { self.failInput(Self.networkMessage(error), reconnect: Self.canReconnect(error)) }
            }
        }
        activeTask = task
        task.resume()
        queue.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let self = self, self.generation == token,
                  self.activeInputID == requestID else { return }
            self.activeTask?.cancel()
            self.activeTask = nil
            self.activeInputID = nil
            self.warmingUp = false
            self.failInput(Self.networkMessage(URLError(.timedOut)), reconnect: true)
        }
    }

    func discardPendingInput() {
        queue.async { [weak self] in self?.pending.removeAll() }
    }

    func setForegroundActive(_ active: Bool) {
        queue.async { [weak self] in
            guard let self = self, self.foregroundActive != active else { return }
            self.foregroundActive = active
            if active {
                self.beginWarmup()
            } else {
                self.generation = UUID()
                self.activeTask?.cancel()
                self.activeTask = nil
                self.activeInputID = nil
                self.cancelProbeOnQueue()
                self.warmingUp = false
                self.connectionConfirmed = false
                self.pending.removeAll()
                self.publish(ready: false, error: nil)
            }
        }
    }

    func send(dx: Int, dy: Int, scroll: Int = 0, click: Int = 0) {
        let clamp: (Int) -> Int = { max(-127, min(127, $0)) }
        let packet = Packet(dx: clamp(dx), dy: clamp(dy), scroll: clamp(scroll),
                            click: max(0, min(3, click)), created: ProcessInfo.processInfo.systemUptime)
        queue.async { [weak self] in
            guard let self = self, self.foregroundActive, self.endpoint != nil,
                  packet.created >= self.retryAfter else { return }
            // Give watchOS time to establish its route without collecting old clicks.
            guard self.connectionConfirmed else {
                self.beginWarmup()
                return
            }
            // Merge adjacent movement frames only when the sum still fits one HID report.
            if packet.click == 0, let last = self.pending.last, last.click == 0,
               packet.created - last.created < 0.1,
               abs(last.dx + packet.dx) <= 127, abs(last.dy + packet.dy) <= 127,
               abs(last.scroll + packet.scroll) <= 127 {
                self.pending.removeLast()
                self.pending.append(Packet(dx: last.dx + packet.dx, dy: last.dy + packet.dy,
                                           scroll: last.scroll + packet.scroll, click: 0, created: last.created))
            } else {
                if self.pending.count >= 64 {
                    // Drop old motion before a click; never create an unbounded backlog.
                    if let index = self.pending.firstIndex(where: { $0.click == 0 }) {
                        self.pending.remove(at: index)
                    } else { return }
                }
                self.pending.append(packet)
            }
            if packet.click != 0 { self.flush() }
        }
    }

    private func flush() {
        guard activeTask == nil, let endpoint = endpoint else { return }
        let now = ProcessInfo.processInfo.systemUptime
        pending.removeAll { now - $0.created > 0.5 }
        guard !pending.isEmpty, now >= retryAfter else { return }
        let batch = Array(pending.prefix(16))
        pending.removeFirst(batch.count)
        if sequence == UInt32.max { sessionID = UUID().uuidString; sequence = 0 }
        sequence += 1
        let token = generation
        let requestID = UUID()
        activeInputID = requestID
        var request = URLRequest(url: endpoint)
        request.timeoutInterval = 2
        request.httpMethod = "POST"
        request.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue(sessionID, forHTTPHeaderField: "X-WatchMouse-Session")
        request.setValue(String(sequence), forHTTPHeaderField: "X-WatchMouse-Sequence")
        request.httpBody = batch.map(\.line).joined().data(using: .utf8)
        let started = ProcessInfo.processInfo.systemUptime
        let task = session.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }
            self.queue.async {
                guard self.generation == token, self.activeInputID == requestID else { return }
                self.activeTask = nil
                self.activeInputID = nil
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if error == nil, code == 200 {
                    self.recoveryDelay = 0.5
                    let elapsed = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
                    self.publish(ready: true, error: nil, milliseconds: elapsed)
                } else {
                    // Do not replay failed/ambiguous requests: they may already have clicked.
                    let message: String
                    if let error = error { message = Self.networkMessage(error) }
                    else if code == 409 { message = "Pair the bridge to iPhone Bluetooth; enable AssistiveTouch" }
                    else if code == 404 { message = "Bridge needs HTTP input firmware" }
                    else { message = "Bridge returned HTTP \(code)" }
                    self.failInput(message, reconnect: error.map(Self.canReconnect) ?? false)
                }
            }
        }
        activeTask = task
        task.resume()
        // URLSession deadlines can be deferred by route changes on the Watch.
        queue.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self = self, self.generation == token,
                  self.activeInputID == requestID else { return }
            self.activeTask?.cancel()
            self.activeTask = nil
            self.activeInputID = nil
            self.failInput(Self.networkMessage(URLError(.timedOut)), reconnect: true)
        }
    }

    private func failInput(_ message: String, reconnect: Bool = false) {
        connectionConfirmed = false
        pending.removeAll()
        retryAfter = ProcessInfo.processInfo.systemUptime + 0.5
        publish(ready: false, error: message)
        guard reconnect else { return }
        let token = generation
        let delay = recoveryDelay
        recoveryDelay = min(8, recoveryDelay * 2)
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self = self, self.generation == token, self.foregroundActive,
                  !self.connectionConfirmed else { return }
            self.beginWarmup()
        }
    }

    private static func canReconnect(_ error: Error) -> Bool {
        guard let error = error as? URLError else { return false }
        return [.timedOut, .notConnectedToInternet, .cannotConnectToHost,
                .networkConnectionLost, .cannotFindHost, .dnsLookupFailed].contains(error.code)
    }

    private static func networkMessage(_ error: Error) -> String {
        if let urlError = error as? URLError,
           [.timedOut, .notConnectedToInternet, .cannotConnectToHost, .networkConnectionLost].contains(urlError.code) {
            return "Bridge unreachable. Check Watch and iPhone Wi-Fi."
        }
        return error.localizedDescription
    }

    func probeStatus(host: String, completion: @escaping (Result<BridgeStatusResponse, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.cancelProbeOnQueue()
            let requestID = UUID()
            self.probeID = requestID
            self.probeInputRevision = self.inputRevision
            self.probeCompletion = completion
            guard let url = Self.url(host: host, path: "/status") else {
                self.finishProbe(.failure(URLError(.badURL)), id: requestID)
                return
            }
            var request = URLRequest(url: url)
            request.setValue("probe", forHTTPHeaderField: "X-WatchMouse-Check")
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let task = self.probeSession.dataTask(with: request) { [weak self] data, response, error in
                let result: Result<BridgeStatusResponse, Error>
                do {
                    if let error = error { throw error }
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                        throw URLError(.badServerResponse)
                    }
                    guard let data = data else { throw URLError(.zeroByteResource) }
                    result = .success(try JSONDecoder().decode(BridgeStatusResponse.self, from: data))
                } catch { result = .failure(error) }
                self?.queue.async { [weak self] in self?.finishProbe(result, id: requestID) }
            }
            self.probeTask = task
            task.resume()
            self.queue.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self = self, self.probeID == requestID else { return }
                self.probeTask?.cancel()
                self.finishProbe(.failure(URLError(.timedOut)), id: requestID)
            }
        }
    }

    func cancelStatusProbe() {
        queue.async { [weak self] in self?.cancelProbeOnQueue() }
    }

    private func cancelProbeOnQueue() {
        probeTask?.cancel()
        probeTask = nil
        probeID = nil
        probeCompletion = nil
    }

    private func finishProbe(_ result: Result<BridgeStatusResponse, Error>, id: UUID) {
        guard probeID == id, let completion = probeCompletion else { return }
        probeTask = nil
        probeID = nil
        probeCompletion = nil
        let updateTransport = inputRevision == probeInputRevision
        DispatchQueue.main.async { [weak self] in
            // A slow status response must not overwrite a newer input error/success.
            if updateTransport, case .success(let status) = result {
                let compatible = (status.protocol_version ?? 0) >= 2
                self?.isReady = compatible && status.ble_connected == true
                self?.lastError = !compatible ? "Bridge needs HTTP input firmware" :
                    (status.ble_connected == true ? nil : "Pair the bridge to iPhone Bluetooth")
            }
            completion(result)
        }
    }

    private func publish(ready: Bool, error: String?, milliseconds: Int? = nil, connecting: Bool = false) {
        inputRevision &+= 1
        DispatchQueue.main.async { [weak self] in
            self?.isReady = ready
            self?.isConnecting = connecting
            self?.lastError = error
            if let milliseconds = milliseconds { self?.lastRequestMS = milliseconds }
        }
    }
}
