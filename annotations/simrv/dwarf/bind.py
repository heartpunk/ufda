"""Bind a committed SimRV source annotation to x86-64 ELF/DWARF sites.

Prototype adapted from the checked Spike binder.
"""

import hashlib
import json
from pathlib import Path
import re
import struct
import subprocess


HERE = Path(__file__).parent.parent / "source"
SYMBOLS = {'load.source': ('_ZN5simrv4core7Machine10initializeB5cxx11Ev',), 'machine-step.prepare.source': ('_ZN5simrv4core7Machine20prepare_runner_cycleEv',), 'machine-step.execute.source': ('_ZN5simrv4core7Machine20execute_runner_cycleEv',), 'machine-step.finalize.source': ('_ZN5simrv4core7Machine21finalize_runner_cycleEv',), 'hart-step.source': ('_ZN5simrv4core3CPU9run_cycleERNS0_7MachineE',)}


def tool(exe, *args, cwd=None):
    return subprocess.check_output(
        [str(exe), *map(str, args)], cwd=cwd, text=True
    ).strip()


def sha(data):
    return hashlib.sha256(data).hexdigest()


def executable_segments(elf):
    if elf[:6] != b"\x7fELF\x02\x01" or struct.unpack_from("<H", elf, 18)[0] != 62:
        raise ValueError("expected a little-endian x86-64 ELF")
    phoff, = struct.unpack_from("<Q", elf, 32)
    entsize, count = struct.unpack_from("<HH", elf, 54)
    for index in range(count):
        kind, flags, offset, address, _, size, _, _ = struct.unpack_from(
            "<II6Q", elf, phoff + index * entsize
        )
        if kind == 1 and flags & 1:  # executable PT_LOAD
            yield index, offset, address, size


