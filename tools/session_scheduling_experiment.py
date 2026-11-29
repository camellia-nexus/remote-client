#!/usr/bin/env python3
"""Compare synthetic remote-desktop schedulers on shaped Linux TCP sockets."""

import argparse
import asyncio
from collections import deque
from contextlib import nullcontext
from dataclasses import dataclass, replace
import json
import math
import random
import socket
from statistics import median
import struct
import subprocess
import time


PORT = 39009
INPUT = struct.Struct("!Id")
RECORD = struct.Struct("!cIdI")
VIDEO_PAYLOAD = bytes(128 * 1024)
MAX_QUEUE_AGE = 0.180
MAX_QUEUED_FRAMES = 8
MODES = ("serial", "duplex", "duplex-priority")


@dataclass(frozen=True)
class Profile:
    forward_mbit: int
    reverse_mbit: int
    delay_ms: float
    jitter_ms: float = 0
    forward_loss_pct: float = 0
    fps: int = 30
    delta_kib: int = 32
    key_kib: int = 128


CONSTRAINED = Profile(2, 8, 35, 5)
PROFILES = {
    "lan": Profile(100, 100, 0.5),
    "wan-fitted": replace(CONSTRAINED, fps=12, delta_kib=12, key_kib=32),
    "wan-overload": CONSTRAINED,
    "wan-loss": Profile(8, 8, 60, 8, 0.5),
}


@dataclass(frozen=True)
class Record:
    kind: bytes
    sequence: int
    created: float
    queued_at: float
    size: int = 0


class Outbox:
    def __init__(self):
        self.video = deque()
        self.control = deque()
        self.ready = asyncio.Event()
        self.needs_keyframe = True
        self.finished = False

    def expire(self, now):
        if self.video and now - self.video[0].created >= MAX_QUEUE_AGE:
            self.video.clear()
            self.needs_keyframe = True

    def offer_frame(self, frame, keyframe):
        self.expire(frame.created)
        if len(self.video) >= MAX_QUEUED_FRAMES:
            self.video.clear()
            self.needs_keyframe = True
        if keyframe or not self.needs_keyframe:
            self.video.append(frame)
            self.needs_keyframe = False
            self.ready.set()

    def acknowledge(self, sequence, created, now):
        self.control.append(Record(b"a", sequence, created, now))
        self.ready.set()

    def pop(self, prioritize):
        self.expire(time.monotonic())
        if self.control and (
            prioritize or not self.video or self.control[0].queued_at < self.video[0].queued_at
        ):
            return self.control.popleft()
        if self.video:
            return self.video.popleft()
        return None


async def write_record(writer, record):
    writer.write(RECORD.pack(record.kind, record.sequence, record.created, record.size))
    if record.size:
        writer.write(memoryview(VIDEO_PAYLOAD)[:record.size])
    await writer.drain()


async def write_records(writer, outbox, gate, prioritize, video_write_ms):
    while True:
        outbox.ready.clear()
        async with gate:
            record = outbox.pop(prioritize)
            if record is None:
                if outbox.finished:
                    return
            else:
                started = time.monotonic()
                await write_record(writer, record)
                if record.kind == b"v":
                    video_write_ms.append((time.monotonic() - started) * 1000)
        if record is None:
            await outbox.ready.wait()
        else:
            # Let the serial baseline handle buffered input at every write boundary.
            await asyncio.sleep(0)


async def dispatch_input(reader, outbox, gate, count, input_ms):
    for expected in range(count):
        sequence, created = INPUT.unpack(await reader.readexactly(INPUT.size))
        if sequence != expected:
            raise ValueError(f"input order: expected {expected}, got {sequence}")
        async with gate:
            now = time.monotonic()
            input_ms.append((now - created) * 1000)
            outbox.acknowledge(sequence, created, now)


async def make_frames(outbox, start, profile, count):
    key_interval = round(profile.fps / 2)
    for sequence in range(count):
        await asyncio.sleep(max(0, start + sequence / profile.fps - time.monotonic()))
        now = time.monotonic()
        keyframe = sequence % key_interval == 0
        size_kib = profile.key_kib if keyframe else profile.delta_kib
        outbox.offer_frame(Record(b"v", sequence, now, now, size_kib * 1024), keyframe)


async def send_input(writer, start, offsets):
    for sequence, offset in enumerate(offsets):
        await asyncio.sleep(max(0, start + offset - time.monotonic()))
        writer.write(INPUT.pack(sequence, time.monotonic()))
        await writer.drain()


async def receive_records(reader, expected_inputs, start):
    frame_ms = []
    frame_gaps_ms = []
    ack_ms = []
    remaining_inputs = expected_inputs
    last_frame = -1
    previous_frame_at = start
    while header := await reader.read(RECORD.size):
        header += await reader.readexactly(RECORD.size - len(header))
        kind, sequence, created, size = RECORD.unpack(header)
        if kind == b"a" and size == 0 and sequence == expected_inputs - remaining_inputs:
            remaining_inputs -= 1
            ack_ms.append((time.monotonic() - created) * 1000)
        elif kind == b"v" and last_frame < sequence and 0 < size <= len(VIDEO_PAYLOAD):
            await reader.readexactly(size)
            now = time.monotonic()
            frame_ms.append((now - created) * 1000)
            frame_gaps_ms.append((now - previous_frame_at) * 1000)
            last_frame = sequence
            previous_frame_at = now
        else:
            raise ValueError(f"unexpected record: {kind!r} {sequence} {size}")
    if remaining_inputs or not frame_ms:
        raise ValueError(f"{remaining_inputs} missing receipts, {len(frame_ms)} frames received")
    return ack_ms, frame_ms, frame_gaps_ms


