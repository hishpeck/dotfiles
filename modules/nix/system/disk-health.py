#!/usr/bin/env python3
"""disk-health: short disk health summary for the SSH login banner.

  disk-health check          collect (root, run hourly by a timer) and save report
  disk-health show [--color] [--problems-only]
                             print the saved report (login banner); with
                             --problems-only print nothing while all is fine

Flags: SMART failing/degrading (bad, pending, uncorrectable sectors and their
7-day trend; cable CRC errors; NVMe warnings/wear), kernel I/O and filesystem
errors in the last 24 h, and filesystems over 90% full. Disks asleep are not
woken; their last reading is reused. Same script on NixOS hosts and the Pi.
"""
import json
import os
import re
import subprocess
import sys
import time

STATE_DIR = "/var/lib/disk-health"
STATE = f"{STATE_DIR}/state.json"
REPORT = f"{STATE_DIR}/report"
FULL_PCT = 90
TREND_DAYS = 7
ATA_BAD = {5: "reallocated", 197: "pending", 198: "uncorrectable", 187: "reported-uncorrect"}
FS_TYPES = {"ext4", "ext3", "ext2", "btrfs", "xfs", "f2fs", "ntfs", "ntfs3",
            "fuseblk", "exfat", "vfat", "zfs"}


def sh(cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=120).stdout
    except (OSError, subprocess.TimeoutExpired):
        return ""


def smart(dev):
    """-> ("ok", json) | ("standby", None) | ("none", None)"""
    for dtype in ("auto", "sat"):
        try:
            j = json.loads(sh(["smartctl", "-j", "-H", "-A", "-n", "standby", "-d", dtype, dev]))
        except ValueError:
            continue
        msgs = " ".join(m.get("string", "") for m in j.get("smartctl", {}).get("messages", []))
        if "STANDBY" in msgs.upper():
            return "standby", None
        if any(k in j for k in ("smart_status", "ata_smart_attributes",
                                "nvme_smart_health_information_log")):
            return "ok", j
    return "none", None


def metrics(j):
    m = {"passed": j.get("smart_status", {}).get("passed", True)}
    for a in j.get("ata_smart_attributes", {}).get("table", []):
        if a["id"] in ATA_BAD or a["id"] == 199:
            m[str(a["id"])] = a.get("raw", {}).get("value", 0)
    n = j.get("nvme_smart_health_information_log")
    if n:
        for k in ("critical_warning", "media_errors", "percentage_used",
                  "available_spare", "available_spare_threshold"):
            m[k] = n.get(k, 0)
    return m


def disks():
    try:
        devs = json.loads(sh(["lsblk", "-dnJ", "-o", "NAME,TYPE,MODEL,SERIAL"]))["blockdevices"]
    except (ValueError, KeyError):
        return []
    return [d for d in devs if d.get("type") == "disk"
            and not re.match(r"(zram|loop|mmcblk|sr|ram)", d["name"])]


def kernel_errors():
    """{disk name: (io errors, fs errors)} from the last 24 h of kernel log."""
    out = sh(["journalctl", "-k", "--since", "-24h", "-o", "cat", "--no-pager"])
    io, fs = {}, {}
    for line in out.splitlines():
        m = re.search(r"(?:I/O error|critical \w+ error|Medium Error).*?dev (\w+)", line)
        if m:
            io[m.group(1)] = io.get(m.group(1), 0) + 1
        m = (re.search(r"EXT4-fs error \(device (\w+)\)", line)
             or re.search(r"BTRFS (?:error|critical) \(device (\w+)", line)
             or re.search(r"XFS \((\w+)\):.*(?:corrupt|error)", line, re.I))
        if m:
            fs[m.group(1)] = fs.get(m.group(1), 0) + 1
    def base(p):  # partition -> disk: sdb1 -> sdb, nvme0n1p2 -> nvme0n1
        m = re.match(r"(nvme\d+n\d+|mmcblk\d+)", p)
        return m.group(1) if m else re.sub(r"\d+$", "", p)

    res = {}
    for src, i in ((io, 0), (fs, 1)):
        for dev, n in src.items():
            r = res.setdefault(base(dev), [0, 0])
            r[i] += n
    return res


