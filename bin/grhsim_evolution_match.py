"""Match logical RTL symbols and pool observations without partition or host identities."""
from array import array
from collections import Counter, defaultdict
import re
import struct


def targets(path):
    data = path.read_bytes()
    if data[:8] != b"EvoSym01":
        raise ValueError("invalid profile target dictionary")
    pos = 8
    while pos < len(data):
        size, pi, width, leaves, is_array = struct.unpack_from("<5I", data, pos)
        pos += 20
        name = data[pos:pos + size].decode()
        pos += size
        yield pi, name, width, leaves, 0 if pi else (min(width, 2048) + 7) // 8, is_array


def suffix(name):
    # Require the complete shorter path, including all indexed components.
    return tuple(re.split(r"__DOT__|[.$/]", name))


def suffix_candidates(source, target, pending):
    """Join complete paths in both directions, including occupied endpoints."""
    def index(rows):
        paths = defaultdict(list)
        for i, row in enumerate(rows):
            parts = suffix(row[1])
            if len(parts) >= 2 and all(parts[-2:]):
                paths[row[0], parts].append(i)
        return paths

    src = index(source)
    dst = index(target)
    forward = defaultdict(list)
    reverse = Counter()
    unresolved = set(pending)

    def join(longer, shorter, backwards):
        for (kind, parts), indices in longer.items():
            # Either side can add a wrapper. Never discard an instance index.
            for n in range(int(backwards), len(parts) - 1):
                if n and re.search(r"\d|\[", parts[n - 1]):
                    break
                others = shorter.get((kind, parts[n:]))
                if not others:
                    continue
                parent = (kind, backwards, parts[:n], parts[n]) if len(parts) - n == 2 else None
                sources, targets = (others, indices) if backwards else (indices, others)
                for i in sources:
                    # Two candidates already prove ambiguity. Duplicate paths
                    # must not expand into a quadratic cross-product.
                    if i in unresolved and len(forward[i]) < 2:
                        forward[i].extend((j, parent) for j in targets[:2])
                for j in targets:
                    reverse[j] += len(sources)

    join(src, dst, False)
    join(dst, src, True)
    # Two-component paths need two independent siblings confirming the
    # same parent alignment. A bare leaf is never evidence of identity.
    siblings = Counter()
    for i in pending:
        if len(forward[i]) == 1:
            j, parent = forward[i][0]
            if parent and reverse[j] == 1 and source[i][2:] == target[j][2:]:
                siblings[parent] += 1
    for i in pending:
        choices = forward[i]
        if not choices:
            yield i, "unmatched", None
        elif len(choices) != 1 or reverse[choices[0][0]] != 1:
            yield i, "ambiguous", None
        else:
            j, parent = choices[0]
            if source[i][2:] != target[j][2:]:
                yield i, "conflict", None
            elif parent and siblings[parent] < 3:
                yield i, "unmatched", None
            else:
                yield i, "suffix", target[j]


