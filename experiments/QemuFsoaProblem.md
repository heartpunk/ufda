# QEMU Load/Step FSOA problem (first fixture)

Source: the QEMU 10.2.4 host transition relation for ELF SHA-256
`82fe5814cbf48052791051c875f63f2dde988e452fb15ab7d138ce4fa58c6014`.
Load and Step use separate fixtures. Monitor build outputs are private.

## Select the stops

- **Load:** enter at `load.elf-entry` (`UFDA_LOAD_ENTRY`) inside the bound
  generic loader activation. Use the saved thread, return PC and stack to pair
  the ELF return, and the outer loader return, with their calls. The success
  exit is the first `cpu_exec` for the bound device's CPU after those matching
  returns and the device and ROM resets. Check the expected entry PC, initial
  stack and image bytes **at** that exit. The monitor includes those checks in
  its final breakpoint; they belong to the output assertion here, not the
  selector. A wrong value at the structural exit must fail the assertion.
- **Step:** enter at `step.guest-entry` under `step.tb-activation`. Exit at the
  first `step.guest-matching-exit`, with the saved GDB thread, dispatch frame
  and CPU environment, and that activation's exit TCI pointer.

## Relate the two states at each stop

Use the GDB-resolved lvalues below.
For this binary, let `p` be the relevant boundary's CPU environment pointer
and `M` the QEMU host byte memory at the **same** boundary. Keep both live.

| Guest coordinate | QEMU lvalue | Relation |
|---|---|---|
| RAX | `$m_fsoa_env->regs[0]` | `guest.rax = load64le(M, p)` |
| RSP | `$m_fsoa_env->regs[4]` | `guest.rsp = load64le(M, p + 32)` |
| CS selector | `$m_fsoa_env->segs[1].selector` | `guest.cs = zeroExtend64(load32le(M, p + 208))` |

At Load entry, `p = &((X86CPU *)$m_device->cpu)->env`; at Load exit,
`p = &((X86CPU *)cpu)->env`; for Step use `$m_step_env` at both stops.
The equality clauses compare independent guest inputs with typed reads.
Neither the address observed in a core nor the result of a captured equality
is a constant in the mapping. The typed AYXG roots for this draft are in
`ufda/experiments/qemu-fsoa/mappings.car`. For each of the twelve
matches, the actual native GDB evaluator of the parsed expression called
`read_value_memory` with the corresponding address and width. Subtracting
the boundary CPU base from that address gives the offset above. The Lean
emitter builds the typed symbolic reads from those receipts and checks
agreement, independent perturbation on each side, and relocation.

## Required output

For each admitted source entry, the corresponding guest input must admit
exactly the observed successful guest outcomes obtained by running the QEMU
host model to the first matching exit and applying the exit mapping.
Interior host states do not count as guest transitions. If two admitted
host representatives of one guest input produce different observed outcome
sets, this guest view is insufficient; report that instead of picking a
representative. The three-coordinate slice is the first mapping fixture, not
a complete guest-state interface or a classification of fault and no-exit
outcomes.

The native monitors and comparison receipts are concrete evidence. The
compiled AYXG clauses describe the live boundary relation. Neither is a
compiled QEMU guest transition.

The public fixture uses the twelve GDB evaluator receipts for the ELF above
and the original capture index reports GDB SHA-256 `6b4befd31d84159c3f0fa50c3d1af147a2eb9154513d3202ba1f5dd920978593`. The recorded guest values and
little-endian reads are retained at offsets 0, 32 and 208 relative to a
synthetic base of 4096. Process identities, addresses, maps and cores are
omitted. The original typed mapping is unchanged.

## Run the four-cut fixture

Set UFDA_ARTIFACTS to a prepared monitor directory with the Lean artifacts
index, setup JSON and native reader. Set UFDA_EXECROOT to the Bazel execution root for relative setup paths. Set UFDA_GDB to a compatible GDB 17.2 executable for private replay. Replay with a different debugger build does not reproduce the original capture environment. Run `./experiments/run-qemu-fsoa-fixture`
from UFDA to test stored observations. To reread private cores instead, export
UFDA_FSOA_INDEX pointing to the original paired-stop index and pass the
capture directory as the first argument. This also needs the matching ELF
under the monitor directory. Neither mode provisions the runtime.

The Lean problem takes the host
model's first-matching-exit relation as input to its correctness statement.
