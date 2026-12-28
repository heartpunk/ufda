# RV64 source, DWARF and GDB annotation histories

Historical record. The revisions, evidence, signing tools and debug binaries
refer to the private research archive. This source snapshot excludes the
signed receipt trees and raw logs. Set $receipt_dir to the original receipt directory.

The agreed versioned home is `ufda/annotations/<target>/<stage>/`.
Here `ufda/` means the UFDA checkout in the research workspace. Change this
location only after agreement with the project maintainer.
Use `source/` for source annotations, `dwarf/` for native bindings and `gdb/` for probes.
Keep each stage's inputs identifiable by revision and digest, with its own
review and evidence. Run directories are scratch, including checkout
copies, staged files, debug executables, event logs and debugger runs.

## Current source wave

The same annotation IDs and bodies now select 27 full function definitions
from the first declaration token through the closing brace, and TinyEMU's
clock assignment through its semicolon. Preceding attributes, documentation,
indentation and trailing newlines are outside the selections. RVVM's hart
loop includes both preprocessor alternatives and the final FPU synchronization.
No AST identity is claimed.

Each source has its repository-relative path in `schema:name`, whole-file
SHA-256 in `schema:sha256`, and snapshot in `schema:isPartOf`. TinyEMU uses
the extracted archive root and the exact archive and postPatch.sh hashes.
The SpecificResource hash covers only the selected bytes. TextPositionSelector
counts Unicode code points from zero, DataPositionSelector counts bytes,
and both ends are exclusive. Decode the original UTF-8 without newline
translation. Both selections must yield the same bytes at the same location.

| Target | Source revision | Records |
| --- | --- | ---: |
| rvvm | `9d478ecb2557fe6673dbcdaeda80f9213d501bec` | 5 |
| simmerv | `3d62db50b62bbe89c70e410890b964a4ce1058f9` | 3 |
| simrv | `cd0116fcc63b31457dc02459b5c2b07993b044c1` | 7 |
| spike | `8a771933d2d80667c98a821956ce1cf735bc41d2` | 4 |
| tinyemu | `c5f001f5183343f8d049841a157036ed6d189f9f` | 6 |
| ttsim | `8220995aa75f387b70e5cc0587311c4ba824b467` | 3 |

Local checks used Git blobs at the named revisions or the pinned TinyEMU
archive with the recorded patch. Each old quote occurred once. Both ranges
and their hashes were checked by slicing the source directly. Shortening
either end by one was rejected in all 56 negative checks. The existing
webannotations-lean annotationDriver (checkout 16ea69cc551f34b3f07a83fd34ae8a7dd4f34b28)
accepted every record and emitted both selectors with their offsets, source
paths and hashes in N-Triples. Source selection is descriptive. The following computations use those
revised inputs.

## Current computational waves

All six GDB waves use the debugger in WRUH's `gdb_deps/linked_objects.json`
(WRUH revision `7a2a8fd6011ba57517047e5df61f8724fce6aeda`).
Its SHA-256 is `6b4befd31d84159c3f0fa50c3d1af147a2eb9154513d3202ba1f5dd920978593`.
The separate debug output and executable share GNU build ID
`3cd40a420c518d97976efe7eb6b035881d3235ca`. Each new receipt pins the
manifest and executable. The DWARF predecessors and query text are unchanged.

Each row identifies the exact UFDA JJ commits. Use the **final commit of the
stage**, even if inspecting the same files in a later working copy. One
`wave.json` per emulator and stage binds the declared set to the preceding
paths, revisions and digests. Each member has a separate signed intent,
Sigstore start timestamp consumed by an uncached Bazel action, witness,
native event and execution logs, signed result and end timestamp. All builds
here ran locally. No BuildBuddy or independent execution is implied.

| Target | DWARF commit | GDB commit | Owner sites hit / mapped |
| --- | --- | --- | ---: |
| rvvm | `312de768c47fb066ae44002d377e01574caa63d9` | `316d619ca10985f138c9427c1093742b4b5dad32` | 9 / 10 |
| simmerv | `7f132b1fa45a246a26a08166be1f36d500de0cae` | `f265365356582bbc9daa37ffe13a199682352230` | 6 / 6 |
| simrv | `14c6254ce18b46b1b0a7249e9ce883d2cb685b48` | `b545e94cb511e73acb651a4fc08121178caeda36` | 6 / 14 |
| spike | `9ff9df0d3e9245d31f479065812bd02898f53937` | `24f1ee2174252854f93fc6eb9bfcb60452715885` | 8 / 10 |
| tinyemu | `454bcbc5c6ff4b8938ac2ca3532586d500a74a43` | `fbfc8920a574516789ea9d7e9b06d34db459e628` | 11 / 13 |
| ttsim | `22ebe3b1836e5575b476026916556b0e0f425478` | `09dea7f92c760008d34b0463b2629d832528a947` | 5 / 6 |

