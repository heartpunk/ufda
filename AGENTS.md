# UFDA glossary

Before changing or assessing a UFDA component, read the relevant entries in [the UFDA glossary](docs/glossary.html). Recheck them as you work, especially when crossing component boundaries or claiming a result. Compare the actual Lean declarations and their consumers with the glossary. Report any mismatch explicitly. A component's name alone does not establish its contract.

Always check and maintain correspondence among the glossary, the types and their consumers, and the current design discussion. When they disagree, identify the exact discrepancy and discuss how to resolve it with the project maintainer before changing the meaning or choosing which source to follow. Once agreed, bring the affected definitions, documentation, and recorded decisions into sync and verify them together. Keep unresolved differences visible until reconciled.

## Consistency and honest reporting

Check that each construction and its consumers enforce the same intended meaning. Reuse the established definitions. If the requested work cannot be done responsibly and consistently, stop and tell the project maintainer exactly why before attempting a substitute. Never weaken a claim or introduce a competing definition to make progress appear complete. Never placate the project maintainer at the expense of good science.

Distinguish what was constructed, what Lean checked, which assumptions remain, and what the actual consumer uses. Give reviewable evidence for each completion claim. If a material discrepancy remains, state it first and discuss the resolution.

## Review new predicates and independent fields

For every proposed predicate or independently supplied field, name its consumer and the exact information that consumer cannot derive from existing inputs. If there is none, reject the additional choice and use the existing construction directly. A name or a convenience wrapper does not justify another source of meaning.

Recognize each operation once. Keep the proof of exact recognition with the annotation. Require a checked negative example at the actual consumer when it distinguishes correct behavior from a plausible implementation error that existing checks would miss. Identify the error it would catch. Where the types or an existing proof already exclude that error at the consumer, cite that evidence and omit the redundant example. For project test cases, discharge the recognition obligations in the project itself.
