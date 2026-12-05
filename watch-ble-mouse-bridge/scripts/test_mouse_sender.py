#!/usr/bin/env python3
"""
Test Mouse Packet Sender for WatchMouse Bridge
Sends simulated trackpad UDP packets to the ESP32 to verify BLE mouse cursor movement on your iPhone!
"""
import socket
import sys
import time

TARGET_HOST = "192.168.4.1"  # Default ESP32 SoftAP IP (or use your ESP32's assigned IP)
TARGET_PORT = 4210

def send_packet(sock, dx, dy, scroll=0, click=0):
    payload = f"{dx},{dy},{scroll},{click}\n".encode("utf-8")
    sock.sendto(payload, (TARGET_HOST, TARGET_PORT))

def main():
    host = sys.argv[1] if len(sys.argv) > 1 else TARGET_HOST
    print("=" * 55)
    print(" WatchMouse Bridge - Hardware Test Sender")
    print("=" * 55)
    print(f"Target: {host}:{TARGET_PORT}")
    print("\nModes:")
    print(" 1. Circle Demo: Moves mouse pointer in a circle on your iPhone")
    print(" 2. Left Click: Sends a single click packet")
    print(" 3. Scroll Demo: Scrolls up and down")
    print(" 4. Manual Arrow Key Control (interactive)")
    print(" q. Quit")

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)

    while True:
        try:
            choice = input("\nEnter choice [1/2/3/4/q]: ").strip().lower()
            if choice == "q":
                break
            elif choice == "1":
                print("Drawing circle on iPhone screen...")
                import math
                for angle in range(0, 360 * 2, 10):
                    rad = math.radians(angle)
                    dx = int(12 * math.cos(rad))
                    dy = int(12 * math.sin(rad))
                    send_packet(sock, dx, dy)
                    time.sleep(0.02)
                print("Done!")
            elif choice == "2":
                print("Sending Click...")
                send_packet(sock, 0, 0, click=1)
                print("Clicked!")
            elif choice == "3":
                print("Scrolling down then up...")
                for _ in range(10):
                    send_packet(sock, 0, 0, scroll=-2)
                    time.sleep(0.05)
                time.sleep(0.5)
                for _ in range(10):
                    send_packet(sock, 0, 0, scroll=2)
                    time.sleep(0.05)
                print("Done!")
            elif choice == "4":
                print("\nArrow keys to move, Space to click, Enter to exit manual mode:")
                import tty, termios
                fd = sys.stdin.fileno()
                old_settings = termios.tcgetattr(fd)
                try:
                    tty.setraw(sys.stdin.fileno())
                    while True:
                        ch = sys.stdin.read(1)
                        if ch == '\r' or ch == '\n' or ch == 'q':
                            break
                        elif ch == ' ':
                            send_packet(sock, 0, 0, click=1)
                        elif ch == '\x1b':
                            seq = sys.stdin.read(2)
                            if seq == '[A':   # Up
                                send_packet(sock, 0, -15)
                            elif seq == '[B': # Down
                                send_packet(sock, 0, 15)
                            elif seq == '[C': # Right
                                send_packet(sock, 15, 0)
                            elif seq == '[D': # Left
                                send_packet(sock, -15, 0)
                finally:
                    termios.tcsetattr(fd, termios.TCSADRAIN, old_settings)
        except KeyboardInterrupt:
            break

    sock.close()
    print("\nExiting.")

if __name__ == "__main__":
    main()
