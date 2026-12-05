import SwiftUI
import WatchKit

struct ContentView: View {
    @EnvironmentObject var mouseClient: HTTPMouseClient

    // User settings backed by AppStorage
    @AppStorage("targetHost") private var targetHost: String = "192.168.4.1"
    @AppStorage("mouseSensitivity") private var sensitivity: Double = 1.2
    @AppStorage("reverseCrownScroll") private var reverseCrownScroll: Bool = true
    @AppStorage("crownScrollSpeed") private var crownScrollSpeed: Double = 4
    @AppStorage("clutchMode") private var clutchMode: Bool = false

    // State for tracking DragGesture frame deltas
    @State private var lastDragLocation: CGPoint? = nil
    @State private var isClutchEngaged: Bool = false

    // State for Digital Crown vertical scroll
    @State private var crownValue: Double = 0.0
    @State private var crownScroll = CrownScroll()
    @FocusState private var isTrackpadFocused: Bool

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
                        .contentShape(RoundedRectangle(cornerRadius: 16))
                        .gesture(tapClickGesture.exclusively(before: trackpadGesture))
                        // Keep Crown focus on the input surface; buttons remain independent.
                        .focusable()
                        .focused($isTrackpadFocused)
                        .digitalCrownRotation(
                            $crownValue, from: -1000.0, through: 1000.0, by: 0.1,
                            sensitivity: .medium, isContinuous: true, isHapticFeedbackEnabled: true
                        )
                        .onChange(of: crownValue) { handleCrownScroll($0) }

                    // On-screen overlay guides & status
                    VStack {
                        // Top Header Bar
                        HStack {
                            Circle()
                                .fill(mouseClient.isReady ? Color.green : Color.orange)
                                .frame(width: 8, height: 8)
                            
                            Text(targetHost.isEmpty ? "No Host" : targetHost)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                            
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 4)
                        .allowsHitTesting(false)

                        Spacer()

                        // Keep transport failures visible instead of silently vibrating.
                        if mouseClient.isConnecting {
                            Text("Connecting to bridge…")
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                                .allowsHitTesting(false)
                        } else if let error = mouseClient.lastError {
                            Text(error)
                                .font(.system(size: 10))
                                .foregroundColor(.orange)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 8)
                                .allowsHitTesting(false)
                        } else if clutchMode && !isClutchEngaged {
                            Text("HOLD CLUTCH TO MOVE")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.yellow.opacity(0.8))
                                .allowsHitTesting(false)
                        } else {
                            Image(systemName: "cursorarrow.motionlines")
                                .font(.system(size: 22))
                                .foregroundColor(Color.blue.opacity(0.4))
                                .allowsHitTesting(false)
                        }

                        Spacer()

                        // Bottom Action Controls
                        if clutchMode {
                            HStack(spacing: 8) {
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
                            .padding(.horizontal, 8)
                            .padding(.bottom, 6)
                        }
                    }
                }

            }
            // Keep navigation outside the trackpad's hit-test area. An inline
            // gear can otherwise be interpreted as a mouse click on watchOS.
            .navigationTitle("")
            .toolbar(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    NavigationLink {
                        SettingsView()
                            .environmentObject(mouseClient)
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .frame(minWidth: 32, minHeight: 32)
                    }
                    .accessibilityLabel("Settings")
                }
            }
            // A supported preference; watchOS may retain its system clock.
            .persistentSystemOverlays(.hidden)
            .onDisappear {
                isTrackpadFocused = false
                mouseClient.discardPendingInput()
            }
            .onAppear {
                // Apply the requested stronger baseline once, including existing installs.
                if !UserDefaults.standard.bool(forKey: "crownSpeedUpgradeV2") {
                    crownScrollSpeed = min(24, max(0.5, crownScrollSpeed * 2))
                    UserDefaults.standard.set(true, forKey: "crownSpeedUpgradeV2")
                }
                if !UserDefaults.standard.bool(forKey: "crownSpeedUpgradeV3") {
                    crownScrollSpeed = min(64, max(0.5, crownScrollSpeed * 3))
                    UserDefaults.standard.set(true, forKey: "crownSpeedUpgradeV3")
                }
                // Roll back the V4 experiment's persisted gain as well as its code.
                if !UserDefaults.standard.bool(forKey: "crownSpeedRollbackV5") {
                    crownScrollSpeed = 24
                    UserDefaults.standard.set(true, forKey: "crownSpeedRollbackV5")
                }
                crownScroll.reset(to: crownValue)
                isTrackpadFocused = true
                mouseClient.updateTarget(host: targetHost)
            }
        }
    }

    // MARK: - Gestures
    private var trackpadGesture: some Gesture {
        DragGesture(minimumDistance: 3)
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
                        mouseClient.send(dx: dx, dy: dy, scroll: 0, click: 0)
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
        mouseClient.send(dx: 0, dy: 0, scroll: 0, click: buttonCode)
    }

    private func handleCrownScroll(_ newValue: Double) {
        guard isTrackpadFocused else {
            crownScroll.reset(to: newValue)
            return
        }
        let ticks = crownScroll.ticks(for: newValue, reversed: reverseCrownScroll, speed: crownScrollSpeed)
        if ticks != 0 {
            mouseClient.send(dx: 0, dy: 0, scroll: ticks, click: 0)
        }
    }
}
