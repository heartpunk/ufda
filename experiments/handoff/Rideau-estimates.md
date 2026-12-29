# Rideau implementation estimates

Baseline for the project maintainer, 2026-12-17. Local UFDA experiment on top of d8e826f29883c12c9c3a4bb7e906c10d1d8f5529, experiments/handoff/RideauAyxg.lean.
Source is François-René Rideau, Reconciling Semantics and Reflection, draft 7 g6ef79b4, Zotero VMGNTPRB.
Sequential elapsed minutes, including reading, writing and Bazel checks. Original rounded forecast 2–4 hours. Exact sum 110–245 minutes. Preserve these numbers and append updates.

| Order | Addition | Minutes | Reasoning and evidence required |
|---|---|---:|---|
| 1 | Audit definitions | 10–20 | Seven existing declarations and the AYXG instance cover much of the vocabulary. Check the direction of arrows, endpoints, partiality and quantifiers against chapters 3 and 4. Record gaps and check the baseline. |
| 2 | Advancing, non-advancing and termination | 15–30 | Reuse Runs and IsTrace. Prove composition laws, characterize done, exercise a real self-loop and a dead end. Distinguish progress from a change in state. |
| 3 | Observability and stabilization | 20–40 | Reuse Stabilizes and observeAfter. Eliminate the unconstrained safety argument from the protocol. Construct the suffix from an interrupted state and check its composition with the actual prefix. Dependent endpoints are the risk. |
| 4 | Inclusion and restriction | 15–30 | Reuse Cut and Interpretation. Restrict concrete and abstract sides compatibly, transport actual arrows and prove inclusion preserves identity and composition. |
| 5 | Selection, switching and pushout | 30–90 | Section 3.3.2 gives a sketch. Specify the category, construct the constrained sum, prove the universal property, and exhibit switching arrows separately. The category and overlap laws dominate uncertainty. |
| 6 | Completeness, fullness and composition | 20–45 | Reuse Realizes and Complete. Distinguish lifting from a fixed start from lifting between two fixed endpoints. Compose interpretations and prove the lifting laws, including dependent transports. |

Scope excludes a full thesis port, a general MUPU correctness proof and any concrete QEMU extraction. Mark any restricted theorem or unverified claim explicitly. Times use the test host UTC. Each update records outcome, elapsed time, revised remaining ranges in item order and the reason for any revision.

### 1. Source audit · 21:36:41 UTC · 73s elapsed

Baseline //experiments/handoff:RideauAyxg passed (Bazel cache). Loogle confirmed Runs, Realizes and IsTrace. Audit of RideauAyxg.lean at the baseline:

* Runs and ayxgRuns give finite execution categories. IsTrace retains endpoints and labels. It identifies traces sharing them, so cannot identify recorded occurrences.
* Cut and Interpretation give the full subcategory on observable nodes and a functor out of it (§4.2.1). Intermediate states need no interpretation. Realizes starts at the given representative. Complete returns witnesses, stronger computationally than existential completeness (§3.2.2, §4.2.3). Fullness additionally fixes the finish.
* Stabilizes and observeAfter compose the actual suffix but allow arbitrary Safe. Section 4.2.7 demands a non-advancing suffix. Its display types g from c while the prose and composition require c′. Use c′. The advancing protocol repeats the positive done test under not-done. Follow the complement and §3.2.3 absorption laws.
* Section 3.3.2 calls the constrained sum a pushout without specifying its category. Work in the inclusion order of subimplementations of one fixed implementation. Keep switching outside the sum. This is our precise instance.

Revised 2–6 in minutes: 3–7, 5–10, 4–9, 12–30, 8–18 (32–74 total). Source text and tests already available, subsecond warm Bazel, no new library setup. Endpoint transport and the universal property still need checking.

### 2. Progress · 21:38:56 UTC · 135s elapsed

Bazel passed. Progress.transparent_done relates termination to absence of any successor when every label counts. loop_advances, wait_is_not_done and finished distinguish a self-loop, a temporarily internal step and a dead end. The guest label classification belongs only to the example. Timing includes session context recovery.
Remaining minutes: 3 → 3–6 (adapter_still already proved), 4 → 4–9 (dependent restriction unchanged), 5 → 12–30 (must include new observable composite arrows), 6 → 8–18 (transport unchanged). Total 27–63.

### 3. Observability · 21:39:31 UTC · 35s elapsed

Bazel passed on first attempt. Observable uses the interrupted state and erased reachability. Stabilizes now requires a non-advancing suffix. continuousRun checks the actual adapter from the interrupted state. cannotStitch still rejects the missing bridge.
Remaining minutes: 4 → 2–5 (subtype equality should suffice), 5 → 6–14 (construct least closed pair in a fixed implementation, test a missing switch), 6 → 4–10 (dependent casts remain but the previous cut elaborated directly). Total 12–29.

### 4. Restriction · 21:40:12 UTC · 41s elapsed

Part.inclusion and PartOf.restrict checked. Identity membership determines objects. Both functor laws come from the ambient category and interpretation. One change to expose the goal before rewriting. This instance inherits visibility.
Remaining minutes: 5 → 3–8 (use generated arrows for the concrete join and close their images on the abstract side), 6 → 3–7 (subtype proofs were cheap, one dependent endpoint transport remains). Total 6–15.

### 5. Selection · 21:41:36 UTC · 84s elapsed

Bazel checked PartOf.pushout without axioms. This is binary selection in the thin category of inherited restrictions of one interpretation. Generated derives closure and ImageSeed includes interpretations of newly composed paths. switch_required checks that load and step belong, the adapter does not, and the ambient run uses it. This does not establish a pushout in Cat or a general equivalence after erasure.
Remaining minutes: 6 → 2–6. Two iterations fixed implicit binders and a test proof. Budget one similar cycle for endpoint transport and another for Bazel and Loogle validation.

### 6. Composition and final checks · 21:43:53 UTC · 137s elapsed

Interpretation.compComplete and compFull construct the two lifts in sequence. Both passed without axioms, as did PartOf.restrict and PartOf.pushout. Making both cut projections reducible resolved the failed rewrites. Bazel built RideauAyxg, RunScope and //:loogle. Default workspace Loogle returned Handoff.switch_required and Handoff.Interpretation.compComplete. git diff --check passed for RideauAyxg.lean, working file Git blob faf5fc747e413ce10522bdc3abe31d389ba24f1d. The source stays uncommitted for joint review.
Remaining estimate for the six scoped entries: 0 minutes. The original estimate overcounted endpoint work and library setup. Reuse of existing categories, a thin inclusion category and subsecond incremental Bazel checks explain most of the reduction. Budget the default workspace search separately next time. These timings exclude human review and downstream integration.
