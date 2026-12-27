# RV64 observations for the debugger wave

This draft defines which readings a reviewer can compare across RV64 implementations. [RV64Observations.lean](RV64Observations.lean) specifies the fields and checks how already projected expressions assemble into a symbolic view.

The Lean file requires the UFDA handoff module `ToolCoordinates` and FSOA's `Fsoa.SymbolicRelation`. The public base does not yet include that build. This document and the Lean declarations are available for design review while the dependencies are prepared.

## What is shared

The unit is one selected hart at one named observation point. Use the same vocabulary for the direct Sail reference. The host state, field paths, privilege representation, hart selection and operations that advance time belong to each implementation. A guest value belongs to an invocation and phase. A value of the same sort taken from another hart or another phase does not fill the request.

Start with scalar for every target. The ordered positions are pc at 0, x1 through x31 at 1–31, effective XLEN and privilege at 32–33, then mepc, mcause, mtvec and mstatus at 34–37. The names are for interchange. Lean indexes by position and sort. Preserve the exact context version and field name with every observation. Adding x0 via withZero creates a derived context with shifted positions. Do not reuse indices between the two. A backend's own x0 reading remains a separate consistency check. Never use host RIP, a DWARF address, or a debugger cursor for the architectural PC.

For each raw reading record its expression, type, width, evaluation context, and explicit normalization. XLEN is a bit count, not the ordinal of a Sail or C++ enum. Privilege uses the architecture's mode encoding. Keep virtualization separate. Raw CSR values are comparable only under an agreed interpretation of their bits. This draft does not equate inaccessible fields with zero, collapse aliases, or supply a mask from observed agreement. In particular a CSR read with side effects must not be used as a passive probe.

The scalar request covers 38 stored fields. Deriving x0 gives 39 observations. Extend coverage in groups, keeping a distinct identity for each requested context. The translation group names selected trap, privilege and dispatch inputs only. Neither it nor scalar is a complete execution state. floatD requests raw F/D register bits and fcsr. For vectors use the configured VLEN and retain vector control state, for PMP use the configured entries and granularity. Those last groups are design notes. A profile that does not include them makes no claim about them.

RAM is guest physical. A captured range is evidence for those bytes only. Compare only after required coverage on BOTH sides is established. Taking the intersection silently would allow empty agreement. No equality of whole RAM arrays with arbitrary filler bytes. Do not materialize an address space in GDB. Preserve mappings and ranges and defer construction of total AYXG arrays to a representation with explicit coverage. Keep device effects, time and interrupts that arrive from the environment in the platform history. Hart-local interrupt state still belongs to the hart.

## Exact predecessor and consumer

Use the existing Web Annotation format. Link each GDB expression annotation to the exact DWARF annotation ID and relevant native target(s), with their committed hashes. Multiple readings can share a site. Alternative expressions can describe the same slot. A mapping from the prior annotation to a probe is itself an explicit linking annotation. Record the particular interpretation and the participants in its body. Labels alone do not generate execution.

For example, SimRV's OsRunner::execute_fast_batch and its CPU::run_fast_os_batch call need distinct probe scopes. The machine handler can return before entering the hart. UART service after a hart call belongs to the handler and lies outside the hart cut. A guest debugger observing AUIPC provides separate evidence. A successful guest packet does not supply a host expression for CPU state.

At each observation boundary, apply the following requirements. The type names below identify the relevant parts of the research implementation.

1. NativeSite, DwarfContext and LocatedSite fix the executable, source scope and runtime relocation. ProbeSpec records an expression and when it is evaluated. Keep an actual URI or content address for the expression text. Before/after a host instruction and entry/exit of an invocation are different axes.
2. Bind the selected hart and invocation at entry. Describe the FSOA monitor roles entry, capture, exit, input and output. Match returns to this invocation, accounting for all candidate exits. A non-returning tail transfer, an inline site and a native return are different evidence. Do not infer Load success or guest retirement from any of them.
3. Preserve raw GDB captures. Normalize only supported values for a Sample. Its Context must identify the actual binding and stop evidence. Its type parameter alone cannot enforce provenance. Keep a reason for every missing observation in the annotation report, distinguishing unavailable at this site, unsupported architectural feature, failed expression and unattempted. A complete matrix of statuses is reviewable even if no complete view exists.
4. At the later projection stage, use the same selected fields with Readings H G. The GDB expression and its resulting symbolic expression have different targets. Only then can ProbeBinding refer to a ModelSite. Assembly is an operation on already projected expressions. It does not perform projection, select a candidate by itself or prove its provenance.
5. The output of assemble is directly usable as a SymbolicView. Entry-relative output may use H ++ K per Monitor. MUPU consumes monitors. Any later validity, admissibility, state correspondence or quotient belongs to its own construction. An observation set does not itself establish a valid MUPU solution.

## Review criteria for the six targets

- TinyEMU tracks the RV64 instantiation, both XLEN loops and the indirect tail transfer. Its host clock is a platform input.
- ttsim distinguishes raw image loading, reset preparation and the cumulative scheduler budget. Locate hart state within the scheduler.
- SimRV distinguishes the detailed fallback and both fast scopes. State which side of post-call service is captured.
- Simmerv distinguishes machine work, block execution and exception exits. Distinguish a return from Load from evidence that loading succeeded.
- Spike distinguishes machine budget and hart dispatch. Preserve all return candidates and the inline entry context.
- RVVM keeps board ticks separate from concurrent hart execution. Do not assemble samples from different times into an invented atomic snapshot.

The first comparison asks whether corresponding observations agree on independently specified inputs. Keep retirement, trap, wait, progress, and platform effects distinct from state equality. Dispatch admissibility must be stated independently of what probes worked. Record unsupported or unresolved cases, including effects of excluded capabilities on subsequent admitted operations.

## Reviewable limitations

The Lean checks concern typed assembly only. Even an exchange of x1 and x2 by an erroneous backend can be well typed. Exercise this with distinct register values and compare against an independent guest observation where available. Also check invocation mismatches, missing readings and stale binary identity. There is no GDB collector, conversion from raw captures, model projection, or new execution semantics in this draft.