The 28 revised DWARF checks rebind the ranged sources. The original 28
quote-based receipts remain alongside them. For current receipts select
`intent.json` by the SHA-256 of the matching stage's `wave.json` in
`wave_sha256`. For GDB, `launch.json` also names the DWARF receipt of
each role. Use the CLI from UFDA JJ snapshot
`f3f85210722e4d73aaad1032ee6ae33965ca2d08` in the shared repository.
The trust settings below still apply. Run from the UFDA root, e.g.

```sh
annotation-provenance verify "$receipt_dir" "$trust_json" f265365356582bbc9daa37ffe13a199682352230
```

Verification also uses the JJ input snapshots, including intermediate working
revisions. A source export alone is insufficient. For a fresh recording,
`annotations/prepare.py` accepts each `.gdb.jsonld` in the same way as
DWARF. It resolves the private store by digest. For GDB it also reads
`gdb_deps/linked_objects.json` from WRUH (default `../wruh`, or pass the
WRUH checkout as the third argument). Restore WRUH's Nix `gdbPinned`
and its debug output first. The local Bazel probe takes the manifest and
executable as declared inputs and checks the launch path and digest against
both. WRUH checks the matching debug companion when preparing extraction.
A changed debugger requires revised launches and annotation bodies, followed
by fresh receipts. Retain the old commits and receipt directories.
Pass all target specs for one changed stage as a JSON array to
`record-wave`. Only the CLI updates the committed wave manifest. The verifier checks the changed claims against the declared
set. It cannot infer which sites a researcher intended to include. Here the
independent completeness check is equality of the 28 source, DWARF and GDB
stems, and the selected native sites of the latter two stages.

### Reading the GDB evidence

The GDB Web Annotation targets its DWARF annotation and exact native sites.
Its JSON body binds the predecessor and launch digests, the phase and the
expressions for locating the hart. The shared launch file supplies the
arguments, hashed inputs, scalar expressions and observation limits.
`annotations/probe.py` checks each executable PT_LOAD offset against the
relocated process before adding breakpoints. Each action makes a new run.
`ownerHits` indexes the events for that role in its own witness. Sibling
events give context **only in that run**. Counts above union the sites
actually hit in their owners' runs. An empty list records no hit in that
prefix, even when the mapped bytes matched. No result covers disabled
breakpoints beyond their sampling limit.

Events record GDB thread, frame, host registers, and the entry index matched
by thread, function, stack pointer and caller address. Machine returns stop
before ret. `raw` contains [integer, GDB type, bit width] per expression
for the 38-field scalar request plus a separate x0 check. `priv` outside
`raw` normalizes the mode (including Simmerv M=2 to 3). For the fixed
ttsim and Simmerv fixtures the PC storage width supplies the RV64 XLEN
assumption. Early storage reads need not be initialized architectural values.
The single-hart fixture requires one consistent hart address. Replacing
Simmerv step_block's RSI with RDI produced readable zeros and failed this
check in an unsigned negative test. It uses a hidden result argument.

SimRV and Spike debug images lack the required full types. `annotations/layout.sh`
provides the type-only compilation recipe. Use the matching pinned source
under src/, the generated headers at the paths in launch.json and Spike's
recorded softfloat revision. The debugger loads the pinned object only as
type information. These layouts and ABI readings remain provisional.
The receipts establish observations of debug executables, not equivalence
to the timing binaries, effective guest retirement, a complete machine
state, or an AYXG projection.

### What ran

Across the six stages at GDB, 45 of 59 mapped sites were hit in the
respective owner's run. Each witness uses one launch. The debugger stops
at the earlier of the requested prefix and normal process exit. A sampling
cap disables a role's probes after the specified number of completions
(default two per phase). Absence below concerns sampled intervals only.

- Simmerv observed all six sites. The first nested block returned at
  guest PC 0x80000620, also the next block's entry in that run.
- ttsim recorded the payload at 0x80000000 and DTB at 0x88800000,
  reset and scheduler entry. Each process exited 0 without a scheduler ret hit.
- RVVM showed board ticks on threads 3 and 1 and hart execution on thread 2.
  The loop return was not seen. These are separate concurrent observations.
- Spike entered both step scopes with a budget of 5000. Each machine
  operation hit one of its two return sites.
