"""JSON, source listings and offline HTML for grhsim-coverage. No simulator dependencies."""
from collections import Counter, defaultdict
from contextlib import ExitStack
from html import escape
import json
from pathlib import Path


STYLE = """
* {box-sizing:border-box}
body {font:15px/1.55 system-ui,sans-serif;color:#183147;background:#f4f7fa;margin:0;
      font-variant-numeric:tabular-nums}
main {max-width:1240px;margin:auto;padding:24px 3%}
header {background:#12304b;color:white;padding:20px 26px;border-radius:12px;overflow-wrap:anywhere}
header a,header small {color:#89ead9;letter-spacing:.08em}
h1 {font-size:24px;margin:6px 0}
h2 {font-size:19px;margin-top:28px}
a {color:#086695}
.cards {display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:12px;margin:18px 0}
article,.scroll {background:white;border:1px solid #d6e0ea;border-radius:10px;overflow:auto}
article {padding:16px}
article b {font-size:20px;display:block}
table {border-collapse:collapse;width:100%;text-align:left}
td,th {padding:9px 12px;border-bottom:1px solid #e1e9ef;overflow-wrap:anywhere}
th {background:#e6edf4}
td.num,.num {white-space:nowrap;text-align:right;width:1%}
.hit {color:#096449;background:#e1f6ed}
.miss {color:#9a3119;background:#ffebe4}
.warn {background:#fff0c8;color:#633f03;padding:10px}
.source {font:14px/1.6 ui-monospace,monospace}
.source td {padding:2px 10px;vertical-align:top}
pre {margin:0;white-space:pre-wrap;overflow-wrap:anywhere;tab-size:4}
.arm {display:inline-block;margin:2px;padding:1px 6px;border-radius:4px}
tr:target {outline:2px solid #2477ba;outline-offset:-2px}
.branch {font:13px/1.5 system-ui,sans-serif}
summary {cursor:pointer}
"""


def start(out, title, subtitle, home=False):
    label = 'GRHSIM / COVERAGE' if home else '<a href="index.html">← Coverage overview</a>'
    print('<!doctype html><html lang="en"><meta charset="utf-8">'
          '<meta name="viewport" content="width=device-width, initial-scale=1">'
          f'<title>{escape(title)}</title><style>{STYLE}</style><main><header>'
          f'<small>{label}</small><h1>{escape(title)}</h1>{escape(subtitle)}</header>', file=out)


def table(out, headers, rows):
    print('<div class="scroll"><table><thead><tr>', file=out)
    for title in headers:
        print(f'<th>{title}</th>', file=out)
    print('</tr></thead><tbody>', file=out)
    for row in rows:
        print('<tr>' + ''.join(f'<td>{value}</td>' for value in row) + '</tr>', file=out)
    print('</tbody></table></div>', file=out)


def ratio(values, minimum=1):
    if not values:
        return 'n/a'
    hit = sum(v >= minimum for v in values)
    return f'{hit:,}/{len(values):,} ({hit/len(values):.2%})'


def status(hits, minimum):
    return 'hit' if hits >= minimum else 'miss'


def badge(hits, minimum=1):
    return f'<span class="arm {status(hits, minimum)}">{hits:,}</span>'


