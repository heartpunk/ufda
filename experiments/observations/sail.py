"""Regression against the historical C++ capture, independent of the six waves."""
import sys
from pathlib import Path

import probe
from ayxg.eval import eval_adapter
from check import check
from myvu.gdb import valuation
from scalar import CONTEXT, correspondence, scalar


def replay(schema, capture, header):
    assert probe.sha(capture.read_bytes()) == "b427e97b106d0e276fd196625789749ea6674b61ebc828707cbf6991e4a3124d"
    assert probe.sha(header.read_bytes()) == "1b0eeabff83753001ae5e764bcf997651ae9b06030c9462853336661931eda75"
    assert "enum zPrivilege : int { zUser, zVirtualUser, zSupervisor, zVirtualSupervisor, zMachine };" in header.read_text()
    view = scalar(probe.read(schema))
    # The captured fixture has no virtualization field. Never collapse VU or VS.
    launch = {"context": CONTEXT, "privilegeEncoding": {"0": 0, "2": 1, "4": 3}}
    records = probe.read(capture)["records"]
    for record in records:
        raw = {name: [v["value"], v["expression"], 8 * v["size"]]
               for name, v in record["values"].items()}
        raw["xlenBits"] = raw.pop("cur_xlen")
        assert raw["priv"][1] == "$bound_model->zcur_privilege"
        check({"raw": raw, "priv": {0: 0, 2: 1, 4: 3}[raw["priv"][0]]}, launch, view)
        forward, _ = correspondence(valuation(raw).context, view, launch)
        for virtual in (1, 3):
            assert eval_adapter(forward, valuation({**raw, "priv": [virtual, *raw["priv"][1:]]})) is None
    print("Sail C++ historical capture", len(records), "readings")


if __name__ == "__main__":
    if not __debug__:
        sys.exit("checks require assertions")
    replay(*map(Path, sys.argv[1:]))
