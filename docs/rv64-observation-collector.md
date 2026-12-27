# Collecting RV64 observations across Load and Step

**Start with RV64, using the compiled Sail simulator as the observed implementation.**
Follow an image through initialization and successive guest attempts, including
traps, waits and changes of control flow. Keep one observation per requested
hart, invocation and phase. A run can supply many observations. A scheduler
batch supplies no implicit instruction samples.

The immediate question is whether the predicted and returned observations
agree for the same input and boundary. The answer must be traceable back to
the raw stop even if the answer is “no comparison”. This design consumes the
review drafts independently of their merge order. Research revisions below
require the sibling checkouts and in places private artifacts. They are source
locators, not claims that the public tree builds or that a run was reproduced.

| Route | Evidence we can use | Limit for this collector |
| --- | --- | --- |
| RV64 | A shared typed request, a firmware fixture with one Load and three Step pairs, and direct generated Sail semantics.[^request][^monitor][^direct] | The fixture lacks full outcome evidence, normalized samples and execution of projected reads. Other targets still need current bindings. |
| x86 | QEMU has frame-sensitive dispatch probes and a four-cut readback check for RAX, RSP and CS.[^dispatch][^fixture] | The ELF Load and BIOS Step fixtures are separate. The later combined challenge constructs a proposition from snapshots. Neither provides generic dispatch discovery or fault coverage.[^qemu][^combined][^rom] |

Carry the x86 wrong-frame and independent bit-flip checks into RV64. Reserve
x86 as a second consumer once its requested view and operation boundaries
cover the workload. The choice prioritizes a common request and real repeated
invocations, while retaining the stronger x86 checks.

## The supplied view determines the observation

For a common request G, take the supplied `Fsoa.SymbolicView H G` for
each system. It **is** the mapping. For every `i : Var G s` the view gives
`view i : Expr H s`. At host state `h` the observation is
`Subst.eval view h : Env G`. AYXG's `Subst.eval_lookup` gives[^view][^subst]

```lean
Env.lookup (Subst.eval view h) i = Eval.eval h (view i)
```

Thus the two systems can store their state in completely different orders.
VTDO's `symbolicObserverScope` already evaluates their respective views into
the same `Env G`. Use it directly. For a returned state, equality at every
requested variable suffices by `SymbolicView.env_ext`. No field permutation,
second correspondence table or independent reading choice is available to
the collector.[^symbolic][^ext]

**Require faithful readback.** A collector evaluating the view on the actual
instrumented state gets the equation above by construction. Any transport,
partial acquisition or serialization must preserve it. A normalized sample
claiming a value at i must yield that value of the view at this stop. Require
all demanded values for a complete observation. Reject a broken binding or
lossy readback even when it happens to agree with the prediction. A faithful
record disagreeing with the prediction remains usable. Never use the
prediction to construct or validate the record.

Where a target lacks a view, report that gap. The projection work below
explains how existing evidence can supply one upstream. A list of raw debugger
values alone cannot supply symbolic expressions for arbitrary states.

## Fix the question before running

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
3. Request #26's `scalar` unchanged at each selected cut. Store the context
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

## Follow the actual invocation

Use the firmware ELF, RV64D configuration, layout, debugger, role selections
and model graph named by the fixture. Check their digests. Resolve each call
and its immediately following instruction against the source token, line
table, image and disassembly, then relocate through the live map. The old
model target stays attached to its own graph.[^inputs][^launch][^sites]

| Cut in the pinned Sail image | What to retain and test |
| --- | --- |
| `init_model` at `0x27bfe` → `0x27c03` | After preinit, bind the model from RSI, thread, stack and frame. The Load input is the image and initialization arguments. Pre-Load register values are diagnostics. Match the return first, then classify Continue (fixture EAX = 2), failure, DTS success, exception or absent return. Independently check reset PC and loaded bytes before asserting success. |
| Intervening execution | Preserve callback installation, entry into `run_model` and pre-step actions. A loop stop before the call supplies no Step. Keep the actual history even if the sampled fields agree. |
| `try_step` at `0x2b820` → `0x2b825` | Bind RDI and the new invocation after pre-callbacks. Match the same model, thread, saved RSP and RBP. Separate retirement, trap, exception and wait using the return and effects. Keep post-callbacks, ticks, counters and loop checks outside this pair. |

These offsets and scopes are specific to the selected roles.[^roles]
The script records expression, value and byte size, checks the frame and
Load return, and saves the sequence in `capture.json`. Its four projection
actions share expression identities across repeated calls. Read values from
the ordered records, never the deduplicated projection inputs. The recorded
pairs alone lack per-Step outcome decoding, complete stop receipts, persistent
frame evidence and a general argument-to-Load mapping. A failed script can
leave no complete capture. Preserve the failure independently.[^monitor]

For each stop tie `NativeSite`, `LocatedSite`, `DwarfContext` and `ProbeSpec`
to the exact ELF segment, relocation, debug bundle, inline stack and expression.
Host instruction before/after and invocation entry/exit are separate.
Validate the receipt's data reference and stop key through `CapturedStop`.
Retain the actual command with `Gdb.Resume` in one inferior and epoch with
increasing sequence. Reject stale tokens. A restore or debugger mutation
breaks continuity. Leave absent branch counts absent. Director inspection
and controller edits are distinct from a machine run.[^coordinates][^resume][^director]