class Source:
    def __init__(self, path):
        self.path = Path(path)
        self.lines = defaultdict(dict)
        self.groups = defaultdict(lambda: defaultdict(list))
        self.arms = []
        self.points = defaultdict(list)
        self.instance_lines = defaultdict(Counter)
        self.instance_arms = defaultdict(list)
        self.gaps = defaultdict(list)
        self.listing = None
        self.page = None
        self.duplicate = False

    def line_counts(self):
        return [hits for columns in self.lines.values() for hits in columns.values()]

    def uncovered_lines(self, minimum):
        return sorted(n for n, columns in self.lines.items() if min(columns.values()) < minimum)

    def misses(self, minimum):
        return sorted(set(self.uncovered_lines(minimum))
                      | {line for line, points in self.points.items() if any(p[-1] < minimum for p in points)}
                      | {line for line, groups in self.groups.items()
                         if any(h < minimum for arms in groups.values() for _, _, h in arms)})

    def details(self, line, minimum, html):
        parts = []
        columns = self.lines.get(line, {})
        if len(columns) > 1:
            for col, hits in sorted(columns.items()):
                text = f'line col {col}: {hits}'
                parts.append(f'<span class="arm {status(hits, minimum)}">{text}</span>' if html else text)
        for (column, instance), arms in sorted(self.groups.get(line, {}).items()):
            total = sum(h for _, _, h in arms)
            label = f'col {column} · {instance}'
            items = []
            for _, arm, hits in arms:
                share = f'{hits/total:.5%}' if total else 'n/a'
                text = f'{arm}: {hits}/{total} ({share})'
                items.append(f'<span class="arm {status(hits, minimum)}">{escape(text)}</span>'
                             if html else text)
            if html:
                parts.append(f'<div class="branch">{escape(label)} {" ".join(items)}</div>')
            else:
                parts.append(f'{label} {", ".join(items)}')
        for kind, col, inst, site, arm, hits in self.points.get(line, []):
            text = f'{kind} col {col} · {inst} {arm}: {hits}'
            parts.append(f'<span class="arm {status(hits, minimum)}">{escape(text)}</span>' if html else text)
        for gap in self.gaps.get(line, []):
            parts.append(f'<div class="warn">{escape(gap)}</div>' if html else gap)
        return ('' if html else ' | ').join(parts)

    def write(self, minimum):
        if not self.listing and not self.page:
            return
        points = self.lines.keys() | self.groups.keys() | self.gaps.keys() | self.points.keys()
        last = max(points)
        # A single flattened FIRRTL source can exceed a gigabyte.
        sparse = self.path.stat().st_size > 8 * 1024 * 1024
        with ExitStack() as stack:
            src = stack.enter_context(self.path.open(encoding='utf-8', errors='replace'))
            listing = stack.enter_context(self.listing.open('w', encoding='utf-8')) if self.listing else None
            page = stack.enter_context(self.page.open('w', encoding='utf-8')) if self.page else None
            if page:
                start(page, self.path.name, str(self.path))
                print(f'<p>Lines: {ratio(self.line_counts(), minimum)} · '
                      f'Branch arms: {ratio(self.arms, minimum)} · Minimum hits: {minimum}</p>'
                      '<p>Blank counts indicate uninstrumented lines. Branch shares use samples '
                      'of the same condition in one instance.</p>', file=page)
                if sparse:
                    print('<p>Large source: showing instrumented locations only.</p>', file=page)
                instances = sorted(self.instance_lines.keys() | self.instance_arms.keys())
                if instances:
                    print(f'<details><summary>Instance breakdown ({len(instances)})</summary>', file=page)
                    table(page, ['Instance', 'Lines', 'Branch arms'],
                          ((escape(inst), ratio(self.instance_lines[inst].values(), minimum),
                            ratio(self.instance_arms[inst], minimum)) for inst in instances))
                    print('</details>', file=page)
                print('<div class="scroll"><table class="source"><thead><tr><th>Line</th>'
                      '<th>Hits or covered/total</th><th>Source and coverage counts</th></tr></thead><tbody>', file=page)
            n = 0
            for n, raw in enumerate(src, 1):
                if sparse and not listing and n not in points:
                    if n > last:
                        break
                    continue
                code = raw.rstrip('\r\n')
                columns = self.lines.get(n)
                hits = min(columns.values()) if columns else None
                if listing:
                    mark = '' if hits is None else ('%' if hits < minimum else '') + str(hits)
                    extra = self.details(n, minimum, False)
                    suffix = '  // coverage: ' + extra if extra else ''
                    print(f'{mark:>12}  {code}{suffix}', file=listing)
                if page and (not sparse or n in points):
                    kind = '' if hits is None else status(hits, minimum)
                    count = '' if hits is None else f'{hits:,}'
                    if columns and len(columns) > 1:
                        count = f'{sum(h >= minimum for h in columns.values())}/{len(columns)}'
                    print(f'<tr id="L{n}" class="{kind}"><td class="num"><a href="#L{n}">{n}</a></td>'
                          f'<td class="num">{count}</td><td><pre>{escape(code)}</pre>'
                          f'{self.details(n, minimum, True)}</td></tr>', file=page)
            if n < last:
                raise ValueError(f'{self.path}: missing source line {last}, check the RTL revision')
            if page:
                print('</tbody></table></div></main></html>', file=page)


def point_hits(sources, kind):
    return [p[-1] for src in sources for points in src.points.values() for p in points if p[0] == kind]


