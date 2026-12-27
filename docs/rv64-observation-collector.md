# Comparing annotated execution with native execution

Start with [NativeComparison.lean](../experiments/handoff/NativeComparison.lean).
The unit of comparison is one request from Load to the first selected Step.
The instruction is unrestricted. The model and native system each supply a
faithful symbolic view into the same requested context. Each view already
defines the slot mapping and order. The application must justify the views
on the admitted states. A noisy reading can differ from its intended value.

## One invocation

1. Supply the annotated Mupu problem, its handoff and the Load inputs.
   The executor returns a `RunAt` witness. `firstExit_iff` ties the projected
   state, ordered effects and termination to the Equanimity monitor's returns.
2. Obtain an independent native receipt in the requested context, along with
   effects and termination. Keep the original attempt. `collect_lookup` proves
   that assembly copies each received slot, even when the channel was wrong.
3. Call `compareRun`. In the scalar checks, changing PC from 4096 to 4100,
   reversing effects or dropping a termination each gives `some false`.
   An absent required PC gives `none`. A match gives `some true`. Both
   Boolean outcomes can be mistaken.

## Repeated trials

`connect` takes a version schedule, executor, native boundary, native recorder,
discovery relation and probability laws. Its VTDO process checks semantic
coverage and all projected first exits against the native boundary. The
observed verdict compares one prediction with one receipt. Repeating the
same case can give different verdicts. `compareRun_eq` relates the two call
paths. The caller keeps individual receipts and rejection reasons.

`stabilize` applies the finite false-pass sum and suffix results. The user of
the process supplies the measure transfer, false-pass bound, retention,
discovery and repair proofs. Agreement on a run alone establishes none of them.

## Checking the sketch

Use a remote Lean environment with the full dependency closure. The source
header records the revisions used for Mupu, VTDO, [the RV64 request](https://github.com/heartpunk/ufda/pull/26)
and [the handoff](https://github.com/heartpunk/ufda/pull/27). With those modules
on the Lean import path, run
`lean -DwarningAsError=true experiments/handoff/NativeComparison.lean`.
The file contains executable checks with synthetic scalar receipts and
axiom reports. The PR does not vendor dependencies or supply a live executor.
