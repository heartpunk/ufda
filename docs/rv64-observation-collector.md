# Collecting RV64 observations across Load and Step

**Give two implementations the same guest workload and ask whether they
agree at the boundary the caller cares about.** For example, run a Linux
image under Sail and TinyEMU. Compare guest-visible interactions through
a selected workload result. When interactions differ, return
the two observations and the executions that produced them. Ask a finer
question about the same interval, down to an individual guest attempt when
useful. The caller can also ask whether an entire region can be replaced
while preserving the outer result.

**Start with RV64.** The shared request in #26 and the direct generated
Sail semantics give us both a common vocabulary and a way to vary symbolic
inputs to the reference step. Compiled Sail and TinyEMU give us different
ways to execute the workload. Use the same collection procedure with x86
by supplying its views and monitors. QEMU contributes a particularly useful
technique for binding a dispatch to its activation and checking reads
against separately acquired memory.[^request][^direct][^targets][^dispatch][^fixture]

The workload chooses the image, inputs, observation points and duration.
The request chooses what must be preserved. A system may compute the
answer by a different algorithm, traverse different internal states and
perform a different number of host operations. Keep one sample per selected
hart, invocation and phase throughout.

## The supplied view defines the intended reading

For a common request G, take the supplied `Fsoa.SymbolicView H G` for
each system. It **is** the mapping. For every `i : Var G s` the view gives
`view i : Expr H s`. At host state `h` the intended reading is
`Subst.eval view h : Env G`. AYXG's `Subst.eval_lookup` gives[^view][^subst]

```lean
Env.lookup (Subst.eval view h) i = Eval.eval h (view i)
```

Thus the two systems can store their state in completely different orders.
VTDO's `symbolicObserverScope` already evaluates their respective views into
the same `Env G`. Use it directly. For two environments, equality at every
requested variable suffices by `SymbolicView.env_ext`. No field permutation,
second correspondence table or independent reading choice is available to
the collector.[^symbolic][^ext]

**Require faithful symbolic views. Allow noisy observations.** For every
admitted state at the selected cut, each system's view must express the
intended reading. The lookup equation guarantees evaluation of the supplied
expression. Establishing that it expresses the intended quantity belongs
to the derivation of the view. The requirement that the comparison preserve
the stakeholder's verdict is discussed below.

The channel can deliver a different value. Keep the value it delivered.
A usable sample may produce a false pass or a false failure. Acceptance
requires a record interpretable for this request, with the requested
coverage and provenance. It never requires knowing the true answer.
Preserve repeated readings individually, including disagreements, so the
channel itself can be investigated.[^verdict][^noise]

## What does the observation determine?

Fix the outer requirement first. For a particular request it might be the
ordered device interactions, completion status and output of a guest
workload. For another it might be every architectural attempt and its
effects. Keep the stronger internal comparisons available for investigation.
A difference there can explain an outer difference, or show that a proposed
intermediate agreement was unnecessarily strong.

Use the two existing VTDO constructions at the same chosen boundary.

- For particular executions, `symbolicObserverScope` projects the left
  and right states through their own views. Compare the resulting readings
  together with the events and outcomes the request promises.[^symbolic]
- For possible behaviors, pass each system's relation between the chosen
  cuts and its view to `symbolicStage`. By AYXG's `StageView.observed_iff`,
  a pair of readings is in the observed relation exactly when a concrete
  related pair projects to it. Compare both inclusions for compatibility.
  `Compatible.transport` then moves properties of that observed relation
  between systems. Use the relation for the whole selected region when
  comparing regions. Include promised effects and progress in the claim
  wherever endpoints alone would lose them.[^relation][^boundary]

At a fixed admitted case, ask whether **two executions or predictions
indistinguishable to the comparison can have different required verdicts**.
If so, retain that pair as a counterexample and use it to find the lost
distinction. Otherwise the verdict factors through the readings on their
realized image. To use equality as the decision procedure, establish that
the factor actually is equality. VTDO's `ObservationAdequacy` states the
iff for every raw pair at every admitted case. A result restricted to
reachable pairs must state that scope explicitly.[^adequacy][^accepted]

For a request-indexed claim, use `VTDO.ofStage` with the entry relation
and the classifier of the selected endpoints. Pass the very same
`Subst.eval view` as its explicit `read` argument. Supply the relation to the
first exit as the stage relation. Keep each concrete entry for coverage.
`VTDO.bad` includes missing entries and stalled representatives as well
as unequal sets of outcomes. Use `bad_subset_open` to focus property
search on the remaining requests once coverage and agreement outside that
set are established. Collected observations give concrete cases to examine.
The coverage and agreement arguments justify excluding a region from
search.[^boundary][^search]

