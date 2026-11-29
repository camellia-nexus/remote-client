"""Short UDP bursts on the isolated desktop lab link."""

import socket
import sys
import time

ADDRESS = ("198.18.0.3", 48080)
PAYLOAD = bytes(1200)
BURSTS = 8
PACKETS_PER_BURST = 200


def receive(sock):
    sock.bind(ADDRESS)
    sock.settimeout(0.5)
    print("READY", flush=True)
    received = 0
    end = time.monotonic() + 35
    while time.monotonic() < end:
        try:
            data, _ = sock.recvfrom(len(PAYLOAD))
        except TimeoutError:
            continue
        if data == b"end":
            print(f"UDP received_packets={received}")
            return
        received += 1
    raise TimeoutError("UDP lab sender did not finish")


def send(sock):
    start = time.monotonic()
    for index in range(BURSTS):
        time.sleep(max(0, start + index - time.monotonic()))
        for _ in range(PACKETS_PER_BURST):
            sock.sendto(PAYLOAD, ADDRESS)
            time.sleep(0.001)
    time.sleep(1)
    for _ in range(3):
        sock.sendto(b"end", ADDRESS)
        time.sleep(0.03)
    print(f"UDP sent_packets={BURSTS * PACKETS_PER_BURST}")


if __name__ == "__main__":
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        {"receive": receive, "send": send}[sys.argv[1]](sock)
