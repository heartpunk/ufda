"""One uncached computational witness per authored DWARF annotation."""

def _check(ctx):
    ctx.actions.run(
        executable = "/nix/store/1wbgna3xlprfllr1ysgpy9xiz0rxzglz-python3-3.12.15/bin/python3",
        arguments = ["-I", "-B", ctx.file.check.path, ctx.attr.emulator, ctx.attr.stem, ctx.outputs.out.path],
        inputs = ctx.files.srcs + [ctx.file.check],
        outputs = [ctx.outputs.out],
        env = {"PATH": "/run/current-system/sw/bin"},
        execution_requirements = {"no-cache": "1", "no-remote": "1"},
        mnemonic = "CheckDwarfBinding",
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

def dwarf_bindings(emulator):
    stage = emulator + "/dwarf/"
    source = emulator + "/source/"
    shared = [stage + s for s in ["bind.py", "inputs.json", "bindings.jsonl", ".intent.tsr"]]
    shared += native.glob([stage + ".dependencies/**"], allow_empty = True)
    if emulator == "tinyemu":
        shared += [source + "matches.jsonl", source + "postPatch.sh", stage + "sources.sha256"]
    for claim in native.glob([stage + "*.dwarf.jsonld"]):
        stem = claim[len(stage):-len(".dwarf.jsonld")]
        _binding(
            name = emulator + "_" + stem,
            emulator = emulator,
            stem = stem,
            check = "check.py",
            srcs = shared + [source + stem + ".source.jsonld", claim],
            out = stage + stem + ".witness.json",
            tags = ["manual"],
        )