Seek pairs that agree at a proposed cut, vary a later input and compare
the required outcomes. For fixed external choices, a single distinguishing
continuation refutes interchangeability at that cut. For a set-valued
requirement, test membership or inclusion as specified.
For arbitrary checkpoint substitution the same view must determine the
required future behavior for **every** admitted continuation. A particular
replacement can instead be justified on the pairs it actually constructs.
Preserve the outer requirement while revising where to cut or what to
retain. A revision changes contract identity when the declared
interface, domain, view or outcomes change.[^coordinates]

## Collect a workload and investigate a difference

1. **Run both sides.** Give each Load its implementation-specific encoding
   of the same guest inputs. Check the effective guest mappings and initial
   conditions. Follow each execution from its own Load exit through the
   real history to its first Step. Then follow successive invocations until
   the requested outcome or cap. Save the entry binding once per invocation.
   Emit each requested sample as it occurs, including repeated visits to the
   same site. A host batch may contain many such visits.[^mupu][^monitorType]
2. **Read the selected cuts.** Evaluate the supplied views on model states.
   Retain the actual channel outputs and stop evidence separately, with
   events ordered within each execution. Decode
   model paths with #27's `Gdb.Target.decode`. On a legal trace,
   `decode_iff` connects the returned packet to the first matched exit
   and the actual history. `dispatch` shows why a return to the very same
   state after a real edge can count when an empty path cannot.[^decode]
3. **Align by the requested interactions.** For example, suppose both
   executions deliver the same console prefix and accept the same next
   input. The Sail channel reports byte 65 and TinyEMU’s reports 66.
   Return the common prefix, first differing event and supporting intervals.
   Investigate channel noise and execution differences before assigning
   a cause. If one execution ends, report its stop. For a gap, report
   the verified prefix and leave the gap unresolved. Never skip an event
   to realign the traces. Different dispatch counts are immaterial here.
4. **Ask a finer question.** Between the last common interaction and the
   differing output, inspect the selected hart at corresponding trap and
   return boundaries. Compare the scalar view, then the translation view
   and the physical bytes feeding the output where needed. For example,
   equal scalar readings with different output buffers suggest testing
   whether retaining the relevant RAM range separates these cases.
   Re-evaluate views on retained states, or acquire the needed observations
   by replay. Keep the original comparison intact. A finer difference is
   a lead for investigation, and its causal role can be tested by varying
   the relevant input.
5. **Try a different boundary.** If a fast implementation can cover the
   whole interval, compare its continuation with the original from-scratch
   result on the same inputs. For a changed future input B, compare fresh
   A, fresh B, replay A with A, and continuation from A with B. Choose A
   and B with distinguishable required results. The last run should agree
   with fresh B.
   For Linux boot, align by milestone and visit number, for example
   OpenSBI handoff, kernel initialization and userspace readiness. Alternate
   which of two independent boots restores at a milestone so the other
   supplies an uninterrupted control across that interval. A branch of one
   recording retains its lineage. Use `ResumeToProbe` and `OverlapRequest`
   with backend-specific coordinates and bindings. Specify whether the question concerns
   a local suffix or also the inherited prefix.[^overlap]

This example uses illustrative bytes. The same procedure applies when the
two systems agree at the outer boundary and disagree at some intermediate
cut. That pair is evidence for investigating a coarser comparison or a
shortcut. Keep the original workload and its checks available to assess
each candidate.

### Stakeholder review and reflective equilibrium

Start with the people who depend on the result. Ask each what they believe
the system promises, whose actions can affect that promise and what would
convince them it was broken. The hypergame question here is whether they
are reasoning about the same interaction at all. Seek cases that distinguish
their interpretations before turning a candidate goal into a VTDO requirement.
The participants can agree on what distinguishes the positions while still
disagreeing about which promise to adopt.

Put the proposed compatibility claim beside the cases that led people to
choose it, including cases where the comparison challenges their judgment.
For the console example, ask what else the workload promises. If the two
systems print identical output but only one persists the requested write,
someone relying on durability has a concrete reason to include that effect.
If both satisfy the workload and differ only in internal dispatch order,
someone proposing exact dispatch agreement can explain who relies on it
or release that constraint.

Turn the competing readings into a property search. For a success message,
interrupt at different points around acknowledgement, restart and read the
data back. Keep the console trace, acknowledgement, restart conditions and
readback together. Compare the same executions under both promises. A case
where console agreement holds and durability fails explains exactly what
the stronger promise buys. Prove the property where possible and use such
cases to guide further testing where it remains open.