def overview(path, sources, args, lines, arms, states, arcs, targets, unexpected, gaps):
    minimum = args.annotate_min
    with path.open('w', encoding='utf-8') as out:
        start(out, 'RTL coverage', f'{len(args.reports)} run(s) · {len(sources)} source file(s) · '
              f'Minimum source point hits: {minimum}', home=True)
        print('<div class="cards">', file=out)
        metrics = [('Line points', ratio(lines.values(), minimum)), ('Branch arms', ratio(arms, minimum)),
                   ('Declared states', ratio(states.values())),
                   ('Target transitions', ratio(targets.values())) if targets else ('Observed transitions', str(len(arcs)))]
        for kind in ('condition', 'toggle'):
            values = point_hits(sources, kind)
            if values:
                metrics.append((kind.title() + 's', ratio(values, minimum)))
        for title, value in metrics:
            print(f'<article>{title}<b>{value}</b></article>', file=out)
        print('</div>', file=out)
        if gaps:
            print(f'<p class="warn">Incomplete coverage: {len(gaps)} unavailable points excluded '
                  'from percentages. See details below.</p>', file=out)
        if sources:
            print('<h2>Source files</h2><p>Line points combine instances at the same line and column. Branch arms are counted per instance. '
                  'Select a line number to inspect a miss.</p>', file=out)
            rows = []
            for src in sources:
                link = f'<a href="{src.page.name}">{escape(src.path.name)}</a>'
                if src.duplicate:
                    link += f'<br><small>{escape(str(src.path.parent))}</small>'
                misses = src.misses(minimum)
                links = ' '.join(f'<a href="{src.page.name}#L{n}">{n}</a>' for n in misses[:15])
                if len(misses) > 15:
                    links += f' … ({len(misses)} lines)'
                rows.append((link, ratio(src.line_counts(), minimum), ratio(src.arms, minimum),
                             ratio(point_hits([src], 'condition'), minimum),
                             ratio(point_hits([src], 'toggle'), minimum), links or '—'))
            table(out, ['File', 'Lines', 'Branch arms', 'Conditions', 'Toggles', 'Missed points'], rows)
        if states:
            print('<h2>State visits</h2>', file=out)
            table(out, ['Register', 'State', 'Hits'],
                  ((escape(p), n, badge(h)) for (p, n), h in sorted(states.items())))
        if unexpected:
            print('<h2 class="warn">Unexpected states</h2>', file=out)
            table(out, ['Register', 'State', 'Hits'],
                  ((escape(p), n, h) for (p, n), h in sorted(unexpected.items())))
        if arcs or targets:
            print('<h2>State transitions</h2>', file=out)
            table(out, ['Register', 'From', 'To', 'Hits', 'Target'],
                  ((escape(p), a, b, badge(arcs[p, a, b]), 'Yes' if (p, a, b) in targets else '—')
                   for p, a, b in sorted(arcs.keys() | targets.keys())))
        if gaps:
            print('<h2>Unavailable points</h2>', file=out)
            table(out, ['Kind', 'Source', 'Arm', 'Instance', 'Reason'],
                  ([escape(v) for v in row] for row in gaps))
        print('<details><summary>Input reports</summary><ul>', file=out)
        for report in args.reports:
            print(f'<li>{escape(str(report))}</li>', file=out)
        print('</ul></details></main></html>', file=out)


def write_json(args, sources, lines, arms, states, arcs, targets, unexpected, gaps):
    minimum = args.annotate_min

    def totals(values, threshold=1):
        return {'covered': sum(h >= threshold for h in values), 'total': len(values)}

    def state_rows(values):
        return [{'instance': inst, 'state': state, 'hits': hits}
                for (inst, state), hits in sorted(values.items())]

    def arc_rows(values):
        return [{'instance': inst, 'from': a, 'to': b, 'hits': hits}
                for (inst, a, b), hits in sorted(values.items())]

    report = {
        'schema_version': 1,
        'inputs': [str(p) for p in args.reports],
        'minimum_hits': minimum,
        'summary': {
            'lines': totals(lines.values(), minimum),
            'branches': totals(arms, minimum),
            'conditions': totals(point_hits(sources.values(), 'condition'), minimum),
            'toggles': totals(point_hits(sources.values(), 'toggle'), minimum),
            'states': totals(states.values()),
            'target_arcs': totals(targets.values()),
        },
        'files': [],
        'states': state_rows(states),
        'unexpected_states': state_rows(unexpected),
        'observed_arcs': arc_rows(arcs),
        'target_arcs': arc_rows(targets),
        'unavailable': [
            {'kind': kind, 'source': source, 'arm': arm, 'instance': inst, 'reason': reason}
            for kind, source, arm, inst, reason in sorted(gaps)
        ],
    }
    for path, src in sorted(sources.items()):
        branches = []
        for line, groups in sorted(src.groups.items()):
            for (column, instance), group in sorted(groups.items()):
                total = sum(h for _, _, h in group)
                for site, arm, hits in sorted(group):
                    branches.append({
                        'site': site, 'line': line, 'column': column, 'instance': instance,
                        'arm': arm, 'hits': hits, 'covered': hits >= minimum,
                        'probability': hits / total if total else None,
                    })
        report['files'].append({
            'path': path,
            'uncovered_lines': src.uncovered_lines(minimum),
            'line_hits': {n: sum(cols.values()) for n, cols in sorted(src.lines.items())},
            'line_points': [
                {'line': n, 'column': col, 'hits': hits, 'covered': hits >= minimum}
                for n, cols in sorted(src.lines.items()) for col, hits in sorted(cols.items())
            ],
            'branches': branches,
            **{kind + 's': [
                {'site': site, 'line': line, 'column': col, 'instance': inst,
                 'arm': arm, 'hits': hits, 'covered': hits >= minimum}
                for line, points in sorted(src.points.items())
                for name, col, inst, site, arm, hits in points if name == kind
            ] for kind in ('condition', 'toggle')},
        })
    with args.json.open('w', encoding='utf-8') as out:
        json.dump(report, out, ensure_ascii=False, indent=2)
        out.write('\n')


