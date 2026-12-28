"""GDB capture adapter: read only the declared bytes of each stopped QEMU process."""
import gdb
import json
import os
from pathlib import Path

data = Path(os.environ["UFDA_FSOA_DATA"])
capture = Path(os.environ["UFDA_FSOA_CAPTURE"])
manifest = json.loads(Path(os.environ["UFDA_FSOA_INDEX"]).read_text())
selectors = {
    ("load", "entry"): "load.elf-entry",
    ("load", "exit"): "load.guest-exit",
    ("step", "entry"): "step.guest-entry",
    ("step", "exit"): "step.guest-matching-exit",
}
observations = []
gdb.execute("file " + os.environ["UFDA_FSOA_QEMU"], to_string=True)
for stop in manifest["matches"]:
    mode, phase = stop["mode"], stop["phase"]
    image = stop["qemu"]
    path = capture / mode / image["file"]
    assert path.stat().st_size == image["size"], path
    gdb.execute("core-file " + str(path), to_string=True)
    frame = gdb.newest_frame()
    assert frame.pc() == image["pc"], path
    assert int(frame.read_register("rsp")) == image["sp"], path
    assert list(gdb.selected_thread().ptid) == image["ptid"], path
    registers = []
    base, = {row["qemu_env_base"] for row in stop["expressions"]}
    for row in stop["expressions"]:
        read = row["qemu_read"]
        actual = bytes(gdb.selected_inferior().read_memory(read["address"], read["width"]))
        registers.append(dict(id=row["id"].split(".")[-1], address=read["address"],
                              guest=row["guest_value"], bytes=list(actual)))
    observations.append(dict(selector=selectors[mode, phase], base=base, registers=registers))
Path(os.environ["UFDA_FSOA_OBSERVATIONS"]).write_text(json.dumps(observations) + "\n")