The people responsible for the workload can revise the general requirement,
their judgment about a case, or the proposed observation boundary. Keep all
three open to challenge. Investigate channel errors and the actual execution before
changing the specification on the strength of a discrepancy.
Preserve each decision with its motivating examples and rerun the
old cases under the revised claim. Record which former verdicts change and
why. Reuse or repair the corresponding tests and proofs against the new
claim. VTDO supplies evidence for this review. Stakeholders decide which
commitments to retain.

## Specify each comparison before running it

1. Use #27's `ContractSpec` to identify the interface, allowed inputs, view
   and outcomes. Keep the model version and any conformance evidence separate.
   Bind image bytes and mappings, reset state, ISA/profile, hart, platform,
   device and interrupt history, code/cache history and replay conditions.
   Keep collector configuration with the attempt. Fix the initial choices
   and subsequent inputs needed to reproduce a particular execution. If they
   still admit multiple outcomes, retain the set of feasible outcomes and
   distinguish a witnessed member from equality of sets.[^coordinates][^boundary]
2. For a bounded request use `CappedCase`. Declare attempted or retired
   instruction counting, the cap and how architectural events increment the
   count. For the Sail attempt window, count each entered guest attempt once,
   including a trapping attempt. Show that the selected calls correspond to
   those events. A host loop count, timeout or requested quantum cannot
   supply that evidence. Preserve event order, final state, count and
   `StopReason`. A cap stop needs exactly the cap, a real outcome may occur
   earlier. A watchdog expiry alone establishes neither divergence nor a
   guest outcome.[^window]
3. For a scalar request use #26's `scalar` unchanged. Store the context
   revision, slot and name together. Positions 0–31 are guest pc and x1–x31
   (64 bits), 32 is effective XLEN in bits (8), 33 privilege (2, U/S/M =
   0/1/3), 34–37 raw mepc, mcause, mtvec, mstatus (64 each). Keep x0 as an
   independent diagnostic. `withZero` prepends a derived constant and shifts
   every index. Keep translation, virtualization and floatD as distinct
   requests. Declare any CSR interpretation before comparison.[^request]
4. For RAM request guest physical ranges in advance. Check both coverage
   maps over **every** required byte before comparing bytes. Keep sparse
   evidence for `ram.covered` and `ram.bytes`, ignore unspecified values and
   record MMIO as events. Compare finite requested positions explicitly.
   Neither arbitrary array filler nor a comparison on just the intersection
   is valid. Preserve dependencies on omitted state when evaluating whether
   this view suffices for the next operation.[^ram]

## Bind the observation to its execution

For each stop tie `NativeSite`, `LocatedSite`, `DwarfContext` and `ProbeSpec`
to the exact ELF segment, relocation, debug bundle, inline stack and expression.
Host instruction before/after and invocation entry/exit are separate.
Validate the receipt's data reference and stop key through `CapturedStop`.
Retain the actual command with `Gdb.Resume` in one inferior and epoch with
increasing sequence. Reject stale tokens. A restore or debugger mutation
breaks continuity. Leave absent branch counts absent. Director inspection
and controller edits are distinct from a machine run.[^coordinates][^resume][^director]

## From a supplied view to a verdict

For each debugger-backed slot keep the raw expression, type, width, evaluation
context, normalization and originating stop. Decode only passive reads with
known representation. For example, the Sail fixture reads `zPC.bits`,
`zx1.bits` and `zxlen`. The supplied view must express the conversion from
XLEN encoding to bit count. Without that derivation XLEN is unresolved.
Record unavailable here, unsupported feature,
evaluation failure and unattempted separately. Keep conflicting candidates
for investigation. Never select one because it matches the prediction.

Build `Sample Context scalar` for this invocation and phase with optional
slot values. Require the context to identify the binding and receipt.
`Binding.fits` requires exact agreement on supplied slots. Use it to ask
whether a trace explains those readings exactly. A noisy sample may exclude
the actual trace under that test. Keep the sample even if no such explanation
is found. Likewise, a witness to exact agreement need not be the execution
that generated the sample.[^resume][^assembly]

For a bounded window, assemble the ordered events, counted instructions,
final requested state and stop into the existing `Observation`. Keep its
constituent samples addressable. Use the received state for the record
and the evaluated model state for the prediction.
For `scalar`, decide equality by all requested typed lookups, justified by
extensionality. Keep debugger addresses and evidence IDs for audit only.
The executable comparator needs `DecidableEq` for its actual observation
type. A sparse byte request supports comparison on its declared positions,
without asserting equality of total array environments.[^window][^verdict]

| Actual attempt | VTDO input | Result |
| --- | --- | --- |
| Never run | `none` | No verdict |
| Unsupported, collector failure, incomplete or undecodable | `some (.error reason)` using the corresponding `CaptureFailure` | Preserve diagnostic, no verdict |
| Admitted and usable, including a requested guest fault | `some (.ok record)` | Compare with the current projected prediction. Keep true or false and the first differing event or field. |