def full_filesystems():
    seen, out = set(), []
    for line in open("/proc/mounts"):
        dev, mnt, fstype = line.split()[:3]
        if not dev.startswith("/dev/") or fstype not in FS_TYPES or dev in seen:
            continue
        seen.add(dev)
        mnt = mnt.replace("\\040", " ")
        try:
            st = os.statvfs(mnt)
        except OSError:
            continue
        used = st.f_blocks - st.f_bfree
        total = used + st.f_bavail
        if total and used * 100 / total >= FULL_PCT:
            out.append((mnt, used * 100 // total, st.f_bavail * st.f_frsize))
    return out


def check():
    os.makedirs(STATE_DIR, exist_ok=True)
    try:
        state = json.load(open(STATE))
    except (OSError, ValueError):
        state = {}
    today = time.strftime("%Y-%m-%d")
    bad, info = [], []
    kerr = kernel_errors()
    n_disks = 0

    for d in disks():
        n_disks += 1
        name, model = d["name"], (d.get("model") or "").strip()
        label = f"{name} ({model})" if model else name
        key = (d.get("serial") or "").strip() or name
        status, j = smart(f"/dev/{name}")
        entry = state.setdefault(key, {"hist": []})
        hist = entry["hist"]
        if status == "ok":
            m = metrics(j)
            if hist and hist[-1][0] == today:
                hist[-1] = [today, m]
            else:
                hist.append([today, m])
            del hist[:-60]
        elif status == "none":
            info.append(f"no SMART data: {label} (enclosure doesn't pass it through)")
        if not hist:
            continue
        m = hist[-1][1]
        old = hist[-(TREND_DAYS + 1)][1] if len(hist) > TREND_DAYS else hist[0][1]

        if not m.get("passed", True):
            bad.append(f"✗ {label}: SMART health FAILING")
        parts = []
        for aid, what in ATA_BAD.items():
            v, v0 = m.get(str(aid), 0), old.get(str(aid), 0)
            if v:
                parts.append(f"{v} {what}" + (f" (+{v - v0} in {TREND_DAYS}d)" if v > v0 else ""))
        if parts:
            bad.append(f"⚠ {label}: " + ", ".join(parts))
        crc = m.get("199", 0) - old.get("199", 0)
        if crc > 0:
            bad.append(f"⚠ {label}: +{crc} cable/connection errors in {TREND_DAYS}d")
        if m.get("critical_warning"):
            bad.append(f"✗ {label}: NVMe critical warning {m['critical_warning']:#x}")
        if m.get("media_errors"):
            bad.append(f"⚠ {label}: {m['media_errors']} NVMe media errors")
        if m.get("percentage_used", 0) >= 80:
            bad.append(f"⚠ {label}: {m['percentage_used']}% of rated write endurance used")
        if "available_spare" in m and m["available_spare"] <= m.get("available_spare_threshold", 0):
            bad.append(f"✗ {label}: NVMe spare blocks exhausted")
        io, fs = kerr.pop(name, (0, 0))
        if io:
            bad.append(f"⚠ {label}: {io} read/write errors in kernel log (24h)")
        if fs:
            bad.append(f"⚠ {label}: {fs} filesystem errors in kernel log (24h)")

    for dev, (io, fs) in kerr.items():  # devices no longer present
        bad.append(f"⚠ {dev}: {io} I/O, {fs} filesystem errors in kernel log (24h)")
    for mnt, pct, free in full_filesystems():
        bad.append(f"⚠ {mnt} is {pct}% full ({free / 1e9:.0f} GB free)")

    json.dump(state, open(STATE + ".tmp", "w"))
    os.replace(STATE + ".tmp", STATE)
    when = time.strftime("%H:%M")
    head = (f"disk health: {len(bad)} problem(s) — checked {when}" if bad
            else f"✓ disks OK — {n_disks} disks checked {when}")
    report = "\n".join([head] + bad + [f"· {i}" for i in info]) + "\n"
    with open(REPORT + ".tmp", "w") as fh:
        fh.write(report)
    os.replace(REPORT + ".tmp", REPORT)
    print(report, end="")


def show(color, problems_only=False):
    try:
        text = open(REPORT).read()
        age = time.time() - os.path.getmtime(REPORT)
    except OSError:
        if not problems_only:
            print("disk health: no report yet (disk-health.timer hasn't run)")
        return
    if problems_only:
        if age > 24 * 3600:
            text = text.splitlines()[0] + "\n"
        elif text.startswith("✓"):
            return
        else:  # problems only; drop the "no SMART" info lines
            text = "".join(l + "\n" for l in text.splitlines() if not l.startswith("·"))
    if age > (24 if problems_only else 3) * 3600:
        text += f"· report is {age / 3600:.0f} h old — is disk-health.timer running?\n"
    if color:
        paint = {"✗": "\033[1;31m", "⚠": "\033[33m", "✓": "\033[32m", "·": "\033[2m",
                 "d": "\033[1;33m"}
        text = "".join(f"{paint.get(l[:1], '')}{l}\033[0m\n" for l in text.splitlines())
    print(text, end="")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "check":
        check()
    elif cmd == "show":
        show("--color" in sys.argv or sys.stdout.isatty(), "--problems-only" in sys.argv)
    else:
        sys.exit(__doc__)
