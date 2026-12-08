#!/usr/bin/env python3
"""Compare Bazel aquery JSON descriptors, not remote execution digests."""
import hashlib
import json
import sys
from collections import Counter, defaultdict
from functools import cache
from pathlib import Path

def stable(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"))

def load_graph(path):
    graph = json.loads(Path(path).read_text())
    fragments = {v["id"]: v for v in graph.get("pathFragments", [])}

    @cache
    def resolve(i):
        v = fragments[i]
        parent = v.get("parentId", 0)
        return (resolve(parent) + "/" if parent else "") + v["label"]

    artifacts = {v["id"]: resolve(v["pathFragmentId"]) for v in graph.get("artifacts", [])}
    depsets = {v["id"]: v for v in graph.get("depSetOfFiles", [])}
    configs = {
        v["id"]: v.get("checksum", "")
        for v in graph.get("configuration", graph.get("configurations", []))
    }

    @cache
    def flatten(i):
        v = depsets[i]
        paths = {artifacts[a] for a in v.get("directArtifactIds", [])}
        for j in v.get("transitiveDepSetIds", []):
            paths.update(flatten(j))
        return frozenset(paths)

    result = defaultdict(list)
    for a in graph.get("actions", []):
        inputs = set()
        for i in a.get("inputDepSetIds", []):
            inputs.update(flatten(i))
        outputs = tuple(sorted(artifacts[i] for i in a.get("outputIds", [])))
        name = a.get("mnemonic", "")
        key = (name, outputs)
        fields = {
            "inputs": hashlib.sha256(stable(sorted(inputs)).encode()).hexdigest(),
            "arguments": a.get("arguments", []),
            "environment": a.get("environmentVariables", []),
            "platform": a.get("executionPlatform", ""),
            "exec_info": a.get("executionInfo", []),
            "configuration": configs.get(a.get("configurationId"), ""),
            "action_key": a.get("actionKey", ""),
            "file_contents": a.get("fileContents", ""),
            "param_files": a.get("paramFiles", []),
        }
        result[key].append(fields)
    return result

ci, ufda = map(load_graph, sys.argv[1:])
match, ci_only, ufda_only, mismatched =(Counter(), Counter(), Counter(), Counter())
fields_changed = Counter()
examples = []
for key in ci.keys() | ufda.keys():
    l, r = ci.get(key, []), ufda.get(key, [])
    left, right = Counter(map(stable, l)), Counter(map(stable, r))
    n = (left & right).total()
    match[key[0]] += n
    ch = min(len(l), len(r)) - n
    mismatched[key[0]] += ch
    ci_only[key[0]] += max(0, len(l) - len(r))
    ufda_only[key[0]] += max(0, len(r) - len(l))
    if ch and len(l) == len(r) == 1:
        differences = sorted(f for f in l[0] if l[0][f] != r[0][f])
        fields_changed.update(differences)
        examples.append((key[0], key[1][:1], differences))
print("CI action count:", sum(map(len, ci.values())))
print("UFDA action count:", sum(map(len, ufda.values())))
print("Exact descriptor matches:", match.total(), sorted((k,v) for k,v in match.items() if v))
print("Same output but different descriptor:", mismatched.total(), sorted((k,v) for k,v in mismatched.items() if v))
print("CI-only:", ci_only.total(), sorted((k,v) for k,v in ci_only.items() if v))
print("UFDA-only:", ufda_only.total(), sorted((k,v) for k,v in ufda_only.items() if v))
print("Differing fields among unique outputs:", fields_changed)
for exp in sorted(examples)[:10]:
    print("example:", exp)
