"""Run one reviewed host GDB observation in the context of its sibling cuts."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile


def sha(data):
    return hashlib.sha256(data).hexdigest()


def read(path):
    return json.loads(path.read_bytes())


def plan(stage, owner):
    dwarf = stage.parent / "dwarf"
    launch = read(stage / "launch.json")
    image = launch["inputs"]["image"]
    sites = []
    for name, receipt in launch["bindings"].items():
        prior = dwarf / (name + ".dwarf.jsonld")
        claim = read(stage / (name + ".gdb.jsonld"))
        dw = read(prior)
        body = claim["body"]
        spec = json.loads(body["value"])
        assert body["id"] == "urn:sha256:" + sha(body["value"].encode())
        assert spec["launch"] == sha((stage / "launch.json").read_bytes())
        assert spec["previous"] == sha(prior.read_bytes())
        assert claim["id"] == dw["id"] + ":gdb" and spec["role"] == name
        assert claim["target"] == [dw["id"], *dw["target"][1:]]
        path = dwarf / "receipts" / receipt / "witness"
        intent = read(path.with_name("intent.json"))
        assert intent["wave_sha256"] == sha((dwarf / "wave.json").read_bytes())
        assert intent["target"]["annotation"] == str(prior)
        binding = read(path)["binding"]
        assert binding["annotation"] == dw["id"]
        assert binding["elf"] == "urn:sha256:" + image
        for sel, site, probe in zip(dw["target"][1:], binding["sites"], spec["probes"], strict=True):
            seg, off = site["segment"], site["offset"]
            assert sel["source"] == binding["elf"]
            assert sel["selector"]["value"] == f"pt-load={seg};offset={off}"
            assert sel["id"] == probe["target"] and probe["phase"] == site["kind"]
            sites.append(dict(site, **probe, role=name))
    assert owner in launch["bindings"]
    return dict(launch=launch, owner=owner, sites=sites)


def run(target, owner, output):
    stage = Path("annotations", target, "gdb")
    config = plan(stage, owner)
    launch = config["launch"]
    token = (stage / ".intent.tsr").read_bytes()
    assert token
    with tempfile.TemporaryDirectory() as directory:
        tmp = Path(directory)
        for name, digest in launch["inputs"].items():
            dest = tmp / name
            dest.parent.mkdir(exist_ok=True, parents=True)
            shutil.copyfile(stage / ".dependencies" / name, dest)
            assert sha(dest.read_bytes()) == digest
        (tmp / "image").chmod(0o700)
        if "config" in launch:
            (tmp / "tiny.cfg").write_text(launch["config"])
        (tmp / "plan.json").write_text(json.dumps(config))
        runtime = read(stage / ".dependencies/linked_objects.json")
        debugger = (stage / ".dependencies/gdb").resolve(strict=True)
        digest = sha(debugger.read_bytes())
        if (str(debugger), digest) != (runtime["gdb"], runtime["gdb_sha256"]):
            raise ValueError("probe debugger differs from WRUH extraction input")
        if (str(debugger), digest) != (launch["gdb"], launch["gdbSha256"]):
            raise ValueError("probe debugger differs from authored launch")
        env = dict(os.environ, HOME=directory, LC_ALL="C")
        if "dtc" in launch:
            assert sha(Path(launch["dtc"]).read_bytes()) == launch["dtcSha256"]
            env["PATH"] = str(Path(launch["dtc"]).parent) + ":" + env["PATH"]
        cmd = [debugger, "-nx", "-nh", "-batch", "-iex", "set auto-load off",
               "-iex", "set debuginfod enabled off", "./image", "-x", str(Path(__file__).absolute())]
        subprocess.run(cmd, cwd=directory, env=env, stdin=subprocess.DEVNULL, timeout=90, check=True)
        report = read(tmp / "result.json")
        assert report["events"] and report["observed"]
        report.update(gdbSha256=digest, intentTimestampSHA256=sha(token), annotation=read(stage / (owner + ".gdb.jsonld"))["id"],
                      image=launch["inputs"]["image"], launch=sha((stage / "launch.json").read_bytes()))
        Path(output).write_text(json.dumps(report, indent=2) + "\n")


def capture():
    import gdb
    config = read(Path("plan.json"))
    launch, sites, owner = config["launch"], config["sites"], config["owner"]
    def command(s):
        return gdb.execute(s, to_string=True)
    for setting in ["pagination off", "confirm off", "may-call-functions off",
                    "startup-with-shell off", "max-value-size unlimited", "disable-randomization off"]:
        command("set " + setting)
    command("starti " + " ".join(launch["args"]))
    command("set language c++")
    if "layout.o" in launch["inputs"]:
        command("add-symbol-file layout.o 0 -readnow")
    elf = Path("image").read_bytes()
    assert elf[:6] == b"\x7fELF\x02\x01"
    entry, phoff = struct.unpack_from("<QQ", elf, 24)
    stride, count = struct.unpack_from("<HH", elf, 54)
    start = next(line for line in command("info files").splitlines() if "Entry point:" in line)
    bias = int(start.split()[-1], 16) - entry
    mapped = {}
    for site in sites:
        i, off = site["segment"], site["offset"]
        assert 0 <= i < count
        kind, flags, pos, va, _, size, _, _ = struct.unpack_from("<II6Q", elf, phoff + i * stride)
        data = bytes.fromhex(site["bytes"])
        assert kind == 1 and flags & 1 and data and 0 <= off <= size - len(data)
        pc = bias + va + off
        assert data == elf[pos+off:pos+off+len(data)]
        assert bytes(gdb.selected_inferior().read_memory(pc, len(data))) == data
        assert pc not in mapped
        mapped[pc] = site
    breaks = {pc: gdb.Breakpoint(f"*{pc:#x}", internal=True) for pc in mapped}
    events, calls, counts = [], {}, {}
    exits = []
    gdb.events.exited.connect(lambda e: exits.append(getattr(e, "exit_code", None)))
    reason = "stop limit"
    value = gdb.parse_and_eval
    for index in range(64):
        command("continue")
        if not gdb.selected_thread():
            assert exits == [0], exits
            reason = "inferior exited normally"
            break
        frame = gdb.newest_frame()
        pc = frame.pc()
        assert pc in mapped, hex(pc)
        site = mapped[pc]
        thread = gdb.selected_thread().global_num
        role, phase = site["role"], site["phase"]
        regs = {r: int(value("$" + r)) for r in ("rsp", "rdi", "rsi", "rdx", "rcx", "rax")}
        event = dict(thread=thread, frame=frame.name(), role=role, phase=phase,
                     pc=pc, target=site["target"], registers=regs)
        events.append(event)
        if phase != "clock-store":
            slot = int(value("*(unsigned long long*)$rsp"))
            key = thread, site["symbol"], regs["rsp"], slot
            event["caller"] = slot
            if phase == "entry":
                assert key not in calls
                calls[key] = index
            if key not in calls:
                event["unmatched"] = True
                continue
            event["entryIndex"] = calls[key]
            origin = events[calls[key]]["registers"]
            for reg in ("rdi", "rsi", "rdx"):
                gdb.set_convenience_variable("entry_" + reg, gdb.Value(origin[reg]))
            if phase != "entry":
                del calls[key]
        if site.get("clockAfter"):
            command("stepi")
            assert gdb.selected_thread().global_num == thread
            assert gdb.newest_frame().pc() == pc + len(bytes.fromhex(site["bytes"]))
            event["clockStoreResult"] = int(value(site["clockAfter"]))
            assert event["clockStoreResult"] == 1
        if site.get("path"):
            event["path"] = value(site["path"]).string()
        if site.get("hart"):
            hart = value(site["hart"])
            event["hart"] = int(hart)
            if int(hart):
                gdb.set_convenience_variable("hart", hart)
                fields = {}
                for field, expr in launch["expressions"].items():
                    v = value(expr)
                    fields[field] = [int(v), str(v.type), v.type.sizeof * 8]
                event["raw"] = fields
                event["priv"] = launch["privilegeEncoding"][str(fields["priv"][0])]
                assert fields["x0"][0] == 0 and fields["xlenBits"][0] in (32, 64)
        counts[role, phase] = counts.get((role, phase), 0) + 1
        if all(counts.get((r, p), 0) >= n for r, p, n in launch["until"]):
            reason = "requested prefix"
            break
        if phase != "entry" and counts[role, phase] >= launch["limits"].get(role, 2):
            for addr, other in mapped.items():
                if other["role"] == role:
                    breaks[addr].enabled = False
    # A misplaced ABI argument can look like a perfectly readable zero hart.
    harts = {e["hart"] for e in events if "hart" in e}
    assert len(harts) == 1 and 0 not in harts, harts
    assert not any(e.get("unmatched") for e in events)
    assert all(counts.get((r, "entry")) for r in launch["requiredEntries"])
    assert reason != "stop limit"
    if "tt/board.dtb" in launch["inputs"]:
        assert [(e["path"], e["registers"]["rdx"]) for e in events if "path" in e] == [
            ("guest/fw_payload.bin", 0x80000000), ("tt/board.dtb", 0x88800000)]
    hit = {e["target"] for e in events}
    selected = [s["target"] for s in sites if s["role"] == owner]
    report = dict(ownerTargets=selected, bias=bias, checked=[s["target"] for s in sites], events=events,
                  observed=sorted(hit), unobserved=sorted(s["target"] for s in sites if s["target"] not in hit),
                  ownerHits=[i for i, e in enumerate(events) if e["role"] == owner], stop=reason,
                  exitCodes=exits, disabled=[mapped[pc]["target"] for pc, bp in breaks.items() if not bp.enabled])
    Path("result.json").write_text(json.dumps(report))


if "gdb" in sys.modules:
    capture()
elif __name__ == "__main__":
    run(*sys.argv[1:])
