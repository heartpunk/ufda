"""Prepare the declared local inputs and print one annotation-provenance target."""
import json
from pathlib import Path
import sys

if len(sys.argv) not in (3, 4):
    sys.exit("usage: prepare.py CLAIM ARTIFACT_STORE [WRUH_ROOT]")
claim, store = map(Path, sys.argv[1:3])
stage = claim.parent
target = stage.parent.name
kind = stage.name
assert kind in ("dwarf", "gdb")
name = claim.name.removesuffix(f".{kind}.jsonld")
assert stage == Path("annotations", target, kind) and claim.is_file()
if kind == "gdb":
    manifest = stage / "launch.json"
    launch = json.loads(manifest.read_text())
    inputs = launch["inputs"]
    # The same runtime manifest that WRUH checks before extracting GDB.
    manifest_path = (Path(sys.argv[3]) if len(sys.argv) == 4 else Path("../wruh")) / "gdb_deps/linked_objects.json"
    runtime = json.loads(manifest_path.read_text())
    if (launch["gdb"], launch["gdbSha256"]) != (runtime["gdb"], runtime["gdb_sha256"]):
        raise ValueError("GDB launch differs from the WRUH extraction input")
    pins = []
    files = {"linked_objects.json": manifest_path, "gdb": Path(runtime["gdb"])}
    if files.keys() & inputs.keys():
        raise ValueError("launch inputs shadow debugger files")
    previous = stage.parent / "dwarf"
    antecedent = previous / (name + ".dwarf.jsonld")
    extra = [manifest, Path("annotations/probe.py"), previous / "wave.json"]
    if "layout.o" in inputs:
        extra.append(Path("annotations/layout.sh"))
    for role, receipt in launch["bindings"].items():
        root = previous / "receipts" / receipt
        extra.extend([root / "intent.json", root / "witness"])
        if role != name:
            extra.extend([stage / (role + ".gdb.jsonld"), previous / (role + ".dwarf.jsonld")])
    mnemonic, suffix = "CheckGdbProbe", "_gdb"
else:
    manifest = stage / "inputs.json"
    inputs = json.loads(manifest.read_text())
    files = {}
    pins = [Path("annotations/check.py"), stage / "bind.py", manifest]
    source = stage.parent / "source"
    antecedent = source / (name + ".source.jsonld")
    if target == "tinyemu":
        pins.extend([source / "matches.jsonl", source / "postPatch.sh", stage / "sources.sha256"])
    extra = [stage / "bindings.jsonl"]
    mnemonic, suffix = "CheckDwarfBinding", ""

files.update({relative: store / digest for relative, digest in inputs.items()})
for relative, path in files.items():
    artifact = path.resolve(strict=True)
    dest = stage / ".dependencies" / relative
    dest.parent.mkdir(parents=True, exist_ok=True)
    if not dest.is_symlink():
        dest.symlink_to(artifact)
    if dest.resolve(strict=True) != artifact:
        raise ValueError(f"stale dependency: {dest}")
    pins.append(dest)
print(json.dumps(dict(
    annotation=claim, label=f"//annotations:{target}_{name}{suffix}",
    intent_input=stage / ".intent.tsr", output=stage / (name + ".witness.json"),
    mnemonic=mnemonic, pins=pins, extra_provenance=extra,
    predecessor={"previous": antecedent},
), default=str, indent=2))