def percentile(values, fraction):
    return round(sorted(values)[math.ceil(fraction * len(values)) - 1], 2)


async def run(profile, mode, seconds, seed, send_buffer_kib):
    accepted = asyncio.get_running_loop().create_future()

    def accept(reader, writer):
        accepted.set_result((reader, writer))

    server = await asyncio.start_server(accept, "127.0.0.1", PORT, reuse_address=True)
    viewer_reader, viewer_writer = await asyncio.open_connection("127.0.0.1", PORT)
    host_reader, host_writer = await accepted
    server.close()

    for writer in (host_writer, viewer_writer):
        sock = writer.get_extra_info("socket")
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        writer.transport.set_write_buffer_limits(high=0, low=0)
    host_socket = host_writer.get_extra_info("socket")
    if send_buffer_kib:
        host_socket.setsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF, send_buffer_kib * 1024)
    actual_send_buffer_kib = host_socket.getsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF) / 1024

    rng = random.Random(seed)
    offsets = []
    offset = rng.uniform(0.025, 0.035)
    while offset < seconds:
        offsets.append(offset)
        offset += rng.uniform(0.025, 0.035)

    start = time.monotonic() + 0.050
    frame_count = round(seconds * profile.fps)
    input_ms = []
    video_write_ms = []
    outbox = Outbox()
    gate = asyncio.Lock() if mode == "serial" else nullcontext()
    try:
        async with asyncio.timeout(seconds + 20), asyncio.TaskGroup() as workers:
            sender = workers.create_task(
                write_records(host_writer, outbox, gate, mode == "duplex-priority", video_write_ms)
            )
            receiver = workers.create_task(receive_records(viewer_reader, len(offsets), start))
            dispatcher = workers.create_task(
                dispatch_input(host_reader, outbox, gate, len(offsets), input_ms)
            )
            workers.create_task(send_input(viewer_writer, start, offsets))
            producer = workers.create_task(make_frames(outbox, start, profile, frame_count))
            await producer
            await dispatcher
            outbox.finished = True
            outbox.ready.set()
            await sender
            host_writer.close()
            ack_ms, frame_ms, frame_gaps_ms = await receiver
    finally:
        host_writer.close()
        viewer_writer.close()
        await asyncio.gather(host_writer.wait_closed(), viewer_writer.wait_closed())
        await server.wait_closed()

    return {
        "inputs": len(input_ms),
        "frames_offered": frame_count,
        "frames_received": len(frame_ms),
        "send_buffer_kib": actual_send_buffer_kib,
        "input_p95_ms": percentile(input_ms, 0.95),
        "input_p99_ms": percentile(input_ms, 0.99),
        "ack_p95_ms": percentile(ack_ms, 0.95),
        "video_write_p95_ms": percentile(video_write_ms, 0.95),
        "frame_p95_ms": percentile(frame_ms, 0.95),
        "frame_gap_p95_ms": percentile(frame_gaps_ms, 0.95),
    }


def command(*args):
    subprocess.run(args, check=True)


def configure_link(profile, seed):
    command("tc", "qdisc", "replace", "dev", "lo", "root", "handle", "1:", "prio", "bands", "3")
    for band, port, rate, loss in (
        (1, "sport", profile.forward_mbit, profile.forward_loss_pct),
        (2, "dport", profile.reverse_mbit, 0),
    ):
        command(
            "tc", "qdisc", "replace", "dev", "lo", "parent", f"1:{band}", "handle", f"{band}0:",
            "netem", "delay", f"{profile.delay_ms}ms", f"{profile.jitter_ms}ms",
            "loss", "random", f"{loss}%", "rate", f"{rate}mbit", "seed", str(seed + band),
        )
        command(
            "tc", "filter", "replace", "dev", "lo", "parent", "1:", "protocol", "ip",
            "prio", str(band), "u32", "match", "ip", port, str(PORT), "0xffff",
            "flowid", f"1:{band}",
        )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", action="append", choices=PROFILES)
    parser.add_argument("--seconds", type=float, default=6)
    parser.add_argument("--repeats", type=int, default=3)
    parser.add_argument("--send-buffer-kib", type=int, default=32, help="0 uses the kernel default")
    args = parser.parse_args()
    if args.seconds < 1 or not math.isfinite(args.seconds) or args.repeats < 1 or args.send_buffer_kib < 0:
        parser.error("use at least one second and one repeat, with a nonnegative send buffer")
    if [name for _, name in socket.if_nameindex()] != ["lo"]:
        parser.error("run in a fresh namespace with unshare --user --map-root-user --net")

    command("ip", "link", "set", "lo", "mtu", "1500", "gso_max_segs", "1", "up")
    for name in dict.fromkeys(args.profile or PROFILES):
        runs = {mode: [] for mode in MODES}
        for trial in range(args.repeats):
            seed = 4200 + trial
            first = trial % len(MODES)
            for mode in MODES[first:] + MODES[:first]:
                configure_link(PROFILES[name], seed)
                result = asyncio.run(run(PROFILES[name], mode, args.seconds, seed, args.send_buffer_kib))
                runs[mode].append(result)
                print(json.dumps({"profile": name, "mode": mode, "seed": seed, **result}), flush=True)
        for mode, samples in runs.items():
            summary = {key: median([sample[key] for sample in samples]) for key in samples[0]}
            print(json.dumps({"profile": name, "mode": mode, "median": summary}), flush=True)


if __name__ == "__main__":
    main()