- TinyEMU read back 1 after the host clock store, saw the tail transfer and
  x64 dispatch. The x32 loop was not sampled executing. Host time can vary.
- SimRV observed Load and two fast batches in all seven launches. The hart
  call ends before the handler's conditional service. The machine handler
  includes that code but excludes the outer wrapper. No hit was recorded at
  prepare, execute, finalize or run_cycle. Their GDB field expressions are
  proposed only. No additional run forced fallback or debugger stepping.

The 28 GDB documents passed annotationDriver validation. The DWARF and
GDB waves used 56 distinct Bazel invocation IDs. Historical receipts and
the original sampling plan follow for traceability.

## Historical inputs

Earlier GDB waves using the debugger without the matching build ID

- simmerv `641c65e4be7586bd488bf075184aab58529fa479`
- simrv `af3f1389285fb53aca771d231c3009f6155b20d3`
- spike `50c52a72d396ccf52e97057d53b2af51bbb2f0cc`
- tinyemu `cba3e6b11a81b6fb4c9970e2c43049caefd959ec`
- ttsim `821ceb5dd48069b7d27383fe6cb8354a75b9d574`
- rvvm `788a1f592fc635437dcb89b695893c3348565cc7`

At UFDA revision `94a861bbf0e0f73aee4c2494be5c678d5928c23a`, the source
and DWARF directories contain the original annotations
and historical stage evidence from the revisions below. Their identifiers and
serialized bytes are unchanged. The original grouped checks remain historical
evidence. For ttsim, both original stages used one directory, so their files
were separated using the revision difference. The binder sources now expose
one check per annotation. The ttsim and Spike scripts were recovered against
the input hashes of the original checks before adapting them.

## Historical DWARF receipts

The 28 local replays used UFDA `662e26a899e81da745f47be63205eef135a6d896`
in the research checkout. The input
revision precedes the receipts. See `annotations/<target>/dwarf/receipts/<attempt>/intent.json`
for the exact source predecessor, annotation, input hashes, label and invocation.
The historical source revisions below identify where the predecessor bytes came
from. Each signed result binds the witness, timestamped intent and Bazel evidence.
These are local Bazel 9.2.0 sandbox executions, without hosted BuildBuddy proof.

| Target | Local receipt revision | Checks | Sites |
| --- | --- | ---: | ---: |
| rvvm | `36818bc0109783ab8181f83222ce1f96fa6cec80` | 5 | 10 |
| simmerv | `f1d7729b2775a8829dadf14de05851e30b29c75e` | 3 | 6 |
| simrv | `96247e81b2c03cc607f16f50f50b3fa1def19cf0` | 7 | 14 |
| spike | `9df99e66ed68e01b9c63bde334996597fa031362` | 4 | 10 |
| tinyemu | `78060b4bd33f851bc607c1341eecc46486a4854b` | 6 | 13 |
| ttsim | `d3f5c482534df48af6d1ea8b6978ffd0f1419b2b` | 3 | 6 |

From the historical replay revision, prepare one target with Python 3.12, for example

```sh
python3 annotations/prepare.py annotations/simrv/dwarf/load.dwarf.jsonld \
  ../artifacts/sha256 > "$outside_checkout/target.json"
```

The script links private files identified by `inputs.json` under ignored
`.dependencies/`. The binder hashes those files, checks the exact source
selection and native sites against the pinned debug image, compares the
recomputed relation to the authored DWARF annotation and requires the selected
historical binding to match. The witness includes the digest of the intent
timestamp. Use the separate annotation-provenance CLI
from an isolated checkout for a new recording. These rules use the original
Nix paths for Python and LLVM and require the local artifact store for replay.

Offline verification requires the receipt, CLI and reviewer trust configuration.
Use principal `ufda-annotations` and namespace `ufda-annotation-receipt-v1`.
Authenticate the SSH key independently before trusting it. Its fingerprint
is `SHA256:gKXk6CgQ5XPlRlIIor1lJcUKZ1/mAkt12jlu1uFoEXw`.
Use the root for `https://timestamp.sigstore.dev/api/v1/timestamp` from
Sigstore's TUF-verified trusted root. The SHA-256 fingerprint at recording was
`2A:CA:8F:EA:5D:3C:E4:8B:01:CC:77:07:62:93:C2:80:E6:C2:3F:FE:44:03:47:57:EE:78:33:CA:9F:45:D6:33`.
The signing certificate is in the response. The verifier used the shared UFDA
CLI source at JJ snapshot `182bd21c5a56e0b9fd002f8e5fd6f1552c1699ed`,
`scripts/annotation-provenance/src/main.rs` SHA-256
`c63d00bb62aa3990327f0ca90961c6c51292ac7d0c88ae95698de929b0994cf9`.

