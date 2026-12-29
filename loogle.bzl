"""Build a search-only Lean import root from Bazel's module providers."""

load("@ifrl//bazel/lean:defs.bzl", "LeanModuleInfo", "lean_module")

def _imports(ctx):
    names = sorted({dep[LeanModuleInfo].name: True for dep in ctx.attr.modules})
    ctx.actions.write(ctx.outputs.out, "".join(["import " + name + "\n" for name in names]))

_imports_file = rule(
    implementation = _imports,
    attrs = {
        "modules": attr.label_list(providers = [LeanModuleInfo]),
        "out": attr.output(mandatory = True),
    },
)

def search_root(name, modules, visibility = None):
    """Import the declared module graph without adding any application imports."""
    _imports_file(
        name = name + "_imports",
        modules = modules,
        out = name + ".lean",
    )
    lean_module(
        name = name,
        src = name + ".lean",
        module_name = name,
        package_name = "ufda",
        transitive_imports = True,
        legacy = True,
        tags = ["manual"],
        deps = modules,
        visibility = visibility,
    )

def _package_search_root_impl(name, visibility):
    search_root(
        name = name,
        modules = [":" + k for k, r in native.existing_rules().items() if r["kind"] == "_module_rule"],
        visibility = visibility,
    )

package_search_root = macro(implementation = _package_search_root_impl, finalizer = True)