Use `compareCapture` and `compatibilityVerdict` at the recorded run, time
and admitted case. Recompute from the actual returned record and pinned
prediction. Never substitute `Pipeline.recorded` or a later model. If the
prediction cannot be produced, retain the observation and report the
missing comparison separately. Do not turn this into a failed capture.
A rejected attempt must remain visible even though the verdict forgets its
reason.[^verdict]

## Derive views and monitors from existing extraction work

1. **Debugger.** Use WRUH's linked GDB object and debug identities and the
   authenticated graph root. Feed the rendered conditions and reads plus
   scope into `QemuGdbDirect.inputs`. Its wiring adds parser and
   evaluator return transitions to the native graph and binds the entry
   through UTEM. At the synthetic return, `result` exposes a Boolean or
   address, count and memory. Execute with the actual frame, lexical scope,
   convenience variables, target state and initialized ABI memory. Extract
   and decode the requested slice. A model of GDB still needs a justified
   translation of target reads into expressions over the simulator state.
   A captured integer cannot stand in for that expression.[^closure][^wire][^actions]
2. **Readback.** Reopen each CAR and check graph and block identity, expression
   text, result shape and capture linkage as in `check.py`. There is a source
   discrepancy here. The README describes different debugger builds, while
   the launcher copies the pinned executable and the checker rejects unequal
   hashes. Require the actual receipt for each run. Even matching hashes
   leave execution and semantic equivalence open.[^check][^readme][^launch]
   Reopen target memory independently as in the x86 fixture. Repeat with a
   relocated base and perturb one guest coordinate at a time. Reject missing
   bytes, accidental constants and mismatched frames.[^fixture][^qemu]
3. **Simulator.** Select the corresponding cut or edge on the independently
   extracted, pinned AYXG simulator model. Only now can `ProbeBinding` name
   the model site. Preserve source, labels, guards and simultaneous updates.
   Keep WRUH's provider laws explicit. Annotation removal must leave the
   transitions unchanged.[^coordinates][^ayxg][^wruh][^glossary]
4. **Projection.** When deriving a view, expose each derived expression
   of the same sort through `Readings H G`. Use `assemble` unchanged.
   Missing expressions return none. `assembled` preserves supplied expressions
   and `complete` reconstructs a view. Check the derivation upstream with
   distinct x1 and x2 values against independent guest evidence. The
   collector uses the resulting view directly. Use `symbolicStage` for
   the observed relation. A scalar projection alone omits window events
   and stop classification.[^assembly][^view][^stage][^symbolic]
5. **Invocation.** Derive Equanimity's observation and FSOA's monitor from
   the same terms. Capture the frame once in K at entry. Evaluate
   `matchedExit` on current H paired with saved K, independently of the
   expected result. On the first matching exit use `readPacket` for input
   and entry-relative output. Change the current frame after entry to catch
   an erroneous comparison of the current register with itself.[^monitorType]
   Use #27's `Explained` to require a legal trace from a compatible start
   fitting the finish. Decode return and effects on that path. Local Soteria
   admission does not establish S2E feasibility. Joining requires the same
   capture and full state at a shared cut, or a witnessed intervening path.
   A visible self-loop can make progress.[^join][^rideau][^soteria][^s2e]
6. **Bootstrap.** MUPU consumes proposed monitors over a particular extraction.
   `Problem.load` starts at the initializer valuation. `Loaded` witnesses an
   exit only. `firstStep` requires the actual history from that finish to
   the linked entry before termination or contract exit. `Problem.step`
   then checks the invocation and its read. A sample supplies neither this
   path nor the representation, progress and feasibility proofs. Recovering
   a guest interface for a second WRUH extraction still requires the fixed
   FSOA correspondence, feasible entry, behavior and source origin.[^mupu][^solution][^boot][^built]

## What would justify a stronger claim?

Use generated Sail `RV64.exact` for the sequential `try_step` relation at
the same step number, exitWait, full starting machine, label and endpoint.
A scalar sample cannot initialize that machine. Supply independently grounded
initialization and environment choices or retain compatible starts. Comparing
compiled Sail with generated Sail tests two routes with shared ancestry.
It cannot decide all ISA questions. Use a pinned ISA specification for a
specific architectural requirement, a named emulator for that implementation,
and hardware only for matched platform executions with independently justified
observation. Report incompatible profiles and permitted alternatives.[^direct]

VTDO's A04 quantifies over every model and case in the process. The
accepted-attempt theorem below concerns a particular returned record.
Use the latter when its calibration premises hold. The suffix theorem
also applies to processes with persistent observation noise.[^a04][^accepted][^suffix]

