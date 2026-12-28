"""Exercise existing GDB witnesses without modifying or reissuing receipts."""
import json
from pathlib import Path
import sys

from ayxg.eval import eval_adapter, eval_expr
from ayxg.expr import TypedExpr as E
from ayxg.qfabv import BoolSort
from myvu.gdb import valuation
from oqqo import preimage
from scalar import correspondence, scalar

TARGETS = ("ttsim", "simrv", "simmerv", "spike", "tinyemu", "rvvm")


def question(view, pc):
    return view.expression(E.equal(E.var("pc", view.declarations[0].sort),
                                   E.bv_lit(64, pc)), BoolSort())


def check(event, launch, view):
    raw = event["raw"]
    source = valuation(raw)
    forward, backward = correspondence(source.context, view, launch)
    result = eval_adapter(forward, source)
    assert result is not None
    assert eval_adapter(backward, result) == source
    expected = {k: v[0] for k, v in raw.items() if k != "x0"}
    expected["priv"] = event["priv"]
    assert {d.name: v for d, v in zip(view.declarations, result.values)} == expected
    for pc in (expected["pc"], expected["pc"] ^ 1):
        q = question(view, pc)
        assert eval_expr(preimage(forward, q), source) == (pc == expected["pc"])
    for key, bad in (("x0", 1), ("xlenBits", 65), ("priv", 255)):
        invalid = valuation({**raw, key: [bad, *raw[key][1:]]})
        assert eval_adapter(forward, invalid) is None
        assert not eval_expr(preimage(forward, question(view, expected["pc"])), invalid)


def replay(target, view):
    import probe
    stage = Path("annotations", target, "gdb")
    launch = probe.read(stage / "launch.json")
    wave = probe.sha((stage / "wave.json").read_bytes())
    roles = set()
    count = 0
    for path in stage.glob("receipts/*/intent.json"):
        intent = probe.read(path)
        if intent["wave_sha256"] != wave:
            continue
        role = Path(intent["target"]["annotation"]).name.removesuffix(".gdb.jsonld")
        assert probe.plan(stage, role)["launch"] == launch
        roles.add(role)
        for event in probe.read(path.parent / "witness")["events"]:
            if "raw" in event:
                check(event, launch, view)
                count += 1
    assert roles == set(launch["bindings"]) and count > 0
    print(target, len(roles), "roles,", count, "recorded readings including repeats")


if __name__ == "__main__":
    if not __debug__:
        sys.exit("checks require assertions")
    view = scalar(json.loads(Path(sys.argv[1]).read_bytes()))
    for target in TARGETS:
        replay(target, view)
