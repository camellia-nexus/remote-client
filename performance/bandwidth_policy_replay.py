"""Replay a shared bottleneck with synthetic traffic and controller focus.

This models byte scheduling. Use connection_network_lab.sh for codec and wire data.
"""

import collections
import random
import statistics

TICK_MS = 10
FOCUS_HOLD = 2000 // TICK_MS
RECENT_INPUT = 3000 // TICK_MS
VIDEO_TTL = 180 // TICK_MS
CONTROL_TTL = 400 // TICK_MS
AUDIO_TTL = 120 // TICK_MS
STAGES = {
    "first": (650, 700),
    "second": (1000, 1250),
    "weak": (1250, 1500),
    "idle-active": (1650, 1830),
}


class Focus:
    def __init__(self):
        self.candidate = None
        self.accepted = None
        self.changed = 0
        self.last_input = None

    def update(self, tick, focused, input_session):
        if input_session is not None:
            self.last_input = (tick, input_session)
        recent = self.last_input if focused is None else None
        target = focused
        if recent is not None and tick - recent[0] < RECENT_INPUT:
            target = recent[1]
        if self.candidate != target:
            self.candidate = target
            self.changed = tick
        if tick - self.changed >= FOCUS_HOLD:
            self.accepted = self.candidate
        return self.accepted


def share(budget, demands, weights):
    remaining = [index for index, demand in enumerate(demands) if demand]
    grants = [0] * len(demands)
    while remaining and budget > 0:
        total_weight = sum(weights[index] for index in remaining)
        saturated = [
            index for index in remaining
            if demands[index] <= budget * weights[index] / total_weight
        ]
        if not saturated:
            for index in remaining:
                grants[index] = budget * weights[index] / total_weight
            break
        for index in saturated:
            grants[index] = demands[index]
            budget -= demands[index]
        remaining = [index for index in remaining if index not in saturated]
    return grants


def video_budget(budget, demands, foreground):
    active = len(foreground)
    background = len(demands) - active
    weights = [1] * len(demands)
    if active and background:
        weights = [
            2 / active if index in foreground else 1 / background
            for index in range(len(demands))
        ]
    return share(budget, demands, weights)


def serve(queues, budget, tick):
    quotas = share(budget, [queue.queued for queue in queues], [1] * len(queues))
    return sum(queue.send(quota, tick) for queue, quota in zip(queues, quotas))


class Queue:
    def __init__(self, ttl):
        self.ttl = ttl
        self.packets = collections.deque()
        self.queued = 0
        self.delays = []
        self.expired = 0

    def enqueue(self, tick, size):
        while self.packets and tick - self.packets[0][0] >= self.ttl:
            _, remaining = self.packets.popleft()
            self.queued -= remaining
            self.expired += 1
        if size:
            self.packets.append([tick, size])
            self.queued += size

    def send(self, budget, now):
        sent = 0
        while self.packets and budget > 1e-7:
            packet = self.packets[0]
            used = min(budget, packet[1])
            packet[1] -= used
            budget -= used
            sent += used
            if packet[1] <= 1e-7:
                self.packets.popleft()
                self.delays.append((now - packet[0]) * TICK_MS)
        self.queued = 0 if not self.packets else max(0, self.queued - sent)
        return sent


def foreground_trace(tick):
    elapsed = tick * TICK_MS
    a = 0 if elapsed < 7000 else 1
    if 3500 <= elapsed < 3900:
        a = 1  # A brief focus change must not move the video share.
    b = 2 if 4500 <= elapsed < 13000 else None
    # Controller B sends an input after its window loses focus.
    return a, b, 3 if elapsed == 13200 else None


def replay(mode, seed):
    rng = random.Random(seed)
    video = [Queue(VIDEO_TTL) for _ in range(4)]
    control = [Queue(CONTROL_TTL) for _ in video]
    audio = [Queue(AUDIO_TTL) for _ in video]
    controllers = [Focus(), Focus()]
    delivered = collections.defaultdict(lambda: [0.0] * len(video))
    previous = set()
    changes = []
    unused = 0
    for tick in range(1900):
        a, b, typed = foreground_trace(tick)
        active = {
            controllers[0].update(tick, a, None),
            controllers[1].update(tick, b, typed),
        } - {None}
        if active != previous:
            changes.append((tick * TICK_MS, sorted(active)))
            previous = active
        stage = next(
            (name for name, (start, end) in STAGES.items() if start <= tick < end),
            "other",
        )
        budget = 450 if stage == "weak" else 2200  # 360 kbit/s or 1.76 Mbit/s
        for index in range(len(video)):
            size = 0
            if tick % 4 == index and (stage != "idle-active" or index != 1):
                size = rng.randint(2900, 4100)
            video[index].enqueue(tick, size)
            control[index].enqueue(tick, 144 if tick % (6 if index in active else 37) == 0 else 0)
            audio[index].enqueue(tick, 160 if (tick + index) % 2 == 0 else 0)
        if mode == "demand-only":
            # Approximate a bottleneck without cross-session class priorities.
            all_queues = video + control + audio
            demands = [queue.queued for queue in all_queues]
            grants = share(budget, demands, demands)
            leftover = budget - sum(q.send(value, tick) for q, value in zip(all_queues, grants))
            values = grants[:len(video)]
        else:
            # Bound priority traffic while video is queued. Any unused
            # reservation flows to the next class immediately.
            for queues, fraction in ((control, 0.25), (audio, 0.75)):
                cap = budget * fraction if any(queue.queued for queue in video) else budget
                budget -= serve(queues, cap, tick)
            values = video_budget(
                budget,
                [queue.queued for queue in video],
                active if mode == "foreground" else set(),
            )
            leftover = budget - sum(queue.send(quota, tick) for queue, quota in zip(video, values))
            for queues in (control, audio):
                if leftover > 1e-7:
                    leftover -= serve(queues, leftover, tick)
        assert leftover >= -1e-6
        assert leftover < 1e-6 or not any(q.queued > 1e-6 for q in video + control + audio)
        unused += max(leftover, 0)
        for index, value in enumerate(values):
            delivered[stage][index] += value
    assert changes == [(2000, [0]), (6500, [0, 2]), (9000, [1, 2]), (15200, [1, 3]), (18200, [1])], changes
    for stage in STAGES:
        assert sum(delivered[stage]) > 0
        assert all(value > 0 for i, value in enumerate(delivered[stage]) if not (stage == "idle-active" and i == 1))
    return delivered, control, audio, unused


def p95(samples):
    return sorted(samples)[(len(samples) * 95 + 99) // 100 - 1]


def main():
    for mode in ("demand-only", "equal", "foreground"):
        rows = [replay(mode, seed) for seed in (4200, 4201, 4202)]
        for stage, (start, end) in STAGES.items():
            duration_ms = (end - start) * TICK_MS
            rates = [
                round(statistics.median(row[0][stage][index] * 8 / duration_ms for row in rows))
                for index in range(4)
            ]
            print(f"{mode} {stage} video_kbit={rates}")
        for index, name in ((1, "control"), (2, "audio")):
            delay = statistics.median(
                p95([value for queue in row[index] for value in queue.delays]) for row in rows
            )
            expired = statistics.median(sum(q.expired for q in row[index]) for row in rows)
            print(f"{mode} {name}_p95_ms={delay} {name}_expired={expired}")
        print(f"{mode} unused_bytes={round(statistics.median(row[3] for row in rows))}")


if __name__ == "__main__":
    main()