Keep four questions separate.

- **Observed agreement** compares the prediction with the returned record.
- **Semantic correctness** is the independently stated `required` relation.
  `ObservationAdequacy` requires projected equality iff that relation for
  every admitted case and pair of raw results. Equal registers can hide a
  different trap or a stalled entry. `Boundary.Covered` demands an exit
  from every admitted concrete entry, even when two entries look alike.[^adequacy][^boundary]
- **Calibration** can justify a particular verdict. If the returned record
  equals the view of the instrumented execution and instrumentation leaves
  the native reading unchanged, adequacy gives both directions of
  `compatibilityVerdict_accepted_iff`. These are hypotheses of that theorem.
  Neither is an admission check on samples.[^accepted]
- **Availability** concerns whether the process can actually obtain usable
  observations when needed. Keep rejected attempts and missed cases visible
  alongside usable samples. A process that always abstains never passes a
  wrong model and still cannot deliver a needed positive verdict.[^suffix]

### Use the noisy channel directly

For each admitted case x and time n, the event to control is that the
actual verdict is `some true` while the current model is wrong on x.
VTDO #1's `eventual_positive_soundness_of_finite_false_pass_sum` takes
a probability measure on runs, transfer of almost-everywhere statements
to the process and a finite sum over n of those event probabilities for
each x. First Borel–Cantelli gives eventual positive soundness without
independence across times. This permits continuing read errors and false
negatives. It does not imply that all later samples are accurate.[^noise]

For example, an independently justified false-pass bound of `2^(-(n+1))`
at time n would suffice. The design must account for the actual sampling,
selection and decision procedure when justifying such a bound. A fixed
per-read error estimate alone does not establish it. Keep each return
as its own observation and record which verdict actually drove the process.
Never discard outcomes by consulting the prediction or silently substitute
a vote for the recorded sample.

Feed eventual positive soundness into
`case_eventually_always_correct_of_suffix` alongside monotonic retention,
discovery on every persistently wrong pass-free suffix and repair yielding
a strictly later pass after a discovery preceded by uninterrupted error
and no pass since the suffix start. False negatives matter for repair.
Eventual calibration on successful attempts is another sufficient route
to positive soundness. The false-pass argument needs no such cutoff for
readback fidelity.[^suffix][^accepted][^noise]

## Implementation and check order

1. Start from a caller-supplied workload, contract, monitors and views.
   Run Load and the selected Step family through the requested outcome.
   Vary the image, horizon and input history independently. Check repeated
   calls, self-loops, traps, waits and early termination.
2. Round-trip the **received** samples through storage. Inject well-formed
   wrong values and check that they survive readback. Exercise both a false
   pass and a false failure. Separately test a stale epoch, undecodable
   record and missing required range, which yield no verdict. Repeat on
   fresh and replayed runs.
3. Compare two systems at the chosen outer boundary. Test one calibrated
   observation against both a correct prediction and a deliberately wrong
   one. Require the actual comparator to distinguish them. Include a pair
   that agrees on scalar state and differs in a promised effect. Test that
   the review can trace each result back to the original evidence.
4. Vary the internal boundaries and implementation while keeping the
   workload fixed. Replay the distinguishing cases, test changed future
   inputs against fresh executions and bring counterexamples back to
   stakeholders. Track the cost of obtaining each usable observation and
   report attempted, rejected, usable and unattempted counts alongside
   the individual results.

## Worked examples and regression inputs

Use the following captures to exercise the general procedure. The addresses,
field subsets, launch arguments and invocation counts belong to their examples.
The research revisions identify source and artifacts in the sibling checkouts.
Some artifacts require local access.

### Sail call and return

To reproduce the Sail example, use the firmware ELF, RV64D configuration,
layout, debugger, role selections and model graph named by the fixture.
Check their digests. Resolve the call and its immediate return site
against the source token, line table, image and disassembly, then relocate
through the live map. The old model target stays attached to its own graph.[^inputs][^launch][^sites]

| Cut in the pinned Sail image | What to retain and test |
| --- | --- |
| `init_model` at `0x27bfe` → `0x27c03` | After preinit, bind the model from RSI, thread, stack and frame. The Load input is the image and initialization arguments. Pre-Load register values are diagnostics. Match the return first, then classify Continue (fixture EAX = 2), failure, DTS success, exception or absent return. Independently check reset PC and loaded bytes before asserting success. |
| Intervening execution | Preserve callback installation, entry into `run_model` and pre-step actions. A loop stop before the call supplies no Step. Keep the actual history even if the sampled fields agree. |
| `try_step` at `0x2b820` → `0x2b825` | Bind RDI and the new invocation after pre-callbacks. Match the same model, thread, saved RSP and RBP. Separate retirement, trap, exception and wait using the return and effects. Keep post-callbacks, ticks, counters and loop checks outside this pair. |

