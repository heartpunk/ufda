"""Resolve the selected source occurrences against this build's line table and calls."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys

llvm = Path("/nix/store/19bnwrkj363vlbi4l02i6bs33xyvimql-llvm-21.1.8/bin")
roles, binary, output = map(Path, sys.argv[1:])
image = hashlib.sha256(binary.read_bytes()).hexdigest()


def tool(name, *args):
    return subprocess.check_output([llvm / ("llvm-" + name), *args], text=True).splitlines()


def resolve(role):
    entry, = role["entry"]
    exit_, = role["exit"]
    if role["build"]["elf"]["sha256"] != image or role["build"]["debug"]["sha256"] != image:
        raise ValueError("wrong Sail image or line table")
    for loc in (entry, exit_):
        path = Path(loc["path"])
        source = (binary.parent / path.name).read_bytes()
        token = source[loc["first"]:loc["stop"]]
        if hashlib.sha256(source).hexdigest() != loc["sha256"] or token.decode() != loc["token"]:
            raise ValueError("source selection changed")
        line = source.count(b"\n", 0, loc["first"]) + 1
        lines = tool("addr2line", "-e", binary, loc["pc"])
        if lines != loc["llvmLines"] or lines[0].split(" (")[0] != f"{path}:{line}":
            raise ValueError("DWARF location changed")
        if int(loc["pc"], 16) != loc["offset"] or line != loc["line"]:
            raise ValueError("inconsistent selector")
    if any(entry[k] != exit_[k] for k in ("sha256", "first", "stop")):
        raise ValueError("entry and return refer to different calls")
    lines = tool("objdump", "-d", "--start-address=" + entry["pc"],
                 "--stop-address=" + hex(exit_["offset"] + 1), binary)
    code = [" ".join(s.split()) for s in lines if s.strip().split(":")[0].isalnum() and ":" in s]
    if code != [" ".join(x["instruction"].split()) for x in (entry, exit_)] or "callq" not in code[0]:
        raise ValueError(f"expected call and immediate return site, got {code}")
    # The original record also names a different model. Keep the source and
    # native targets only. Never substitute a new CAR for that target.
    return {k: role[k] for k in ("target", "role", "scope", "entry", "exit")} | {
        "build": {k: role["build"][k] for k in ("elf", "debug")}
    }


main, = [int(row.split()[0], 16) for row in tool("nm", binary) if row.endswith(" T main")]
selected = [resolve(role) for role in json.loads(roles.read_text()) if role["target"] == "sail"]
if sorted(x["role"] for x in selected) != ["Load", "Step"]:
    raise ValueError("expected exactly Load and Step")
output.write_text(json.dumps(dict(annotations=hashlib.sha256(roles.read_bytes()).hexdigest(), main=main, roles=selected), indent=2))
