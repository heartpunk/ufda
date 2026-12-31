# RV64 observations

[Observation evidence and limits](Handoff.md)

Run from the UFDA root with the sibling research checkouts. The Python
examples use AYXG a9093cd7, OQQO 67ac2ba6 and MYVU a7696da1. The Lean
schema is included as RV64Observations.lean from UFDA revision 14e3a28b7554050167029ef9ccf0b86844bf0609.
Use the existing Lean 4.36 environment with the UFDA imports built, plus
Python 3.12 on PATH. In the original workspace the prepared import path is

```sh
export LEAN_PATH="$PWD/bazel-bin/loogle.sh.runfiles/_main/.lean-checks/loogle/imports"
experiments/observations/run
experiments/observations/run ../artifacts/sha256
```

The first form checks the recorded fields for each current wave. The second
also runs the pinned debugger with the existing probe. To include the old
Sail capture, append the capture.json and generated sail_riscv_model.h
paths to the second command. Both files are digest pinned in sail.py.
That capture predates debugger normalization. It exercises the value
conversion only. Its header and capture are separate inputs and the test
does not establish compilation provenance between them.

The launch supplies expressions and privilege codes. The probe resolves
the authored sites and matches invocations. MYVU rereads the final stopped
frame using the probe's hart binding. OQQO builds a guarded AYXG adapter
to the 38 Lean slots and a reverse adapter to the 39 observed values.
x0 is checked on input and reconstructed as zero. XLEN and privilege are
checked at their original widths before conversion. For each reading we
test the round trip, a PC predicate and its one-bit near miss, and rejection
of invalid x0, XLEN and privilege. The symbolic variables stand for GDB
results. They do not yet stand for the underlying emulator memory accesses.

The ttsim live run adds --max 1 to obtain a return before process exit.
The other launch arguments are unchanged. SimRV may return from a batch,
Spike retains its normal interleave, and RVVM hart and board stops remain
distinct. No return here asserts single instruction retirement. These tests
neither replace the signed evidence nor verify its signatures.

The original signed waves and raw witnesses are external inputs. The
recorded and live checks need that evidence under annotations/ and the
original sibling modules. This source snapshot omits the evidence.
