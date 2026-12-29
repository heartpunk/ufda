"""One uncached computational witness per authored GDB annotation."""

def _check(ctx):
    ctx.actions.run(
        executable = "/nix/store/1wbgna3xlprfllr1ysgpy9xiz0rxzglz-python3-3.12.15/bin/python3",
        arguments = ["-I", "-B", ctx.file.check.path, ctx.attr.emulator, ctx.attr.stem, ctx.outputs.out.path],
        inputs = ctx.files.srcs + [ctx.file.check],
        outputs = [ctx.outputs.out],
        env = {"PATH": "/run/current-system/sw/bin"},
        execution_requirements = {"no-cache": "1", "no-remote": "1"},
        mnemonic = "CheckGdbProbe",
    )

_binding = rule(
    implementation = _check,
    attrs = {
        "check": attr.label(allow_single_file = True),
        "emulator": attr.string(),
        "out": attr.output(mandatory = True),
        "srcs": attr.label_list(allow_files = True),
        "stem": attr.string(),
    },
)

def gdb_probes(emulator):
    stage = emulator + "/gdb/"
    previous = emulator + "/dwarf/"
    claims = native.glob([stage + "*.gdb.jsonld"], allow_empty = True)
    if not claims:
        return
    shared = [stage + "launch.json", stage + ".intent.tsr", previous + "wave.json"]
    shared += native.glob([stage + ".dependencies/**"], allow_empty = True)
    shared += native.glob([previous + "*.dwarf.jsonld", previous + "receipts/*/intent.json", previous + "receipts/*/witness"])
    if emulator in ["spike", "simrv"]:
        shared += ["layout.sh"]
    for claim in claims:
        stem = claim[len(stage):-len(".gdb.jsonld")]
        _binding(
            name = emulator + "_" + stem + "_gdb",
            emulator = emulator,
            stem = stem,
            check = "probe.py",
            srcs = shared + claims,
            out = stage + stem + ".witness.json",
            tags = ["manual"],
        )
