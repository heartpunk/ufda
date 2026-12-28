"""Expose local observation inputs, including the modeled debugger image."""

def _required(ctx, name):
    value = ctx.getenv(name)
    if not value or not value.startswith("/"):
        fail("Provide an absolute path with --repo_env=" + name)
    return value

def _inputs(ctx):
    sail = _required(ctx, "UFDA_SAIL_BUILD_ROOT") + "/"
    src = _required(ctx, "UFDA_SAIL_SOURCE") + "/"
    checks = _required(ctx, "UFDA_ROLE_INPUTS") + "/"
    runtime = json.decode(ctx.read(Label("@wruh//gdb_deps:linked_objects.json")))
    files = {
        "roles.json": checks + "roles.json",
        "sim": sail + "build/c_emulator/sail_riscv_sim",
        "config": sail + "build/config/rv64d_v256_e64.json",
        "firmware": src + "os-boot/build/fw_payload_linux.elf",
        "sail_riscv_sim.cpp": src + "c_emulator/sail_riscv_sim.cpp",
        "riscv_sim.cpp": src + "c_emulator/riscv_sim.cpp",
        "layout.o": checks + "next/aligned/layout.o",
        "gdb-data": str(ctx.path(runtime["gdb"]).dirname.dirname) + "/share/gdb",
        "gdb.car": _required(ctx, "UFDA_NATIVE_CAR"),
        "modeled.elf": runtime["gdb"],
    }
    for name, path in files.items():
        ctx.symlink(path, name)
    ctx.file("BUILD.bazel", "exports_files(%s)\n" % repr([k for k in files.keys() if k != "gdb-data"]) +
             'filegroup(name = "gdb_python", srcs = glob(["gdb-data/python/**/*.py"]), visibility = ["//visibility:public"])\n')

sail_inputs = repository_rule(implementation = _inputs, local = True)