```sh
annotation-provenance verify-receipt "$receipt_directory" "$reviewer_trust_json"
```

Verification authenticates the packet and checks its internal consistency.
The TSA attests to signature digests. Independent reproduction still needs
the pinned inputs. A static site match does not show that execution reached
the site, completed a guest instruction or ran the timing executable.

From the UFDA root, inspect each stage with
`jj diff --summary --from <commit>- --to <commit>` and read a file with
`jj file show -r <commit> experiments/<target>/<filename>`.
The private refs below identify the original histories. The short names
in the table are filename stems for both `.source.jsonld` and `.dwarf.jsonld`.
The Bazel labels are local to the original stage checks recorded in the
event streams. They are not suite targets.

| Target | Stems | Recorded source → DWARF checks |
| --- | --- | --- |
| ttsim | load, reset, step | `//:quotes` → `//:bindings` |
| simrv | load, machine-fast-batch, hart-fast-batch, machine-step.prepare, machine-step.execute, machine-step.finalize, hart-step | `//:check` → `//:bind` |
| tinyemu | machine-load, machine-step, hart-load, hart-step, dispatch, clock | `//:source` → `//:debug`, `//:dwarf` |
| simmerv | load, machine-step, hart-step | `//:quotes` → `//:bind` |
| rvvm | machine-load, payload-load, machine-step, hart-loop, hart-step | `//:quotes` → `//:bind` |
| spike | machine-load, load, machine-step, step | `//:quotes` → `//:bind` |

These 28 source proposals have 28 bindings with 59 x86-64 site occurrences.
Use the reviewed versions, including Simmerv's corrected Load, SimRV's two
added batches and Spike's `step` with ID ending in `hart-step-budget.source`.
The source reviews document the earlier pilots. TinyEMU requires the
recorded `postPatch.sh` and patched source digests. In `bindings.jsonl`,
ttsim has an extra inputs row and TinyEMU records input and output digests
separately from the JSON-LD files.

## Original GDB plan and fixture provenance (historical)

Use each reviewed DWARF revision and its exact debug ELF below. The timing
executables have different hashes. For each site, check the bytes at the
executable segment and offset against the mapped image, accounting for
relocation. Use the fixture's guest inputs and arguments with the debug
executable. Use the `image` digest from each `dwarf/inputs.json` to locate the
private debug binary in `../artifacts/sha256/`. The table preserves historical
paths relative to the original run directory only for identifying the original runs.

| Target and debug executable | Guest inputs and observations to collect |
| --- | --- |
| ttsim `ttsim/dwarf/ttsim` | `--harts 1 -i --entry 0x80000000 --set-reg a0 0 --set-reg a1 0x88800000 --load-bin guest/fw_payload.bin 0x80000000 --load-bin tt/board.dtb 0x88800000`. Distinguish the two writes, reset and scheduler run. |
| simrv `simrv/dwarf01/simrv` | `--cli --os --ia --net none --dram-size 268435456 -m wrapped/fw.elf -f simboard`. Follow Load into the fast machine and hart batches. Check whether fallback phases and hart Step actually run. Keep debugger-induced stepping separate. |
| tinyemu `tinyemu/dwarf/bazel-bin/temu` | `tiny.cfg` with version 1, machine riscv64, memory_size 256 and bios `guest/fw_payload.bin`. Track both dispatch instances, the tail jump and clock store. Record timing effects. |
| simmerv `simmerv/dwarf01/simmerv-cli` | `-m 256 guest/fw_payload.bin,0x80000000`. Follow the raw load and ordinary untraced tick into hart blocks, including early exits. |
| rvvm `rvvm/dwarf-check/rvvm` | JIT off, `guest/fw_payload.bin -m 256M -nogui`. Record thread identity and observed ordering across board, reset, hart loop and dispatch. |
| spike `spike/dwarf02/spike` | `-p1 -m256 wrapped/fw.elf` with the fixture's `dtc`. Distinguish HTIF load, reset, scheduler and hart budget. Check both return sites for each machine operation. |

The fixture is external. Check
`fixture/run.py` against SHA-256
`6e46dcf9f4f784bcc206dc99c251e60f4f9afedd68407b9bfacb27f9686fec06`.
Its timing harness is host-specific. Use its arguments and verify the
guest files against `evidence/shire/outputs.txt` before capture.

