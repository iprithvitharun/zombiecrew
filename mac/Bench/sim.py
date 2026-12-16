#!/usr/bin/env python3
"""Output an agent-like TUI or a flood, for the terminal benchmark.

agents: redraws a 14-line region at 12.5 fps the way Ink-based agents do (cursor up, clear, repaint),
        and commits a block of finished output above it every 0.6 s. About 16 KB/s.
busy:   the same with a 36-line region at 30 fps, like an agent repainting a long transcript. About 110 KB/s.
flood:  writes 20 MB of coloured log lines as fast as the terminal takes them, then exits.
"""
import os, random, sys, time

out = sys.stdout.buffer
mode = sys.argv[1] if len(sys.argv) > 1 else "agents"
rng = random.Random(int(sys.argv[2]) if len(sys.argv) > 2 else 1)
words = ("update read write bash grep edit render export timeline drawer hero contrast tray recipe "
         "palette module index layout scroll token stream frame").split()
spin = "⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"

def cols():
    try:
        return max(20, os.get_terminal_size(1).columns)
    except OSError:
        return 80

def line(n):
    return " ".join(rng.choice(words) for _ in range(n))

if mode == "flood":
    chunk = bytearray()
    i = 0
    while len(chunk) < 1 << 20:
        c = 16 + (i * 7) % 216
        chunk += f"\x1b[38;5;{c}m[{i:06d}]\x1b[0m \x1b[1mcompile\x1b[0m {line(9)}\r\n".encode()
        i += 1
    for _ in range(20):
        out.write(chunk)
    out.flush()
    sys.exit(0)

region, interval = (36, 1 / 30) if mode == "busy" else (14, 0.08)
drawn = 0
frame = 0
next_commit = time.monotonic() + 0.6
while True:
    w = cols() - 2
    buf = []
    if drawn:
        buf.append(f"\x1b[{drawn}A\r\x1b[J")
    now = time.monotonic()
    if now >= next_commit:
        next_commit = now + 0.6
        buf.append(f"\x1b[38;5;208m●\x1b[0m \x1b[1m{rng.choice(['Read', 'Update', 'Bash'])}\x1b[0m({line(2)})\r\n")
        for _ in range(rng.randint(3, 7)):
            sign, color = rng.choice([("+", "22"), ("-", "52")])
            buf.append(f"  \x1b[48;5;{color}m{sign} {line(6)[:w - 6]}\x1b[0m\r\n")
    rows = [
        f"\x1b[38;5;208m{spin[frame % len(spin)]}\x1b[0m \x1b[1mWorking…\x1b[0m \x1b[2m({frame // 12}s · esc to interrupt)\x1b[0m",
        "",
        "\x1b[2m╭" + "─" * (w - 2) + "╮\x1b[0m",
    ]
    inner = w - 2
    for k in range(region - 6):
        mark = "\x1b[32m✔\x1b[0m" if (k + frame // 25) % 3 == 0 else "\x1b[2m☐\x1b[0m"
        text = line(5)[: inner - 3].ljust(inner - 3)
        rows.append("\x1b[2m│\x1b[0m " + mark + " " + text + "\x1b[2m│\x1b[0m")
    rows.append("\x1b[2m╰" + "─" * (w - 2) + "╯\x1b[0m")
    rows.append(f"\x1b[7m>\x1b[0m {line(3)}")
    rows.append(f"\x1b[2m  ? for shortcuts · {frame} frames\x1b[0m")
    buf.append("\r\n".join(rows) + "\r\n")
    drawn = len(rows)
    out.write("".join(buf).encode())
    out.flush()
    frame += 1
    time.sleep(interval)
