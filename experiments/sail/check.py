"""Compare every direct projection with its original Sail capture and model link."""
import hashlib
import json
from pathlib import Path
import sys

import dag_cbor
from multiformats import varint
from ayxg.cbor_codec import loads


def frame(stream):
    size = varint.decode(stream)
    data = stream.read(size)
    if len(data) != size:
        raise ValueError("truncated CAR")
    return data


def root(stream):
    cid, = dag_cbor.decode(frame(stream))["roots"]
    return bytes(cid)


def block(stream, cid):
    data = frame(stream)
    payload = data[36:]
    if data[:36] != cid or cid != b"\x01\x71\x12\x20" + hashlib.sha256(payload).digest():
        raise ValueError("CAR block identity mismatch")
    return payload


def check(directory, graph):
    capture = json.loads((directory / "capture.json").read_bytes())
    if capture["sites"] != hashlib.sha256((directory / "sites.json").read_bytes()).hexdigest():
        raise ValueError("capture references different sites")
    with graph.open("rb") as stream:
        shared = root(stream)
        model = dag_cbor.decode(block(stream, shared))
        if model["image_sha256"] != "6b4befd31d84159c3f0fa50c3d1af147a2eb9154513d3202ba1f5dd920978593":
            raise ValueError("unexpected debugger model")
    if capture["debugger"] != model["image_sha256"]:
        raise ValueError("live GDB executable differs from its AYXG model")
    records = capture["records"]
    if [(r["role"], r["side"]) for r in records] != [
        (role, side) for role in ("Load", "Step", "Step", "Step") for side in ("entry", "exit")
    ]:
        raise ValueError("missing or out-of-order invocation")
    for before, after in zip(records[1::2], records[2::2]):
        if before["values"] != after["values"]:
            raise ValueError("observed fields differ across fixture handoff")
    for role in ("Load", "Step"):
        for kind in ("breakpoints", "reads"):
            expected = {}
            for record in records:
                if record["role"] != role:
                    continue
                key = role + "." + record["side"]
                if kind == "breakpoints":
                    expected[key] = record["condition"]
                else:
                    for name, field in record["values"].items():
                        expected[key + "." + name] = field["expression"]
            if len(expected) != (2 if kind == "breakpoints" else 78):
                raise ValueError("incomplete fixture")
            action = role.lower() + "-" + kind
            with (directory / "direct" / (action + ".car")).open("rb") as stream:
                manifest = dag_cbor.decode(block(stream, root(stream)))
                if manifest["action"] != action or bytes(manifest["graph"]) != shared:
                    raise ValueError("wrong projection or shared GDB graph")
                for row in manifest["expressions"]:
                    expr = loads(block(stream, bytes(row["model"])))
                    if expr["id"] != row["id"] or expr["expression"] != expected.pop(row["id"]):
                        raise ValueError("projected expression differs from capture")
                    keys = {"stop"} if kind == "breakpoints" else {"address", "size", "memory"}
                    if set(expr["result"]) != keys:
                        raise ValueError("wrong result type")
                if stream.read(1) or expected:
                    raise ValueError("extra blocks or missing expressions")
                print(action, len(manifest["expressions"]), "checked")


if __name__ == "__main__":
    check(Path(sys.argv[1]).parent, Path(sys.argv[2]))
