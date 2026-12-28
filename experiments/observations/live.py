"""Read the final live stop of the existing annotation probe. No new receipts."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


def stopped():
    import gdb
    from ayxg.eval import eval_expr
    from myvu.gdb import observe, valuation
    from scalar import correspondence, scalar
    from check import check, question

    launch = json.loads(Path("plan.json").read_bytes())["launch"]
    view = scalar(json.loads(Path("schema.json").read_bytes()))
    event = json.loads(Path("result.json").read_bytes())["events"][-1]
    assert gdb.selected_thread().global_num == event["thread"]
    assert gdb.selected_frame().pc() == event["pc"]
    assert int(gdb.parse_and_eval("$hart")) == event["hart"]
    raw, result, ask = observe(launch["expressions"], lambda ctx: correspondence(ctx, view, launch)[0])
    assert json.loads(json.dumps(raw)) == event["raw"]
    check(event, launch, view)
    pc = event["raw"]["pc"][0]
    assert eval_expr(ask(question(view, pc)), valuation(raw))
    assert not eval_expr(ask(question(view, pc ^ 1)), valuation(raw))
    if "tt/board.dtb" in launch["inputs"]:
        # Resume only the bounded ttsim fixture after asking both questions.
        exits = []
        gdb.events.exited.connect(lambda e: exits.append(getattr(e, "exit_code", None)))
        gdb.execute("continue", to_string=True)
        assert exits == [0], exits
        print("ttsim resumed to exit 0")
    Path("observed.json").write_text(json.dumps([event["role"], event["phase"], hex(pc), result.values]))


def live(target, schema, store):
    import probe
    stage = Path("annotations", target, "gdb")
    config = probe.plan(stage, next(iter(probe.read(stage / "launch.json")["bindings"])))
    launch = config["launch"]
    debugger = Path(launch["gdb"])
    runtime = probe.read(Path("../wruh/gdb_deps/linked_objects.json"))
    assert (str(debugger), probe.sha(debugger.read_bytes())) == (
        runtime["gdb"], runtime["gdb_sha256"]) == (launch["gdb"], launch["gdbSha256"])
    with tempfile.TemporaryDirectory() as directory:
        tmp = Path(directory)
        for name, digest in launch["inputs"].items():
            dest = tmp / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(store / digest, dest)
            assert probe.sha(dest.read_bytes()) == digest
        (tmp / "image").chmod(0o700)
        if "config" in launch:
            (tmp / "tiny.cfg").write_text(launch["config"])
        if target == "ttsim":
            # The original run exits before we can query the stopped process.
            launch["args"] += ["--max", "1"]
        (tmp / "plan.json").write_text(json.dumps(config))
        shutil.copyfile(schema, tmp / "schema.json")
        env = dict(os.environ, HOME=directory, LC_ALL="C")
        if "dtc" in launch:
            assert probe.sha(Path(launch["dtc"]).read_bytes()) == launch["dtcSha256"]
            env["PATH"] = str(Path(launch["dtc"]).parent) + ":" + env["PATH"]
        script = f"import sys; sys.dont_write_bytecode=True; sys.path[:0]={sys.path[:1] + env['PYTHONPATH'].split(os.pathsep)!r}; import live; live.stopped()"
        subprocess.run([debugger, "-nx", "-nh", "-batch", "-iex", "set auto-load off",
                        "-iex", "set debuginfod enabled off", "./image", "-x",
                        str(Path(probe.__file__).absolute()), "-ex", "python " + script],
                       cwd=tmp, env=env, stdin=subprocess.DEVNULL, check=True, timeout=90)
        role, phase, pc, values = probe.read(tmp / "observed.json")
        print(target, role, phase, pc, len(values), "slots", flush=True)


if __name__ == "__main__":
    from check import TARGETS
    if not __debug__:
        sys.exit("checks require assertions")
    for target in sys.argv[3:] or TARGETS:
        live(target, Path(sys.argv[1]), Path(sys.argv[2]))
