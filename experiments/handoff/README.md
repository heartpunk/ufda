# Concrete/symbolic handoffs

Run the Lean CI check from the repository root with
`nix develop .#ci --command bash .ci/lean.sh`. The shell supplies Bazel,
Lean and the pinned IFRL rules. The script selects the handoff modules
explicitly alongside the existing tests.

The full check is pending public dependencies. MUPU's `LayerOneSketch`
needs UTEM's `Reference.NativeCar` and AYXG's symbolic first exits.
This blocks `GdbAyxg` and its consumers. To check the independent modules
inside `nix develop .#ci`, run

```bash
bazel build --lockfile_mode=off --override_module=ifrl="$IFRL_ROOT" \
  //experiments/handoff:{RideauAyxg,SoteriaBoundary,DhyveDirector,S2eConsistency}
```

The individual labels below use the same IFRL override.

`bazel build //experiments/handoff:RideauAyxg` checks the scratch experiment against AYXG.

Rideau, *Reconciling Semantics and Reflection*, draft 7, §§4.2.1, 4.2.3 and 4.2.7: an interpretation is defined on observable cuts, maps arrows between them, and preserves composition. Realizing an abstract arrow and stabilizing an interrupted concrete run are separate obligations.

The examples use AYXG labeled traces. Separately valid Load and Step runs may agree on a debugger view but disagree on the middle state. A real adapter arrow makes the joined trace valid in the toy model.

## Soteria-style contract

`bazel build //experiments/handoff:SoteriaBoundary` checks a Lean model of Soteria's
`nondet` and `assume` operations, not an invocation of the OCaml library.
See [the Soteria tutorial](https://ocaml.org/p/soteria/0.2.3/doc/core_symex.html).

The model guesses the return value and post-state and filters them with a relation
on the incoming state. Lean proves that the construction denotes exactly that
relation. Two counter calls agree on one intermediate state. Dropping the return
constraint admits a duplicate ID even if the final counter matches.
Accepted transitions form AYXG arrows; contract validity is not a native witness.

## S2E execution consistency

`bazel build //experiments/handoff:S2eConsistency` checks a separate AYXG
sketch of [Chipounov, Kuznetsov, and Candea, §3 and Figure 3](https://dslab.epfl.ch/pubs/s2e-tocs.pdf#page=8).

A unit path is globally feasible when it is the observation of an AYXG system
trace starting at an allowed initial state. Mathlib's `GaloisConnection` relates
the image of the concrete trace set to the preimage of the admitted unit paths.
It lets us state coverage on either side without claiming that every admitted
path has a concrete witness.

SC-CE and SC-UE can miss real paths, but they cannot admit a path without a
system witness. SC-SE requires both directions for an exhaustive analysis.
RC-LC retains the API constraints on results and effects and can cut off paths
whose injected data affect an environment branch. RC-OC drops the API
constraints while retaining the unit's data constraints; RC-CC retains only
control-flow constraints. The latter two admit every globally feasible path.

The small allocation example distinguishes an API-valid result that is absent
from the toy environment from a result that violates the API. The sketch
assumes the backend supplies the branch-dependence fact. It does not implement
S2E's executor or exploration algorithm.

## DHYVE Director

`bazel build //experiments/handoff:DhyveDirector` checks the control protocol
sketch, not the DHYVE emulator. See
[Graugaard and Kristiansen, thesis §4.4.3](https://github.com/pgraug/dhyve-src/blob/55d90e06afefb158f68e6bbb6a7124f5f8c6af68/bachelorproject.pdf)
and the [request/response types](https://github.com/pgraug/dhyve-src/blob/55d90e06afefb158f68e6bbb6a7124f5f8c6af68/dhv/crates/dhv-common/src/director.rs#L255-L436).
The [daemon guards](https://github.com/pgraug/dhyve-src/blob/55d90e06afefb158f68e6bbb6a7124f5f8c6af68/dhv/crates/dhvd/src/director.rs#L1730-L1797)
distinguish the expected stop sequence from a future target branch count.

The successful subset has paused inspection, mutation, and capture, a new
created session from a saved image, and start/resume followed by a stop event.
A stop on a normal requested run needs an AYXG machine trace. Inspection leaves the
machine unchanged; mutation is an explicit controller action, not a machine
step. The backend supplies reads, writes and the relation for machine steps.
The sketch does not implement the wire format, event transport, snapshot storage,
or the one-live-runtime scheduler. It treats the stop coordinates as supplied by
the backend and only models single targets and successful requested stops.

## Shared GDB / AYXG handoff

The `GdbAyxg` target sketches a single interface, not a GDB driver or an L1
implementation. The frontend provides typed stop observations and a receipt
for the command that produced the next stop. A target binding interprets the
same probes over an unchanged AYXG model. Missing observations add no
constraint. Keep session and execution epoch provenance; rewind, restore and
debugger mutations do not extend the same native trace. Branch counts are
optional, so a normal GDB stop needs no invented counter.

- **Director:** request/stop protocol and read-only inspections. A stop event
  in the modeled protocol must be supported by an AYXG trace.
- **Rideau:** the concrete arrow is that trace; a lift from a specific full
  state is stronger than compatibility with a partial capture. At shared cuts,
  compose through both the same capture and the same full model state.
- **Soteria:** use the boundary decoder to turn candidate native traces into
  return plus state-effect outcomes. The local contract is a separate relation;
  its coverage is a proof obligation.
- **S2E:** project globally feasible outcomes from the compatible starts. A
  Soteria-admitted outcome alone neither proves global feasibility nor discharges
  RC-LC's downstream dependency restriction.

## Cross-tool coordinates

`bazel build //experiments/handoff:ToolCoordinates` checks the schema sketch.
The existing GDB collector and handoff types are unchanged.

- A backend-indexed stop receipt keeps its GDB session/epoch/sequence and its
  own coordinate. rr's last completed event, TID and per-thread ticks are not
  a generic global timestamp. RewindVM's restored-from step is not the
  position of a later probe hit. A live stop token, a recording restart point
  and a saved receipt are distinct types.
- A load map connects a runtime PC to a site scoped to one ELF image. DWARF
  DIEs and inline context are scoped to a separate debug bundle. A probe
  binding links that native site and its expression to a cut or edge in a
  pinned AYXG model. This link can be addressed separately from either side.
- A contract has its own address over the declared domain, observations
  (including any promised effects), and outcomes. New models need new
  conformance evidence; they need not change an unchanged contract.
- A resume-to-probe request and a two-sided overlap request name the
  intended interaction. The requested suffix-only or prefix-preserving
  claim is not a result or a proof of reproducibility.

No CID codec/validator, debugger transport, probe translation, replay
driver, live bridge, or proof checker is implemented here. The examples
use dummy CID values and check kinds, backend boundaries, and provenance.
