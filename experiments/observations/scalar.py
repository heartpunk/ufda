"""Relate the authored RV64 GDB fields to the pinned Lean scalar view."""
from ayxg.expr import Declaration, TermSort, TypedExpr as E
from ayxg.qfabv import QFAbvContext
from oqqo import by_name

CONTEXT = "ufda@14e3a28b7554050167029ef9ccf0b86844bf0609:Ufda.RV64.scalar"


def scalar(slots):
    return QFAbvContext(tuple(Declaration(k, TermSort.bv(w)) for k, w in slots))


def correspondence(raw, view, launch):
    """Both directions concern the observed fields alone, never an entire hart."""
    if launch["context"] != CONTEXT:
        raise ValueError("wrong RV64 schema revision")
    encoding = {int(k): v for k, v in launch["privilegeEncoding"].items()}
    if len(encoding) != 3 or set(encoding.values()) != {0, 1, 3}:
        raise ValueError("expected a reversible U/S/M encoding")
    if {d.name for d in raw.declarations} != {d.name for d in view.declarations} | {"x0"}:
        raise ValueError("wrong observation fields")

    def translate(source, target, codes, forward):
        fields = {d.name: E.var(d.name, d.sort) for d in source.declarations}
        widths = {d.name: d.sort.width for d in target.declarations}
        priv = fields["priv"]
        xlen = fields["xlenBits"]
        if min(xlen.sort.width, widths["xlenBits"]) < 8:
            raise ValueError("invalid XLEN storage")
        admitted = [E.disjoin(*(E.equal(xlen, E.bv_lit(xlen.sort.width, n))
                                 for n in (32, 64)))]
        matches = [(E.equal(priv, E.bv_lit(priv.sort.width, k)), E.bv_lit(widths["priv"], v))
                   for k, v in codes.items()]
        admitted.append(E.disjoin(*(test for test, _ in matches)))
        # The guard excludes every other code.
        result = matches[-1][1]
        for test, value in reversed(matches[:-1]):
            result = E.ite(test, value, result)
        fields["priv"] = result
        if forward:
            admitted.append(E.equal(fields.pop("x0"), E.bv_lit(64, 0)))
            fields["xlenBits"] = E.extract(xlen, 7, 0)
        else:
            fields["x0"] = E.bv_lit(64, 0)
            extra = widths["xlenBits"] - 8
            if extra:
                fields["xlenBits"] = E.concat_all([E.bv_lit(extra, 0), xlen])
        return by_name(source, target, E.conjoin(*admitted), fields)

    return (translate(raw, view, encoding, True),
            translate(view, raw, {v: k for k, v in encoding.items()}, False))
