"""Recompute one reviewed DWARF binding. Never generate or modify an annotation."""
import hashlib
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile

LLVM = Path("/nix/store/19bnwrkj363vlbi4l02i6bs33xyvimql-llvm-21.1.8/bin")


def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def sources(target, files, stage, temp):
    if target == "ttsim":
        with tarfile.open(files / "src.tar") as archive:
            archive.extractall(temp, filter="data")
        return temp
    if target == "tinyemu":
        with tarfile.open(files / "tiny.tar.gz") as archive:
            archive.extractall(temp, filter="data")
        root, = temp.iterdir()
        subprocess.run(["bash", "-e", (stage.parent / "source/postPatch.sh").absolute()],
                       cwd=root, check=True)
        for row in (stage / "sources.sha256").read_text().splitlines():
            expected, name = row.split()
            assert digest(root / name) == expected, name
        return root
    return files


def source_line(target, source, path, revision):
    """Check both selectors against the same raw file before DWARF lookup."""
    src = target["source"]
    assert src["schema:name"] == path
    assert src["schema:sha256"] == hashlib.sha256(source).hexdigest()
    tree = src["schema:isPartOf"]
    if revision is not None:
        owner, repo, rev, file = src["id"].split("githubusercontent.com/")[1].split("/", 3)
        assert (rev, file) == (revision, path)
        assert tree == {"id": f"https://github.com/{owner}/{repo}/tree/{revision}",
                        "schema:version": revision}
    else:
        assert src["id"] == "urn:sha256:" + src["schema:sha256"]
        archive, patch = tree["schema:isBasedOn"]
        root = Path("annotations/tinyemu")
        assert archive["schema:sha256"] == json.loads((root / "dwarf/inputs.json").read_text())["tiny.tar.gz"]
        assert patch == {"schema:name": "postPatch.sh", "schema:sha256": digest(root / "source/postPatch.sh")}
        assert archive["id"] == "https://bellard.org/tinyemu/tinyemu-2019-12-21.tar.gz"
        assert tree["schema:version"] == "tinyemu-2019-12-21 + postPatch.sh@urn:sha256:" + patch["schema:sha256"]
    chars, data = target["selector"]
    assert (chars["type"], data["type"]) == ("TextPositionSelector", "DataPositionSelector")
    text = source.decode("utf-8")
    a, b = chars["start"], chars["end"]
    i, j = data["start"], data["end"]
    assert all(type(n) is int for n in (a, b, i, j))
    assert 0 <= a < b <= len(text) and 0 <= i < j <= len(source)
    assert text[:a].encode() == source[:i] and text[a:b].encode() == source[i:j]
    assert hashlib.sha256(source[i:j]).hexdigest() == target["schema:sha256"]
    return source.count(b"\n", 0, i) + 1


def check(target, name):
    if not __debug__:
        raise RuntimeError("binder assertions must be enabled")
    stage = Path("annotations", target, "dwarf")
    files = stage / ".dependencies"
    for path, expected in json.loads((stage / "inputs.json").read_bytes()).items():
        assert digest(files / path) == expected, path
    spec = importlib.util.spec_from_file_location("binder", stage / "bind.py")
    binder = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(binder)
    kind = name if target in ("simmerv", "tinyemu") else name + ".source"
    with tempfile.TemporaryDirectory() as tmp:
        root = sources(target, files, stage, Path(tmp))
        result = binder.bind(root, files / "image", LLVM, kind, source_line)
    authored = stage / (name + ".dwarf.jsonld")
    claim = json.loads(authored.read_bytes())
    assert result["relation"] == claim, authored
    rows = (json.loads(line) for line in (stage / "bindings.jsonl").read_bytes().splitlines())
    receipts = (row.get("receipt", row) for row in rows)
    expected, = (r for r in receipts if r.get("annotation") == claim["id"])
    receipt = result["receipt"]
    # Keep the reviewed native sites fixed. Recompute revision-dependent fields.
    predecessor = stage.parent / "source" / (name + ".source.jsonld")
    if target == "tinyemu":
        expected.update(inputSHA256=digest(predecessor), outputSHA256=digest(authored),
                        parent="c5f001f5183343f8d049841a157036ed6d189f9f")
    else:
        expected["sourceAnnotationDigest"] = digest(predecessor)
    assert receipt == expected, [k for k in receipt.keys() | expected.keys()
                                 if receipt.get(k) != expected.get(k)]
    if target == "tinyemu":
        assert receipt["outputSHA256"] == digest(authored)
    return receipt


if __name__ == "__main__":
    target, name, output = sys.argv[1:]
    token = Path("annotations", target, "dwarf", ".intent.tsr")
    if not token.stat().st_size:
        raise ValueError("empty timestamp")
    Path(output).write_text(json.dumps({"intentTimestampSHA256": digest(token),
                                        "binding": check(target, name)}, indent=2) + "\n")
