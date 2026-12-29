set disable-randomization on
set pagination off
set confirm off
set startup-with-shell off
set auto-load off
starti
python
import gdb, json, os, hashlib
from pathlib import Path

inputs = Path(os.environ["SAIL_INPUTS"])
sites = Path(os.environ["SAIL_SITES"])
out = Path(os.environ["SAIL_OUT"])
gdb.execute("add-symbol-file " + str(inputs / "layout.o") + " 0 -readnow")
compiled = json.loads(sites.read_text())
ev = gdb.parse_and_eval
base = int(ev("(unsigned long)&main")) - compiled["main"]
thread = gdb.selected_thread().global_num
stops = {}
records = []
for role in compiled["roles"]:
    for side in ("entry", "exit"):
        loc, = role[side]
        pc = base + loc["offset"]
        stops[role["role"], side] = pc
        gdb.Breakpoint("*" + hex(pc), internal=True)

fields = dict(pc="zPC.bits", cur_xlen="zxlen", priv="zcur_privilege",
              mepc="zmepc.bits", mcause="zmcause.zbits.bits",
              mtvec="zmtvec.zbits.bits", mstatus="zmstatus.zbits", x0="zzzero_reg.bits")
fields.update({"x%d"%i:"zx%d.bits"%i for i in range(1,32)})

def capture(role, side):
    gdb.execute("continue", to_string=True)
    pc = stops[role, side]
    if gdb.selected_thread().global_num != thread or gdb.selected_frame().pc() != pc:
        raise gdb.GdbError("unexpected thread or stop")
    if side == "entry":
        reg = "$rsi" if role == "Load" else "$rdi"
        gdb.execute("set $bound_model = (ModelImpl *)" + reg)
        gdb.execute("set $bound_sp = $rsp")
        gdb.execute("set $bound_fp = $rbp")
    elif not ev("$rsp == $bound_sp && $rbp == $bound_fp"):
        raise gdb.GdbError("wrong returning frame")
    condition = "$pc == " + hex(pc)
    if side == "exit":
        condition += " && $rsp == $bound_sp && $rbp == $bound_fp"
    if not ev(condition):
        raise gdb.GdbError("condition rejected its own stop")
    values = {}
    for key, member in fields.items():
        expr = "$bound_model->" + member
        v = ev(expr)
        values[key] = dict(expression=expr, value=int(v), size=v.type.sizeof)
    records.append(dict(role=role, side=side, pc=pc, condition=condition,
                        model=int(ev("$bound_model")), values=values))

capture("Load", "entry")
capture("Load", "exit")
if int(ev("$eax")) != 2:
    raise gdb.GdbError("fixture did not return Continue")
for _ in range(3):
    capture("Step", "entry")
    capture("Step", "exit")
if len({r["model"] for r in records}) != 1:
    raise gdb.GdbError("model changed across fixture")
for role in ("Load", "Step"):
    rows, scopes = {}, {}
    for r in records:
        if r["role"] != role:
            continue
        key = role + "." + r["side"]
        rows[key] = dict(id=key, kind="condition", rendered=r["condition"])
        scopes[key] = dict(scope_pc=r["pc"])
        for name, field in r["values"].items():
            ident = key + "." + name
            rows[ident] = dict(id=ident, kind="read", rendered=field["expression"])
    dest = out / (role.lower() + "-final")
    dest.mkdir(exist_ok=True)
    (dest / "projection-inputs.json").write_text(json.dumps(dict(expressions=list(rows.values())), indent=2))
    (dest / "gdb-scoped-arguments.json").write_text(json.dumps(scopes, indent=2))
def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()
(out / "capture.json").write_text(json.dumps(dict(sites=digest(sites), base=base, thread=thread,
    debugger=digest(Path("/proc/self/exe")), gdbData=os.environ["SAIL_GDB_DATA"], layout=digest(inputs / "layout.o"),
    script=digest(Path(os.environ["SAIL_SCRIPT"])), records=records), indent=2))
end
quit