These offsets and scopes are specific to the selected roles.[^roles]
The script records expression, value and byte size, checks the frame and
Load return, and saves the sequence in `capture.json`. Its four projection
actions share expression identities across repeated calls. Read values from
the ordered records, never the deduplicated projection inputs. For a new run,
save the entry binding, stop receipts, Load arguments and classified Step
outcomes as each becomes available. Preserve partial evidence on failure.[^monitor]

**Worked noisy readback (illustrative values).** In the eight-record
Sail fixture, records 4 and 5 (zero-based) belong to the second Step.
At record 5 follow `values.x1.expression` to `$bound_model->zx1.bits`.
Suppose the faithful view at this exit gives 17 at scalar slot 1 and a
noisy read returns 19. Store 19. Assume all other requested values agree,
instrumentation is noninterfering, and the required behavior in this
example is exact scalar equality.

| Prediction at x1 | Received x1 | Actual verdict | Semantic result |
| --- | --- | --- | --- |
| 17 | 19 | False | Correct prediction, false failure |
| 19 | 19 | True | Incorrect prediction, false pass |

Both rows use the same usable observation. An independent control supplies
17 in this test. In ordinary collection that value may be unknown. If
mstatus is absent from a request requiring all 38 slots, preserve the
partial sample and report an incomplete record for the full comparison.

### QEMU dispatch and readback

The QEMU ELF Load and BIOS Step examples exercise different parts of the
procedure. Take the frame match from the TCI dispatch, vary the saved frame
while holding the site fixed, and test the RAX, RSP and CS readback by
changing each value independently. For a continuous run, follow the actual
reset and vCPU history from the Load exit to dispatch as in the combined
problem. Its snapshot reader constructs the proposition to check. Use each
new workload's own activation, exits and requested view.[^dispatch][^rom][^fixture][^qemu][^combined]

### Extending to the six annotated targets

Read `annotations/<target>/source/<stem>.source.jsonld` and
`annotations/<target>/dwarf/<stem>.dwarf.jsonld` using the inventory and
launch inputs in the stage ledger.[^inventory] Verify the full source digest,
selected byte and text ranges, exact predecessor bytes, debug ELF, mapped
segment bytes and receipt witness. Require the expression's linking annotation
to identify the DWARF ID and relevant native targets. Keep alternative
expressions and misses. An unchanged ID alone cannot validate a predecessor.

Use the 28 historical receipts to reproduce their original quote selections.
Rebind and replay against the revised source before citing a current match.
For example, SimRV's `hart-fast-batch` source selects bytes [51219, 53627), while the DWARF
record quotes the signature and names segment 3 offsets 3326976 and 3403533.
Those are candidate sites pending rebinding and replay. A signed receipt
does not demonstrate a hit.[^history][^src][^dwarf]

| Target | How to interpret its stems once validated |
| --- | --- |
| SimRV | Follow load, distinguish machine-fast-batch from hart-fast-batch and the prepare/execute/finalize fallback from hart-step. An early machine return may skip the hart. Exclude later UART service from the hart cut. |
| ttsim | Separate both load writes, reset and step. Locate the selected hart within the cumulative scheduler budget. |
| TinyEMU | Keep machine and hart load/step separate. Track both XLEN dispatch loops, indirect tail transfer and clock input on the patched build. |
| Simmerv | Check load success separately, then machine-step and hart-step block and exceptional exits. |
| Spike | Follow machine-load and HTIF load through reset. Retain inline context and all return candidates for machine-step and hart step. |
| RVVM | Follow machine-load, payload-load, board ticks, hart-loop and hart-step with thread ordering. Do not assemble an atomic state across different times. |

Use each target's own launch recipe. Establish equivalent loaded guest bytes,
platform and cuts before comparing raw images with wrapped ELFs. Where only
a batch boundary is visible, report exactly that scope and mark requested
interior observations unavailable.[^targets]

## Source locations

[^request]: `ufda` at `14e3a28b7554050167029ef9ccf0b86844bf0609`, `experiments/handoff/RV64Observations.lean`, lines 16–49.

[^monitor]: `ufda` at `ee40580203bdae1df266b5b68849473de782ae5e`, `experiments/sail/monitor.gdb`, lines 16–86.

[^direct]: `ufda` at `ee40580203bdae1df266b5b68849473de782ae5e`, `experiments/sail-voogd/RV64.lean`, lines 11–39.