### Extending to the six annotated targets

Read `annotations/<target>/source/<stem>.source.jsonld` and
`annotations/<target>/dwarf/<stem>.dwarf.jsonld` using the inventory and
launch inputs in the stage ledger.[^inventory] Verify the full source digest,
selected byte and text ranges, exact predecessor bytes, debug ELF, mapped
segment bytes and receipt witness. Require the expression's linking annotation
to identify the DWARF ID and relevant native targets. Keep alternative
expressions and misses. An unchanged ID alone cannot validate a predecessor.

**Block the historical bindings against the revised source.** All 28 receipts
in this snapshot concern the earlier quote selections. For example, SimRV's
`hart-fast-batch` source selects bytes [51219, 53627), while the DWARF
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

## From a supplied view to a verdict

For each debugger-backed slot keep the raw expression, type, width, evaluation
context, normalization and originating stop. Decode only passive reads with
known representation. For example, the Sail fixture reads `zPC.bits`,
`zx1.bits` and `zxlen`. The supplied view must express the conversion from
XLEN encoding to bit count. Without that derivation XLEN is unresolved. Record unavailable here, unsupported feature,
evaluation failure and unattempted separately. Keep conflicting candidates
for investigation. Never select one because it matches the prediction.

Build `Sample Context scalar` for this invocation and phase with optional
slot values. Require the context to identify the binding and receipt.
`Binding.fits` constrains only observed slots. A partial sample can constrain
a trace while failing a complete comparison.[^resume][^assembly]

**Worked readback (illustrative values).** In the eight-record Sail fixture,
records 4 and 5 (zero-based) belong to the second Step. At record 5 follow
`values.x1.expression` to `$bound_model->zx1.bits`. Given a verified
eight-byte value 17, require bv64 17 at scalar slot 1 of the evaluated
view. Suppose x2 is 34.
Archive the raw record and read back by stop key, context and slot. Decode
again from the original bytes where available. Reversing the order in which
the results arrive must leave the observation unchanged. Swapping the two
values on serialization instead violates faithful readback and must be
rejected. For a faithful record, a prediction of 34 and 17 differs at both
slots. With all 38 fields accounted for, compare the evaluated scalar
environment to the prediction for that exit. A missing mstatus yields an
incomplete record for this request even if the other 37 agree.
A complete scalar comparison still cannot answer a request
for trap or retirement evidence without the corresponding events.

For a bounded window, assemble the ordered events, counted instructions,
final requested state and stop into the existing `Observation`. Keep its
constituent samples addressable. Use the evaluated environment as state.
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

## Upstream derivation when a view is missing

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

Keep four questions separate.

- **Observed agreement** compares the prediction with the returned record.
- **Semantic correctness** is the independently stated `required` relation.
  `ObservationAdequacy` requires projected equality iff that relation for
  every admitted case and pair of raw results. Equal registers can hide a
  different trap or a stalled entry. `Boundary.Covered` demands an exit
  from every admitted concrete entry, even when two entries look alike.[^adequacy][^boundary]
- **Calibration** combines mandatory record fidelity to instrumented
  execution with noninterference relative to native execution under the same
  projection. Independent reads and controlled comparisons can expose errors.
  They do not discharge these laws universally. With adequacy and both laws,
  `compatibilityVerdict_accepted_iff` justifies both Boolean directions.[^accepted]
- **Availability** is separate. Calibration on successful attempts beyond
  a casewise almost-sure cutoff yields eventual positive soundness even if
  there are no successes. The suffix theorem also needs monotonic retention,
  discovery on every persistently wrong pass-free suffix, and a strictly
  later positive verdict after discovery preceded by uninterrupted error
  and no pass since the suffix start. This last premise needs a usable
  attempt. Counts of successful samples prove none of these assumptions.[^suffix][^accepted]

## Implementation and check order

1. Pin the request, supplied views and image inputs. Verify that each
   returned observation reads back exactly as the corresponding view evaluates.
   Inventory every requested observation
   before execution. Replay the existing Sail fixture as a parser regression.
   Reject a changed ELF, stale source, wrong epoch, mixed hart or return to a
   different frame. Report missing evidence even when the fixture checker passes.
2. Preserve every invocation and failure. Round-trip raw and normalized
   records, then exercise distinct registers, a missing CSR, a RAM coverage
   hole, a trap, wait, cap and timeout. Read back the same verdict from
   stored evidence. Retain attempted, rejected, usable and unattempted
   counts by request, with the individual observations behind them.
3. Execute projected reads and check them against independent target reads.
   Test a wrong saved frame at the same site and a hidden stall at equal
   visible state. Require the real Load-to-Step history. Report gaps in
   projection or model coverage independently of concrete collection.
4. Exercise varied firmware paths and windows across supported configurations.
   Add each additional implementation only against its own validated inputs
   and comparable cuts. Keep unresolved requests in the report. Publish
   differences with the exact replay inputs and limit claims to demonstrated
   scope. No convergence, full extraction or coverage result follows here.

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
