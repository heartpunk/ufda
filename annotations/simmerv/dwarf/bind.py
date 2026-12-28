"""Bind pinned Simmerv source selectors to x86-64 ELF/DWARF coordinates."""

import hashlib
import json
from pathlib import Path
import re
import struct
import subprocess


if not __debug__:
    raise RuntimeError("binding checks require Python assertions enabled")


HERE = Path(__file__).parent.parent / "source"
SYMBOL = {
    "load": "<simmerv::Emulator>::load_image",
    "machine-step": "<simmerv::cpu::Cpu>::run_soc",
    "hart-step": "<simmerv::cpu::Cpu>::step_block",
}
SOURCE_PREFIX = "https://raw.githubusercontent.com/tommythorn/simmerv/"


def sha(data):
    return hashlib.sha256(data).hexdigest()


def command(*argv, cwd=None):
    return subprocess.check_output(argv, cwd=cwd, text=True).strip()


def bind(root, image, llvm, kind, source_line):
    source_record = (HERE / f"{kind}.source.jsonld").read_bytes()
    annotation = json.loads(source_record)
    target = annotation["target"]
    assert target["source"]["id"].startswith(SOURCE_PREFIX)
    revision, path = target["source"]["id"][len(SOURCE_PREFIX):].split("/", 1)
    assert revision == "7535ff31d46ad26b8ed50b3f8f70588949a868ba"
    assert annotation["id"] == f"urn:ufda:simmerv:{revision}:{kind}.source"
    assert path == ("src/lib.rs" if kind == "load" else "src/cpu.rs")
    source = (root / path).read_bytes()
    line = source_line(target, source, path, revision)

    def l(name, *args):
        return command(llvm / f"llvm-{name}", *args)

    elf = image.read_bytes()
    assert elf[:6] == b"\x7fELF\x02\x01" and struct.unpack_from("<H", elf, 18)[0] == 62
    assert sha(elf) == "29c8deb9b15d7e90e139caed0c43c50b73cf66fb94e61d0995229ef2e627e294"
    phoff, = struct.unpack_from("<Q", elf, 32)
    entsize, count = struct.unpack_from("<HH", elf, 54)
    headers = [struct.unpack_from("<II6Q", elf, phoff + i * entsize) for i in range(count)]
    raw = l("nm", "--print-size", image).splitlines()
    symbols = []
    for row in l("nm", "--demangle", "--print-size", image).splitlines():
        m = re.fullmatch(r"([0-9a-f]+)\s+([0-9a-f]+)\s+[tT]\s+(.*)", row)
        if m and re.sub(r"::h[0-9a-f]+$", "", m[3]) == SYMBOL[kind]:
            symbols.append((int(m[1], 16), int(m[2], 16)))
    (start, size), = symbols
    assert size
    entry_location = l("addr2line", "-e", image, hex(start))
    assert entry_location.endswith(f"/{path}:{line}"), entry_location
    decoded = []
    for row in l("objdump", "-d", f"--start-address={start}", f"--stop-address={start+size}", image).splitlines():
        m = re.fullmatch(r"\s*([0-9a-f]+):\s+((?:[0-9a-f]{2}\s+)+)(.*)", row)
        if m:
            decoded.append((int(m[1], 16), bytes.fromhex(m[2]), m[3].strip()))
    assert decoded and decoded[0][0] == start

    identity = "urn:sha256:" + sha(elf)
    sites, native = [], []
    for pc, insn, text in decoded:
        if pc != start and not re.match(r"retq?\b", text):
            continue
        dwarf = l("dwarfdump", f"--lookup={pc:#x}", image)
        cu = re.search(r"^(0x[0-9a-f]+): Compile Unit:", dwarf, re.M)
        die = re.search(r"^(0x[0-9a-f]+):\s+DW_TAG_subprogram", dwarf, re.M)
        assert cu and die, f"no concrete DWARF subprogram at {pc:#x}"
        specification = re.search(r"DW_AT_specification\s+\((0x[0-9a-f]+)", dwarf[die.end():])
        scope_start = re.search(r"DW_AT_low_pc\s+\((0x[0-9a-f]+)", dwarf[die.end():])
        assert specification and scope_start and int(scope_start[1], 16) == start
        assert "DW_TAG_inlined_subroutine" not in dwarf
        assert start + size == int(re.search(r"DW_AT_high_pc\s+\((0x[0-9a-f]+)", dwarf[die.end():])[1], 16)
        decl = l("dwarfdump", f"--debug-info={specification[1]}", image)
        assert f'/{path}")' in decl
        assert int(re.search(r"DW_AT_decl_line\s+\(([0-9]+)", decl)[1]) == line
        linkage = re.search(r'DW_AT_linkage_name\s+\("([^"]+)"', decl)[1]
        assert f"{start:016x} {size:016x} T {linkage}" in raw or f"{start:016x} {size:016x} t {linkage}" in raw
        found = []
        for i, (type_, flags, f, va, _, n, _, _) in enumerate(headers):
            if type_ == 1 and flags & 1 and va <= pc and pc + len(insn) <= va + n:
                offset = pc - va
                assert elf[f + offset:f + offset + len(insn)] == insn
                found.append((i, offset))
        (segment, offset), = found
        sites.append({"symbol": SYMBOL[kind], "kind": "entry" if pc == start else "machine-return",
                      "segment": segment, "offset": offset, "bytes": insn.hex(),
                      "dwarf": {"section": ".debug_info", "unitOffset": int(cu[1], 16),
                                "subprogramDieOffset": int(die[1], 16),
                                "specificationDieOffset": int(specification[1], 16)}})
        native.append({"id": f"{identity}:segment:{segment}:offset:{offset}",
                       "type": "SpecificResource", "source": identity,
                       "selector": {"type": "FragmentSelector", "value": f"pt-load={segment};offset={offset}"}})
    assert len(sites) >= 2, "no machine return found"
    relation = {"@context": annotation["@context"], "id": annotation["id"] + ":dwarf:" + sha(elf),
                "type": "Annotation", "motivation": "linking",
                "body": {"id": annotation["id"], "purpose": "linking"}, "target": [target, *native]}
    receipt = {"annotation": relation["id"], "sourceAnnotationDigest": sha(source_record),
               "sourceBlobDigest": sha(source), "sourceLine": line,
               "elf": identity, "debugBundle": identity, "sites": sites}
    return {"relation": relation, "receipt": receipt}