[^dispatch]: `equanimity` at `812ae3afe661da7cb3ad1ae38604c78aa6c1d1f7`, `tools/qemu-gdb-monitor/step.gdb.in`, lines 34–67.

[^fixture]: `ufda` at `ee40580203bdae1df266b5b68849473de782ae5e`, `experiments/QemuFsoaFixture.lean`, lines 57–124.

[^qemu]: `ufda` at `ee40580203bdae1df266b5b68849473de782ae5e`, `experiments/QemuFsoaProblem.md`, lines 1–78.

[^combined]: `ufda` at `ee40580203bdae1df266b5b68849473de782ae5e`, `experiments/qemu_mupu/QemuMupuProblem.lean`, lines 1407–1465.

[^rom]: `equanimity` at `812ae3afe661da7cb3ad1ae38604c78aa6c1d1f7`, `tools/qemu-gdb-monitor/README.md`, lines 1–15.

[^view]: `fsoa` at `42f3aa6e5a02f87a4590fe70093515fcfdffe73b`, `Fsoa/SymbolicRelation.lean`, lines 13–23.

[^subst]: `ayxg` at `cfe130600c848cfac40b020201b3f1aa69f6ce9f`, `Ayxg/QfAbv/Subst.lean`, lines 12–37.

[^symbolic]: `vtdo` at `f056616c80af080df5d4fd411666743f303a5422`, `VTDO.lean`, lines 13–29.

[^ext]: `fsoa` at `42f3aa6e5a02f87a4590fe70093515fcfdffe73b`, `Fsoa/SymbolicRelation.lean`, lines 55–64.

[^coordinates]: `ufda` at `aceb80dc0b16f3ebc4878c5e09f393f546f8fdd1`, `experiments/handoff/ToolCoordinates.lean`, lines 59–137.

[^boundary]: `vtdo` at `f056616c80af080df5d4fd411666743f303a5422`, `VTDO.lean`, lines 122–157.

[^window]: `vtdo` at `f056616c80af080df5d4fd411666743f303a5422`, `Convergence/ObserverSketch.lean`, lines 13–79.

[^ram]: `ufda` at `14e3a28b7554050167029ef9ccf0b86844bf0609`, `experiments/handoff/RV64Observations.md`, lines 9–17.

[^inputs]: `ufda` at `ee40580203bdae1df266b5b68849473de782ae5e`, `experiments/sail_inputs.bzl`, lines 3–19.

[^launch]: `ufda` at `ee40580203bdae1df266b5b68849473de782ae5e`, `experiments/sail/capture`, lines 1–19.

[^sites]: `ufda` at `ee40580203bdae1df266b5b68849473de782ae5e`, `experiments/sail/sites.py`, lines 17–52.

[^resume]: `ufda` at `aceb80dc0b16f3ebc4878c5e09f393f546f8fdd1`, `experiments/handoff/GdbAyxg.lean`, lines 19–71.

[^director]: `ufda` at `aceb80dc0b16f3ebc4878c5e09f393f546f8fdd1`, `experiments/handoff/DhyveDirector.lean`, lines 76–122.

[^inventory]: `ufda` at `f3f85210722e4d73aaad1032ee6ae33965ca2d08`, `experiments/RV64-annotations.md`, lines 1–16, 125–180.

[^history]: `ufda` at `f3f85210722e4d73aaad1032ee6ae33965ca2d08`, `experiments/RV64-annotations.md`, lines 12–50, 62–116.

[^src]: `ufda` at `f3f85210722e4d73aaad1032ee6ae33965ca2d08`, `annotations/simrv/source/hart-fast-batch.source.jsonld`, lines 1–36.

[^dwarf]: `ufda` at `f3f85210722e4d73aaad1032ee6ae33965ca2d08`, `annotations/simrv/dwarf/hart-fast-batch.dwarf.jsonld`, lines 1–38.

[^targets]: `ufda` at `14e3a28b7554050167029ef9ccf0b86844bf0609`, `experiments/handoff/RV64Observations.md`, lines 19–42.

[^assembly]: `ufda` at `14e3a28b7554050167029ef9ccf0b86844bf0609`, `experiments/handoff/RV64Observations.lean`, lines 51–120.

[^verdict]: `vtdo` at `f056616c80af080df5d4fd411666743f303a5422`, `VTDO.lean`, lines 33–76.

[^closure]: `wruh` at `19ef999c235096bad2e3de8ae786f5f6a8d7e102`, `gdb_deps/README.md`, lines 1–24.

[^wire]: `ufda` at `ee40580203bdae1df266b5b68849473de782ae5e`, `experiments/GdbDirectProjection.lean`, lines 61–149.