def bind(source_root, binary, llvm, kind, source_line):
    annotation_path = HERE / f"{kind}.jsonld"
    data = annotation_path.read_bytes()
    annotation = json.loads(data)
    target = annotation["target"]
    prefix = "https://raw.githubusercontent.com/archlab-sciencetokyo/SimRV/"
    uri = target["source"]["id"]
    if not uri.startswith(prefix):
        raise ValueError("not a pinned SimRV source URI")
    revision, path = uri[len(prefix):].split("/", 1)
    if revision != "156f36215d4122e317dcd7d9fde424bbfe69990e":
        raise ValueError("wrong source pin")
    source = (source_root / path).read_bytes()
    line = source_line(target, source, path, revision)

    def llvm_tool(name, *args):
        return tool(llvm / f"llvm-{name}", *args)

    symbols = {}
    for row in llvm_tool("nm", "--format=posix", "--print-size", binary).splitlines():
        fields = row.split()
        if len(fields) == 4 and fields[1] in {"T", "t"}:
            symbols[fields[0]] = tuple(int(field, 16) for field in fields[2:])

    elf = binary.read_bytes()
    image = "urn:sha256:" + sha(elf)
    native_targets, sites = [], []
    for symbol in SYMBOLS[kind]:
        start, size = symbols[symbol]
        if not size:
            raise ValueError(f"no machine-code extent for {symbol}")
        definitions = llvm_tool("dwarfdump", f"--name={symbol}", binary)
        blocks = re.split(r"(?=^0x[0-9a-f]+:\s+DW_TAG_subprogram)", definitions, flags=re.M)
        matching = []
        for block in blocks:
            die = re.match(r"(0x[0-9a-f]+):\s+DW_TAG_subprogram", block)
            lo = re.search(r"DW_AT_low_pc\s+\((0x[0-9a-f]+)\)", block)
            hi = re.search(r"DW_AT_high_pc\s+\((0x[0-9a-f]+)\)", block)
            if die and lo and hi and int(lo[1], 16) == start and int(hi[1], 16) == start + size:
                matching.append((int(die[1], 16), block))
        (die_offset, definition), = matching
        decl_file = re.search(r'DW_AT_decl_file\s+\("([^"]+)"\)', definition)
        decl_line = re.search(r"DW_AT_decl_line\s+\((\d+)\)", definition)
        if not (decl_file and decl_file[1].endswith("/" + path)
                and decl_line and int(decl_line[1]) == line
                and f'"{symbol}"' in definition):
            raise ValueError(f"DIE does not describe the selected declaration: {symbol}")
        disassembly = llvm_tool(
            "objdump", "-d", f"--start-address={start}", f"--stop-address={start+size}", binary
        )
        instructions = []
        for row in disassembly.splitlines():
            m = re.fullmatch(r"\s*([0-9a-f]+):\s+((?:[0-9a-f]{2}\s+)+)(.*)", row)
            if m:
                instructions.append((int(m[1], 16), bytes.fromhex(m[2]), m[3].strip()))
        if not instructions:
            raise ValueError(f"no decoded instructions for {symbol}")

        rows = llvm_tool("addr2line", "-e", binary, *(hex(pc) for pc, _, _ in instructions)).splitlines()
        if len(rows) != len(instructions):
            raise ValueError(f"unexpected line-table result for {symbol}")
        selected = []
        for i, ((pc, opcode, instruction), dwarf) in enumerate(zip(instructions, rows)):
            match = re.match(r"(.*):(\d+)(?:\s.*)?$", dwarf)
            outcome = None
            if i == 0:
                outcome = "entry"
            elif re.match(r"retq?\b", instruction):
                outcome = "machine-return"
            if outcome:
                if not match or int(match[2]) == 0:
                    raise ValueError(f"missing DWARF line for {symbol} at {pc:#x}")
                candidates = [
                    (segment, fileoff + pc - base, pc - base)
                    for segment, fileoff, base, n in executable_segments(elf)
                    if base <= pc and pc + len(opcode) <= base + n
                ]
                (segment, fileoff, offset), = candidates
                if elf[fileoff:fileoff + len(opcode)] != opcode:
                    raise ValueError(f"ELF bytes disagree at {pc:#x}")
                debug = llvm_tool("dwarfdump", f"--lookup={pc:#x}", binary)
                unit = re.search(r"^(0x[0-9a-f]+): Compile Unit:", debug, re.M)
                if not unit:
                    raise ValueError(f"no DWARF compilation unit at {pc:#x}")
                inline_stack = re.findall(
                    r"^(0x[0-9a-f]+):\s+DW_TAG_inlined_subroutine", debug, re.M
                )
                sites.append({
                    "symbol": symbol, "kind": outcome,
                    "segment": segment, "offset": offset, "bytes": opcode.hex(),
                    "sourceLocation": re.sub(r"^.*?/(src|build|include)/", r"\1/", dwarf),
                    "dwarf": {
                        "section": ".debug_info",
                        "unitOffset": int(unit[1], 16),
                        "subprogramDieOffset": die_offset,
                        "inlineDieOffsets": [int(entry, 16) for entry in inline_stack],
                    },
                })
                native_targets.append({
                    "id": f"{image}:segment:{segment}:offset:{offset}",
                    "type": "SpecificResource",
                    "source": image,
                    "selector": {"type": "FragmentSelector", "value": f"pt-load={segment};offset={offset}"},
                })
                selected.append(outcome)
        expected = {"entry", "machine-return"}
        if not expected.issubset(selected):
            raise ValueError(f"incomplete selection for {symbol}: {selected}")

    relation = {
        "@context": "http://www.w3.org/ns/anno.jsonld",
        "id": f"{annotation['id']}:dwarf:{image.removeprefix('urn:sha256:')}",
        "type": "Annotation",
        "motivation": "linking",
        "body": {"id": annotation["id"], "purpose": "linking"},
        "target": [target, *native_targets],
    }
    receipt = {"annotation": relation["id"], "sourceAnnotationDigest": sha(data),
               "sourceBlobDigest": sha(source), "sourceLine": line,
               "elf": image, "debugBundle": image, "sites": sites}
    return {"relation": relation, "receipt": receipt}


SYMBOLS.update({
    "machine-fast-batch.source": ("_ZN5simrv4core8OsRunner18execute_fast_batchERNS0_7MachineEj",),
    "hart-fast-batch.source": ("_ZN5simrv4core3CPU17run_fast_os_batchERNS0_7MachineEjRKNS0_15FastBatchPolicyE",),
})