For each target preserve the debugger script, launch inputs, predecessor
IDs, observed hits and misses, thread and call context, guest state at
Load exit and Step entry, and intervening execution. Record failures and
unobserved alternatives explicitly. A host return alone establishes
neither a successful Load nor one retired guest instruction.

Use these observations to check proposed boundaries against the actual
execution. Select residual AYXG edges independently on the corresponding
model. In `mupu/Problem.lean`, `Loaded` requires a monitored run and
`firstStep` checks the link and real path to Step entry before termination.
Neither a native site nor a debugger trace supplies that model or proves
guest correspondence.

## ttsim

Debug ELF SHA-256 `490f6885ac226504a7386812f54c71e5ee3b40e996ed2067e20d9b1ae7ce7252`

3 source annotations, 6 native site occurrences.

- `refs/ufda/annotations/ttsim/source` at `598a1214471bb9cef9273892d48fe57315b214b0`
  `SOURCE.md`, `receipt.txt`, `bes.jsonl`
- `refs/ufda/annotations/ttsim/dwarf` at `aaf43ac991ed6b00246bcc94a785ca19c1248b4c`
  `DWARF.md`, `bindings.jsonl`, `dwarf.bes.jsonl`

## simrv (functional)

Debug ELF SHA-256 `0cbbb8d8b5c3cff0eb138091d8ab0c243d1a7fa1414df3bcca41eb208bbaaf62`

7 source annotations, 14 native site occurrences.

- `refs/ufda/annotations/simrv/source` at `cbfd03e936afd8137ffd6306d9009074a8fd79f3`
  `SOURCE.md`, `selectors.txt`, `bes.jsonl`
- `refs/ufda/annotations/simrv/dwarf` at `754fa5077a1411cac468940fb9ae34170a3c3974`
  `dwarf/DWARF.md`, `dwarf/bindings.jsonl`, `dwarf/bes.jsonl`

## tinyemu (patched)

Debug ELF SHA-256 `97c8d4b0f5917f9c132101f8c0aa6385b5bac1fc4707dc3d545eb351b477dbec`

6 source annotations, 13 native site occurrences.

- `refs/ufda/annotations/tinyemu/source` at `3c230ad7b03fe08c56d145df3be1ec97142a80d3`
  `README.md`, `matches.jsonl`, `events.json`
- `refs/ufda/annotations/tinyemu/dwarf` at `471c6e2e3dd35e2b8087d8f8e81bfd98fd01806f`
  `dwarf/README.md`, `dwarf/bindings.jsonl`, `dwarf/debug.bes.jsonl`, `dwarf/dwarf.bes.jsonl`

## simmerv

Debug ELF SHA-256 `29c8deb9b15d7e90e139caed0c43c50b73cf66fb94e61d0995229ef2e627e294`

3 source annotations, 6 native site occurrences.

- `refs/ufda/annotations/simmerv/source` at `22c8fc30ca2580a2ff327635e732ac81038a2a5e`
  `SOURCE.md`, `receipt.txt`, `bes.jsonl`
- `refs/ufda/annotations/simmerv/dwarf` at `b5cf65323cd8a01d2ccadf7a6d59dd6766bf5312`
  `dwarf/DWARF.md`, `dwarf/bindings.jsonl`, `dwarf/bes.jsonl`

## rvvm (JIT off)

Debug ELF SHA-256 `9e841005e9de7fa2dd4ca7f3a0ce94e2fed5eba32c935fc529178788fd6f3964`

5 source annotations, 10 native site occurrences.

- `refs/ufda/annotations/rvvm/source` at `9b0ebaaeb1189cc01640bdf2d37e09ec99e21dc7`
  `SOURCE.md`, `receipt.txt`, `bes.jsonl`
- `refs/ufda/annotations/rvvm/dwarf` at `521b89f7aabfd5322cea1062c38a438beda1be8a`
  `dwarf/DWARF.md`, `dwarf/bindings.jsonl`, `dwarf/bes.jsonl`

## spike

Debug ELF SHA-256 `4a25332726acaf4aac94306c0a7eabd62a1ce9e67b60e2b7a0483ecac46cef90`

4 source annotations, 10 native site occurrences.

- `refs/ufda/annotations/spike/source` at `26e6832352b349986a685e5c9129bfcf00ba18d8`
  `SOURCE.md`, `receipt.txt`, `bes.jsonl`
- `refs/ufda/annotations/spike/dwarf` at `c71a3aeb38a648b4ced8ee5948c7ad74f966badd`
  `dwarf/DWARF.md`, `dwarf/bindings.jsonl`, `dwarf/bes.jsonl`
