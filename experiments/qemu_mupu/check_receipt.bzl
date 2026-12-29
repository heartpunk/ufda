"""Exercise the ordinary Lean MUPU consumer with its declared capture artifacts."""

load("@ifrl//bazel/lean:defs.bzl", "LeanModuleContextInfo", "LeanModuleInfo")
load("@ifrl_lean_tools//:tools.bzl", "LEAN")

def _check_receipt(ctx):
    checker = ctx.file.checker
    receipt = ctx.file.receipt
    stamp = ctx.outputs.out
    problem = ctx.attr.problem[LeanModuleInfo]
    fp = ctx.attr.executable_fp[LeanModuleInfo]
    context = ctx.attr.problem[LeanModuleContextInfo]
    imports = dict(context.imports)
    imports[problem.name] = [[problem.olean.path]]
    imports[fp.name] = [[fp.olean.path]]
    setup = ctx.actions.declare_file(ctx.label.name + ".setup.json")
    ctx.actions.write(setup, json.encode({
        "name": "CheckReceipt",
        "package": "ufda",
        "isModule": False,
        "options": {},
        "plugins": [],
        "dynlibs": [],
        "importArts": imports,
    }))
    ctx.actions.run(
        executable = LEAN,
        inputs = depset(
            [checker, setup, problem.olean, fp.olean, ctx.file.native_car, receipt, ctx.file.capture, ctx.file.model] +
            ctx.files.library_cars,
            transitive = [context.inputs],
        ),
        outputs = [stamp],
        arguments = [
            "--load-dynlib=" + ctx.file.native_car.path,
            "--root", checker.dirname,
            "--setup", setup.path,
            "--run", checker.path, receipt.path, stamp.path,
        ],
        env = {"LEAN_PATH": context.lean_path},
        mnemonic = "QemuMupuCheckReceipt",
        progress_message = "Loading the captured QEMU MUPU problem %{label}",
    )
    return [DefaultInfo(files = depset([stamp]))]

qemu_mupu_check_receipt = rule(
    implementation = _check_receipt,
    attrs = {
        "checker": attr.label(mandatory = True, allow_single_file = [".lean"]),
        "problem": attr.label(mandatory = True, providers = [LeanModuleInfo, LeanModuleContextInfo]),
        "executable_fp": attr.label(mandatory = True, providers = [LeanModuleInfo]),
        "native_car": attr.label(mandatory = True, allow_single_file = True),
        "receipt": attr.label(mandatory = True, allow_single_file = [".json"]),
        "capture": attr.label(mandatory = True, allow_single_file = True),
        "model": attr.label(mandatory = True, allow_single_file = True),
        "library_cars": attr.label(mandatory = True, allow_files = True),
        "out": attr.output(mandatory = True),
    },
)
