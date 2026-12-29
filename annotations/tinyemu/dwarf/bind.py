"""Check the selected TinyEMU sites in the patched RV64-capable debug build.
PT_LOAD selectors and relation shape follow the UFDA ttsim DWARF pilot.
"""
import hashlib
import json
from pathlib import Path
import re
import struct
import subprocess


parent = "c5f001f5183343f8d049841a157036ed6d189f9f"
HERE = Path(__file__).parent.parent / "source"

def bind(root, binary, llvm_dir, kind, source_line):
    elf = binary.read_bytes()
    digest = hashlib.sha256(elf).hexdigest()
    assert digest == "97c8d4b0f5917f9c132101f8c0aa6385b5bac1fc4707dc3d545eb351b477dbec"
    image = "urn:sha256:" + digest
    assert elf[:6] == b"\x7fELF\x02\x01" and struct.unpack_from("<H", elf, 18)[0] == 62
    phoff, = struct.unpack_from("<Q", elf, 32)
    entsize, count = struct.unpack_from("<HH", elf, 54)
    segments = [struct.unpack_from("<II6Q", elf, phoff + i * entsize) for i in range(count)]


    def llvm(tool, *args):
        exe = llvm_dir / ("llvm-" + tool)
        return subprocess.check_output([exe, *args, binary], text=True)


    # Fixed ELF addresses from inspection. Keep both XLENs of the MAX_XLEN=64 unit.
    cuts = {
        "machine-load": [("riscv_machine_init", 0x40e0a0, 0x40e616)],
        "machine-step": [("riscv_machine_interp", 0x40ca60, 0x40ca67)],
        "hart-load": [("riscv_cpu_init64", 0x41ac60, 0x41ace7)],
        "hart-step": [("riscv_cpu_interp64", 0x422050, 0x4220a2)],
        "dispatch": [("riscv_cpu_interp_x32", 0x41f190, 0x41f604),
                     ("riscv_cpu_interp_x64", 0x41bf50, 0x41c224)],
        "clock": [("main", 0x402530, 0x4029fc)],
    }
    symbols = llvm("nm", "-S").splitlines()
    matches = list(map(json.loads, (HERE / "matches.jsonl").read_text().splitlines()))
    assert [item["id"].split(":")[-1] for item in matches] == [k + ".source" for k in cuts]
    match = matches[list(cuts).index(kind)]
    data = (HERE / (kind + ".source.jsonld")).read_bytes()
    annotation = json.loads(data)
    target = annotation["target"]
    source = (root / match["file"]).read_bytes()
    assert annotation["id"] == match["id"]
    assert hashlib.sha256(source).hexdigest() == match["sha256"]
    line = source_line(target, source, match["file"], None)
    relation = {
        "@context": "http://www.w3.org/ns/anno.jsonld",
        "id": annotation["id"] + ":dwarf:" + digest,
        "type": "Annotation", "motivation": "linking",
        "body": {"id": annotation["id"], "purpose": "linking"},
        "target": [target],
    }
    sites = []
    for symbol, start, last in cuts[kind]:
        size, = [int(row.split()[1], 16) for row in symbols
                 if row.startswith(f"{start:016x} ") and row.endswith(" " + symbol)]
        assert start < last < start + size
        text = llvm("objdump", "-d", f"--start-address={start}", f"--stop-address={start + size}")
        if kind == "hart-step":
            for name, address, _ in cuts["dispatch"]:
                assert f"0x{address:x} <{name}>" in text
        for pc in ([last] if kind == "clock" else [start, last]):
            raw, asm = re.search(rf"^\s*{pc:x}:\s+((?:[0-9a-f]{{2}}\s+)+)(.*)$", text, re.M).groups()
            opcode = bytes.fromhex(raw)
            debug = llvm("dwarfdump", f"--lookup={pc:#x}")
            unit = re.search(r"(0x\w+): Compile Unit:", debug)[1]
            die, tag = re.search(r"(0x\w+):\s+DW_TAG_(subprogram|inlined_subroutine)", debug).groups()
            location = debug.split("Line info: ")[1].strip()
            if kind.startswith("hart") or kind == "dispatch":
                assert unit == "0x0003585c"
            if kind == "machine-step" and pc == last:
                role = "indirect-tail-jump"
                assert tag == "inlined_subroutine" and '"riscv_cpu_interp"' in debug
                assert re.search(r"DW_AT_call_line\s+\(1018\)", debug) and opcode.hex() == "ff6010"
            else:
                assert tag == "subprogram" and f'("{symbol}")' in debug
                assert f'("/tiny/{match["file"]}")' in debug
                if kind == "clock":
                    role = "clock-store"
                    assert location.startswith(f"file 'temu.c', line {line},")
                    assert opcode.hex() == "c784249000000001000000"
                else:
                    assert re.search(rf"DW_AT_decl_line\s+\({line}\)", debug)
                    role = "entry" if pc == start else "machine-return"
                    if pc == last:
                        assert opcode == b"\xc3"
            (segment, offset, fileoff), = [
                (i, pc - base, off + pc - base)
                for i, (typ, flags, off, base, _, n, _, _) in enumerate(segments)
                if typ == 1 and flags & 1 and base <= pc and pc + len(opcode) <= base + n]
            assert elf[fileoff:fileoff + len(opcode)] == opcode
            relation["target"].append({
                "id": f"{image}:segment:{segment}:offset:{offset}",
                "type": "SpecificResource", "source": image,
                "selector": {"type": "FragmentSelector", "value": f"pt-load={segment};offset={offset}"}})
            sites.append(dict(symbol=symbol, kind=role, pc=hex(pc), segment=segment, offset=offset,
                              bytes=opcode.hex(), instruction=asm.strip(), location=location,
                              unit=unit, die=die, tag=tag))
    encoded = (json.dumps(relation, indent=2) + "\n").encode()
    receipt = dict(parent=parent, predecessor=match["id"], inputSHA256=hashlib.sha256(data).hexdigest(),
                   sourceLine=line, annotation=relation["id"], elf=image, sites=sites,
                   outputSHA256=hashlib.sha256(encoded).hexdigest())
    return {"relation": relation, "receipt": receipt}