def match(source, target):
    """Return source-indexed (target name, confidence percent) and an audit."""
    src = Counter(row[:2] for row in source)
    dst = Counter(row[:2] for row in target)
    by_name = {row[:2]: row for row in target}
    used = set()
    counts = Counter(dict.fromkeys(("exact", "suffix", "conflict", "ambiguous",
                                    "unmatched"), 0))
    mapping = [("", 0)] * len(source)
    examples = defaultdict(list)
    pending = []

    def record(i, reason, row=None):
        pi, name, *_ = source[i]
        counts[reason] += 1
        if row:
            used.add(row[:2])
            mapping[i] = row[1], 75 if reason == "suffix" else 100
        if reason != "exact" and len(examples[reason]) < 10:
            examples[reason].append([name, row[1] if row else None])

    for i, row in enumerate(source):
        key = row[:2]
        if not row[1] or src[key] > 1 or dst[key] > 1:
            record(i, "ambiguous")
        elif key in by_name:
            if by_name[key][2:] != row[2:]:
                record(i, "conflict")
            else:
                record(i, "exact", by_name[key])
        else:
            pending.append(i)

    if pending:
        for i, reason, row in suffix_candidates(source, target, pending):
            if row and row[:2] in used:
                record(i, "ambiguous")
            else:
                record(i, reason, row)

    # Logical 64-bit words are a portable storage/transfer cost proxy.
    total = covered = 0
    for pi, name, width, leaves, _, _ in target:
        words = ((width + 63) // 64) * leaves
        total += words
        if (pi, name) in used:
            covered += words
    return mapping, dict(counts=counts, target=len(target), target_missing=len(target) - len(used),
                         matched=len(used), word_coverage=covered / total if total else 0,
                         examples=examples)


def pool(totals, mapping, stats):
    """Pool integer counts for a single workload, preserving effective denominators."""
    observed = 0
    modes = []
    for (name, confidence), (mode, toggle, nz, valid) in zip(mapping, stats, strict=True):
        modes.append(mode)
        if not name:
            continue
        if mode == "window" or valid:
            observed += 1
        if not valid:
            continue
        row = totals.setdefault(name, [0, 0, 0])
        row[0] += toggle * confidence
        row[1] += nz * confidence
        row[2] += valid * confidence
    return modes, observed


def write_observations(path, dictionary, mapping, modes, blocks):
    # Private generation bridge. Windows retain their source indices and
    # boundaries. Empty names are unbound and never replayed into the DUT.
    fields = len(modes)
    with path.open("wb") as out:
        out.write(b"EvoObs01")
        out.write(struct.pack("<3I", fields, len(dictionary) - fields, len(blocks)))
        rate_names = []
        confidence = bytearray()
        for row, (name, score) in zip(dictionary, mapping):
            pi, _, width, leaves, stride, is_array = row
            raw = name.encode()
            if pi:
                out.write(struct.pack("<II", len(raw), width))
            else:
                mode = modes[len(rate_names)]
                # Preserve the declaration shape for untracked arrays. PR #11
                # uses their empty sketch, never a measured marginal.
                out.write(struct.pack("<5I", len(raw), width, leaves, stride, is_array))
                rate_names.append(name if mode != "missing" else "")
                confidence.append(score)
            out.write(raw)
        # Backfill pooled rates after processing the workload, so old
        # windows and dictionaries can be released between captures.
        offset = out.tell()
        out.seek(8 * fields, 1)
        out.write(confidence)
        out.writelines(blocks)
    return offset, rate_names


def prepare(rows, capture, target_path, scratch, project):
    """Pool activity over matched states and weight replay by retained evals."""
    target = list(targets(target_path))
    reports, matches, items, totals = [], {}, [], {}
    for i, (key, revision) in enumerate(rows):
        sample = capture(key)
        if sample.dictionary_id not in matches:
            result = match(sample.dictionary, target)
            matches[sample.dictionary_id] = result
            project(sample.dictionary, result[0])
        mapping, summary = matches[sample.dictionary_id]
        offset = sum(row[0] for row in sample.dictionary)
        modes, observed = pool(totals, mapping[offset:], sample.stats)
        inputs = sum(bool(name) for name, _ in mapping[:offset])
        valid = sum(length for length, _ in sample.windows)
        if not valid:
            raise ValueError("Evolution capture has no replay windows")
        if observed or inputs:
            path = scratch / f"evolution-{i}.obs"
            position, names = write_observations(path, sample.dictionary, mapping, modes,
                                                 [data for _, data in sample.windows])
            items.append((i, path, position, names, valid))
        reports.append(dict(sha256=key, revision=revision, modes=Counter(modes),
                            observed_states=observed, observed_inputs=inputs, selected_phases=valid,
                            weight=0, **summary))
    denominator = sum(item[-1] for item in items)
    specs = []
    for i, path, position, names, valid in items:
        share = valid / denominator
        rates = array("d", (stat[0] / stat[2] if stat else -1.0 for stat in map(totals.get, names)))
        with path.open("r+b") as out:
            out.seek(position)
            rates.tofile(out)
        specs.append(f"{path}:{share}")
        reports[i]["weight"] = share
    return specs, reports