[^actions]: `ufda` at `ee40580203bdae1df266b5b68849473de782ae5e`, `experiments/GdbDirectProjection.lean`, lines 269–331.

[^check]: `ufda` at `ee40580203bdae1df266b5b68849473de782ae5e`, `experiments/sail/check.py`, lines 33–80.

[^readme]: `ufda` at `ee40580203bdae1df266b5b68849473de782ae5e`, `experiments/README.md`, lines 27–44.

[^ayxg]: `ayxg` at `cfe130600c848cfac40b020201b3f1aa69f6ce9f`, `Ayxg/LTS/QfAbv/SymbolicTransitionSystem.lean`, lines 23–38.

[^wruh]: `wruh` at `19ef999c235096bad2e3de8ae786f5f6a8d7e102`, `Wruh/FreshExtraction.lean`, lines 19–35, 200–216.

[^glossary]: `ufda` at `f3f85210722e4d73aaad1032ee6ae33965ca2d08`, `docs/glossary.html`, lines 53–60.

[^stage]: `ayxg` at `cfe130600c848cfac40b020201b3f1aa69f6ce9f`, `Ayxg/Compatibility.lean`, lines 32–41, 69–72.

[^monitorType]: `fsoa` at `42f3aa6e5a02f87a4590fe70093515fcfdffe73b`, `Fsoa/Compiler.lean`, lines 69–91.

[^join]: `ufda` at `aceb80dc0b16f3ebc4878c5e09f393f546f8fdd1`, `experiments/handoff/GdbAyxg.lean`, lines 64–73, 119–170.

[^rideau]: `ufda` at `aceb80dc0b16f3ebc4878c5e09f393f546f8fdd1`, `experiments/handoff/RideauAyxg.lean`, lines 81–113, 167–191.

[^soteria]: `ufda` at `aceb80dc0b16f3ebc4878c5e09f393f546f8fdd1`, `experiments/handoff/SoteriaBoundary.lean`, lines 29–75.

[^s2e]: `ufda` at `aceb80dc0b16f3ebc4878c5e09f393f546f8fdd1`, `experiments/handoff/S2eConsistency.lean`, lines 32–54, 151–173.

[^mupu]: `mupu` at `7be23d3ce33d8b6cf9ba10ba59914f16fd38c7b5`, `Problem.lean`, lines 20–41, 254–320.

[^solution]: `mupu` at `7be23d3ce33d8b6cf9ba10ba59914f16fd38c7b5`, `Problem.lean`, lines 331–362.

[^boot]: `mupu` at `7be23d3ce33d8b6cf9ba10ba59914f16fd38c7b5`, `BOOTSTRAP.md`, lines 1–35.

[^built]: `fsoa` at `42f3aa6e5a02f87a4590fe70093515fcfdffe73b`, `Fsoa/Compiler.lean`, lines 586–600.

[^adequacy]: `vtdo` at `f056616c80af080df5d4fd411666743f303a5422`, `Convergence/ObserverSketch.lean`, lines 133–151.

[^accepted]: `vtdo` at `f056616c80af080df5d4fd411666743f303a5422`, `VTDO.lean`, lines 78–119.

[^suffix]: `vtdo` at `f056616c80af080df5d4fd411666743f303a5422`, `Convergence/Spine.lean`, lines 155–200.

[^roles]: UFDA research input `roles.json`, SHA-256 `985edad68e7b9d7c6e90c3561bb7683e94dfc742975d9aad34af18a64eaa8bc2`, `target = sail`, Load and Step `scope`, `entry[0]` and `exit[0]`. See `ufda` at `ee40580203bdae1df266b5b68849473de782ae5e`, `experiments/sail_inputs.bzl`, lines 8–15.

[^relation]: `ayxg` at `cfe130600c848cfac40b020201b3f1aa69f6ce9f`, `Ayxg/Compatibility.lean`, lines 43–44, 69–99.

[^decode]: `ufda` at `aceb80dc0b16f3ebc4878c5e09f393f546f8fdd1`, `experiments/handoff/GdbAyxg.lean`, lines 230–302.

[^overlap]: `ufda` at `aceb80dc0b16f3ebc4878c5e09f393f546f8fdd1`, `experiments/handoff/ToolCoordinates.lean`, lines 141–167.

[^search]: `vtdo` at `f056616c80af080df5d4fd411666743f303a5422`, `VTDO.lean`, lines 144–196.

[^a04]: `vtdo` at `f056616c80af080df5d4fd411666743f303a5422`, `Convergence/Spine.lean`, lines 88–91.

[^noise]: `vtdo` at `f056616c80af080df5d4fd411666743f303a5422`, `VTDO.lean`, lines 278–297, `eventual_positive_soundness_of_finite_false_pass_sum`.