def render(args, counts, lines, states, arcs, targets, unexpected, gaps):
    sources = {}
    source_paths = set()
    arms = []
    for (site, kind, source, arm, instance, reason, _), hits in counts.items():
        if kind.endswith('fsm') or source == '-':
            continue
        path, line, col = source.rsplit(':', 2)
        source_paths.add(Path(path))
        if kind in ('continuous', 'unavailable-continuous') and not args.include_continuous:
            continue
        n = int(line)
        if n < 1:
            raise ValueError(f'invalid source location {source}')
        if path not in sources:
            sources[path] = Source(path)
        src = sources[path]
        if kind in ('line', 'continuous'):
            src.lines[n][int(col)] = lines[path, n, int(col)]
            if args.html:
                src.instance_lines[instance][n, int(col)] += hits
        elif kind == 'branch':
            src.groups[n][int(col), instance].append((int(site), arm, hits))
            if args.html:
                src.instance_arms[instance].append(hits)
            src.arms.append(hits)
            arms.append(hits)
        elif kind in ('condition', 'toggle'):
            src.points[n].append((kind, int(col), instance, int(site), arm, hits))
        else:
            src.gaps[n].append(f'{kind} {arm} ({instance}): {reason}')

    files = [sources[p] for p in sorted(sources)]
    names = Counter(src.path.name for src in files)
    outputs = []
    if args.html:
        outputs.append(args.html / 'index.html')
    for index, src in enumerate(files, 1):
        src.duplicate = names[src.path.name] > 1
        if args.html:
            src.page = args.html / f'source-{index}.html'
            outputs.append(src.page)
        if args.annotate and src.path.suffix.lower() in ('.sv', '.v', '.svh', '.vh'):
            if args.annotate_all or src.misses(args.annotate_min) or src.gaps:
                suffix = f'-{index}' if src.duplicate else ''
                src.listing = args.annotate / f'{src.path.stem}{suffix}_annotated{src.path.suffix}'
                outputs.append(src.listing)
    # Never replace RTL, input reports or another output through an alias.
    protected = args.reports + list(source_paths)
    paths = {p.resolve() for p in protected}
    inodes = set()
    for p in protected:
        if p.exists():
            st = p.stat()
            inodes.add((st.st_dev, st.st_ino))
    for p in outputs + [p for p in (args.merge, args.lcov, args.json) if p]:
        if p.is_symlink() or p.resolve() in paths or (p.exists() and not p.is_file()):
            raise ValueError(f'conflicting report path {p}')
        paths.add(p.resolve())
        if p.exists():
            st = p.stat()
            if (st.st_dev, st.st_ino) in inodes:
                raise ValueError(f'conflicting report path {p}')
            inodes.add((st.st_dev, st.st_ino))
    for src in files:
        if (src.page or src.listing) and not src.path.is_file():
            raise ValueError(f'missing RTL source {src.path}, restore the original files for annotation')
    for directory in (args.annotate, args.html):
        if directory:
            directory.mkdir(parents=True, exist_ok=True)
    for src in files:
        src.write(args.annotate_min)
    if args.annotate:
        print(f'Annotated {sum(bool(s.listing) for s in files)} files in {args.annotate}')
    if args.html:
        index = args.html / 'index.html'
        overview(index, files, args, lines, arms, states, arcs, targets, unexpected, gaps)
        print(f'HTML report: {index}')
    if args.json:
        write_json(args, sources, lines, arms, states, arcs, targets, unexpected, gaps)
