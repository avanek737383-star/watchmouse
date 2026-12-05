import SwiftUI
import WatchKit

struct ContentView: View {
    @EnvironmentObject var udpClient: UDPClient

    // User settings backed by AppStorage
    @AppStorage("targetHost") private var targetHost: String = "192.168.4.1"
    @AppStorage("targetPort") private var targetPort: Int = 4210
    @AppStorage("mouseSensitivity") private var sensitivity: Double = 1.2
    @AppStorage("invertScroll") private var invertScroll: Bool = false
    @AppStorage("clutchMode") private var clutchMode: Bool = false

    // State for tracking DragGesture frame deltas
    @State private var lastDragLocation: CGPoint? = nil
    @State private var isClutchEngaged: Bool = false
    @State private var showingSettings: Bool = false

    // State for Digital Crown vertical scroll
    @State private var crownValue: Double = 0.0
    @State private var lastCrownValue: Double = 0.0

    // Visual feedback
    @State private var lastClickFeedback: String? = nil

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ZStack {
                    // Trackpad background area
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color(white: 0.12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(isClutchEngaged || !clutchMode ? Color.blue.opacity(0.6) : Color.gray.opacity(0.3), lineWidth: 2)
                        )
                        .gesture(trackpadGesture)
                        .simultaneousGesture(tapClickGesture)
                        .focusable()
                        .digitalCrownRotation(
                            $crownValue,
                            from: -Double.infinity,
                            through: Double.infinity,
                            by: 1.0,
                            sensitivity: .medium,
                            isContinuous: true,
                            isHapticFeedbackEnabled: true
                        )
                        .onChange(of: crownValue) { newValue in
                            handleCrownScroll(newValue)
                        }

                    // On-screen overlay guides & status
                    VStack {
                        // Top Header Bar
                        HStack {
                            Circle()
                                .fill(udpClient.isReady ? Color.green : Color.orange)
                                .frame(width: 8, height: 8)
                            
                            Text(targetHost.isEmpty ? "No Host" : targetHost)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                            
                            Spacer()
                            
                            Button {
                                showingSettings = true
                            } label: {
                                Image(systemName: "gearshape.fill")
                                    .font(.system(size: 12))
                            }
                            .buttonStyle(.plain)
                            .padding(4)
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 4)

                        Spacer()

                        // Center icon/hint
                        if clutchMode && !isClutchEngaged {
                            Text("HOLD CLUTCH TO MOVE")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.yellow.opacity(0.8))
                        } else {
                            Image(systemName: "cursorarrow.motionlines")
                                .font(.system(size: 22))
                                .foregroundColor(Color.blue.opacity(0.4))
                        }

                        Spacer()

                        // Bottom Action Controls
                        HStack(spacing: 8) {
                            if clutchMode {
                                // Clutch Button
                                Button {
                                    // Tap toggle fallback
                                } label: {
                                    Text("CLUTCH")
                                        .font(.system(size: 10, weight: .bold))
                                        .padding(.vertical, 6)
                                        .padding(.horizontal, 8)
                                        .background(isClutchEngaged ? Color.blue : Color.gray.opacity(0.3))
                                        .foregroundColor(.white)
                                        .cornerRadius(8)
                                }
                                .buttonStyle(.plain)
                                .simultaneousGesture(
                                    DragGesture(minimumDistance: 0)
                                        .onChanged { _ in isClutchEngaged = true }
                                        .onEnded { _ in isClutchEngaged = false }
                                )
                            }

                            // Left Click Button
                            Button {
                                triggerClick(buttonCode: 1) // Left click
                            } label: {
                                Text("L-CLICK")
                                    .font(.system(size: 10, weight: .bold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(Color.blue.opacity(0.8))
                                    .foregroundColor(.white)
                                    .cornerRadius(8)
                            }
                            .buttonStyle(.plain)

                            // Right Click Button
                            Button {
                                triggerClick(buttonCode: 2) // Right click
                            } label: {
                                Text("R-CLICK")
                                    .font(.system(size: 10, weight: .bold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(Color.purple.opacity(0.8))
                                    .foregroundColor(.white)
                                    .cornerRadius(8)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 6)
                    }
                }
            }
            .navigationTitle("Trackpad")
            .navigationBarHidden(true)
            .sheet(isPresented: $showingSettings) {
                SettingsView()
            }
            .onAppear {
                udpClient.updateTarget(host: targetHost, port: UInt16(targetPort))
            }
        }
    }

    // MARK: - Gestures
    private var trackpadGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if clutchMode && !isClutchEngaged {
                    lastDragLocation = nil
                    return
                }

                if let last = lastDragLocation {
                    let deltaX = Double(value.location.x - last.x) * sensitivity
                    let deltaY = Double(value.location.y - last.y) * sensitivity
                    
                    let dx = Int(deltaX.rounded())
                    let dy = Int(deltaY.rounded())

                    if dx != 0 || dy != 0 {
                        udpClient.send(dx: dx, dy: dy, scroll: 0, click: 0)
                    }
                }
                lastDragLocation = value.location
            }
            .onEnded { _ in
                lastDragLocation = nil
            }
    }

    private var tapClickGesture: some Gesture {
        TapGesture()
            .onEnded {
                triggerClick(buttonCode: 1)
            }
    }

    // MARK: - Actions
    private func triggerClick(buttonCode: Int) {
        WKInterfaceDevice.current().play(.click)
        udpClient.send(dx: 0, dy: 0, scroll: 0, click: buttonCode)
    }

    private func handleCrownScroll(_ newValue: Double) {
        let diff = newValue - lastCrownValue
        lastCrownValue = newValue

        var ticks = Int(diff)
        if ticks != 0 {
            if invertScroll { ticks = -ticks }
            udpClient.send(dx: 0, dy: 0, scroll: ticks, click: 0)
        }
    }
}
