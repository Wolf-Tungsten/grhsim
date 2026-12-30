"""Generate a #GrhWarmStartProfile01 TSV from warmstart-dag.json and task-cal JSON(s)."""

import argparse
from collections import defaultdict
import json
import math
from pathlib import Path
import struct
import sys


def parse_weighted_path(spec: str, dag_mode: int = 0):
    path_str = spec
    weight = 1.0
    if ":" in spec:
        head, tail = spec.rsplit(":", 1)
        if head and tail:
            try:
                parsed = float(tail)
            except ValueError:
                parsed = None
            if parsed is not None:
                if not math.isfinite(parsed) or parsed <= 0.0:
                    raise ValueError(f"invalid positive weight in --runtime {spec!r}")
                path_str, weight = head, parsed
    path = Path(path_str)
    if not path.is_file() and dag_mode != 0:
        alt = Path(f"{path_str}.mode{dag_mode}")
        if alt.is_file():
            path = alt
    if not path.is_file():
        raise ValueError(f"runtime task calibration file not found: {path}")
    return path, weight


def load_grhsrc_activity(trace_path: Path) -> dict[str, float]:
    """Read per-state live activity weight (toggle_rate * width_factor) from GrhSrc01 or GrhSrc02."""
    with trace_path.open("rb") as f:
        magic = f.read(8)
        if magic not in (b"GrhSrc01", b"GrhSrc02"):
            raise ValueError(f"{trace_path}: invalid GrhSrc magic {magic!r}")
        n_fields, n_inputs, _n_blocks, _flags, marg_phases, _res = struct.unpack("<6I", f.read(24))
        if magic == b"GrhSrc02":
            for _ in range(n_inputs):
                nlen, _w = struct.unpack("<2I", f.read(8))
                f.seek(nlen, 1)
        names = []
        width_scales = []
        for _ in range(n_fields):
            nlen, width, leaf_cnt, _leaf_bytes, is_arr = struct.unpack("<5I", f.read(20))
            names.append(f.read(nlen).decode("utf-8", "ignore"))
            # Mildly scale by log2 of bitwidth / array footprint without drowning 1-bit control cones
            # under 64-bit cycle timestamp counters when per-state op weights are present.
            eff_bits = max(1, width * max(1, min(leaf_cnt, 64))) if is_arr else max(1, width)
            width_scales.append(1.0 + 0.15 * math.log2(eff_bits))
        marg_toggle = struct.unpack(f"<{n_fields}I", f.read(4 * n_fields))
        marg_nz = struct.unpack(f"<{n_fields}I", f.read(4 * n_fields))
    denom = float(max(1, marg_phases))
    live = {}
    for name, wscale, tog, nz in zip(names, width_scales, marg_toggle, marg_nz):
        tr = tog / denom
        # Active toggling states dominate; nonzero-static states get a tiny floor above dead zeros.
        live[name] = wscale * (tr + (0.002 if nz > 0 else 0.0))
    return live


def attribute_single_runtime(dag: dict, cal: dict, state_live: dict[str, float] | None = None):
    islands = int(dag["islands"])
    cal_islands = int(cal.get("logical_islands", islands))
    if cal_islands != islands:
        raise ValueError(
            f"island count mismatch: warmstart-dag has {islands} islands, "
            f"runtime calibration has {cal_islands}"
        )

    # Aggregate task mean ticks per cycle across all windows for each (island, task).
    task_ticks_sum = defaultdict(float)
    task_calls_sum = defaultdict(float)
    lane_ticks_sum = defaultdict(float)
    lane_calls_max = defaultdict(float)
    for rec in cal.get("tasks", ()):
        isl = int(rec["island"])
        tid = int(rec["task"])
        lane = int(rec.get("execution_lane", 0))
        calls = float(rec.get("sampled_calls", 0))
        ticks = float(rec.get("compute_ticks", 0))
        if calls <= 0.0 or ticks < 0.0 or not math.isfinite(ticks):
            continue
        task_ticks_sum[(isl, tid)] += ticks
        task_calls_sum[(isl, tid)] += calls
        lane_ticks_sum[(isl, lane)] += ticks
        if calls > lane_calls_max[(isl, lane)]:
            lane_calls_max[(isl, lane)] = calls

    task_mean = {}
    isl_task_sum = [0.0] * islands
    for key, tsum in task_ticks_sum.items():
        csum = task_calls_sum[key]
        if csum > 0.0:
            mean = tsum / csum
            task_mean[key] = mean
            isl = key[0]
            if 0 <= isl < islands:
                isl_task_sum[isl] += mean

    isl_p1_max = [0.0] * islands
    if "islands" in cal and isinstance(cal["islands"], list) and cal["islands"]:
        for row in cal["islands"]:
            isl = int(row["island"])
            if 0 <= isl < islands:
                val = float(row.get("mean_p1_max", 0.0))
                if math.isfinite(val) and val >= 0.0:
                    isl_p1_max[isl] = val
    else:
        for (isl, lane), tsum in lane_ticks_sum.items():
            calls = lane_calls_max[(isl, lane)]
            if 0 <= isl < islands and calls > 0.0:
                mean = tsum / calls
                if mean > isl_p1_max[isl]:
                    isl_p1_max[isl] = mean

    lanes_per_island = max(1, int(dag.get("lanes_per_island", 1)))
    for isl in range(islands):
        if isl_p1_max[isl] <= 0.0 and isl_task_sum[isl] > 0.0:
            isl_p1_max[isl] = isl_task_sum[isl] / lanes_per_island

    def writer_weight(sym: str, op_wt: float) -> float:
        base = max(1.0, float(op_wt))
        if state_live is not None:
            return base * (state_live.get(sym, 0.0) + 1e-4)
        return base

    # Forward DAG attribution per island weighted by live writer activity & op mass.
    by_island = defaultdict(dict)
    isl_states = defaultdict(set)
    for t in dag.get("tasks", ()):
        isl = int(t["island"])
        tid = int(t["task"])
        wsyms = [str(s) for s in t.get("written_states", ()) if s]
        raw_w = t.get("written_weights", ())
        if len(raw_w) == len(wsyms):
            wwts = [max(1.0, float(x)) for x in raw_w]
        else:
            wwts = [1.0] * len(wsyms)
        rsyms = [str(s) for s in t.get("read_states", ()) if s]
        by_island[isl][tid] = (
            [int(p) for p in t.get("preds", ())],
            list(zip(wsyms, wwts)),
            rsyms,
        )
        isl_states[isl].update(wsyms)

    state_ticks = defaultdict(float)
    for isl, tasks in by_island.items():
        succs = defaultdict(list)
        indeg = {tid: 0 for tid in tasks}
        for tid, (preds, _, _) in tasks.items():
            for p in preds:
                if p in tasks and p != tid:
                    succs[p].append(tid)
                    indeg[tid] += 1

        queue = sorted(tid for tid, d in indeg.items() if d == 0)
        topo = []
        idx = 0
        while idx < len(queue):
            u = queue[idx]
            idx += 1
            topo.append(u)
            for v in succs.get(u, ()):
                indeg[v] -= 1
                if indeg[v] == 0:
                    queue.append(v)
        if len(topo) < len(tasks):
            seen = set(topo)
            topo.extend(sorted(tid for tid in tasks if tid not in seen))

        # Downstream reachable live writer weight (matches P9 activity-weighted propagation).
        can_reach_writer = {}
        down_wt = {}
        for tid in reversed(topo):
            _, writers, _ = tasks[tid]
            w_self = sum(writer_weight(sym, ow) for sym, ow in writers)
            reach = bool(writers)
            dw = w_self
            for v in succs.get(tid, ()):
                if can_reach_writer.get(v, False):
                    reach = True
                    dw += down_wt.get(v, 0.0)
            can_reach_writer[tid] = reach
            down_wt[tid] = dw

        accum = {tid: task_mean.get((isl, tid), 0.0) for tid in tasks}
        sink_accum = {}
        for tid in topo:
            tk = accum.get(tid, 0.0)
            if tk <= 0.0:
                continue
            _, writers, _ = tasks[tid]
            if writers:
                weights = [writer_weight(sym, ow) for sym, ow in writers]
                tot_w = sum(weights)
                if tot_w > 0.0:
                    for (sym, _), wv in zip(writers, weights):
                        state_ticks[sym] += tk * (wv / tot_w)
            else:
                targets = [v for v in succs.get(tid, ()) if can_reach_writer.get(v, False)]
                if targets:
                    tot_dw = sum(down_wt.get(v, 0.0) for v in targets)
                    if tot_dw > 0.0:
                        for v in targets:
                            accum[v] += tk * (down_wt.get(v, 0.0) / tot_dw)
                    else:
                        share = tk / len(targets)
                        for v in targets:
                            accum[v] += share
                else:
                    sink_accum[tid] = tk

        # Attribute sink non-writer tasks to owned read states (or island live states).
        owned_set = isl_states[isl]
        for tid, tk in sink_accum.items():
            _, _, rsyms = tasks[tid]
            owned_r = [s for s in rsyms if s in owned_set]
            cands = owned_r if owned_r else list(owned_set)
            if not cands:
                continue
            weights = [writer_weight(s, 1.0) for s in cands]
            tot_w = sum(weights)
            if tot_w > 0.0:
                for s, wv in zip(cands, weights):
                    state_ticks[s] += tk * (wv / tot_w)

        # Enforce exact per-island tick conservation.
        if owned_set:
            got = sum(state_ticks.get(s, 0.0) for s in owned_set)
            exp = isl_task_sum[isl]
            if got > 1e-9 and exp > 0.0:
                sc = exp / got
                for s in owned_set:
                    if s in state_ticks:
                        state_ticks[s] *= sc

    return isl_p1_max, isl_task_sum, state_ticks


def build_profile(dag_path: Path, weighted_runtimes, output_path: Path, state_traces=None):
    dag = json.loads(dag_path.read_text(encoding="utf-8"))
    if dag.get("schema") != "grhsim-warmstart-dag-v1":
        raise ValueError(f"{dag_path}: unsupported schema {dag.get('schema')!r}")
    islands = int(dag["islands"])
    if not 1 <= islands <= 64:
        raise ValueError(f"{dag_path}: invalid island count {islands}")
    if not 1 <= len(weighted_runtimes) <= 8:
        raise ValueError("warmstart-profile supports between 1 and 8 --runtime inputs")

    weights = [w for _, w in weighted_runtimes]
    w_sum = sum(weights)
    norm_weights = [w / w_sum for w in weights]

    trace_paths = list(state_traces or ())
    if trace_paths and len(trace_paths) not in (1, len(weighted_runtimes)):
        raise ValueError("--state-trace must be provided either once (shared) or once per --runtime workload")
    loaded_live = [load_grhsrc_activity(Path(p)) for p in trace_paths]

    per_wl_p1 = []
    per_wl_sum = []
    per_wl_states = []
    all_states = set()
    for idx, (path, _) in enumerate(weighted_runtimes):
        cal = json.loads(path.read_text(encoding="utf-8"))
        if cal.get("schema") != "grhsim-task-cal-v1":
            raise ValueError(f"{path}: unsupported schema {cal.get('schema')!r}")
        live_map = None
        if loaded_live:
            live_map = loaded_live[0] if len(loaded_live) == 1 else loaded_live[idx]
        p1, tsum, st = attribute_single_runtime(dag, cal, state_live=live_map)
        per_wl_p1.append(p1)
        per_wl_sum.append(tsum)
        per_wl_states.append(st)
        all_states.update(st.keys())

    nw = len(weighted_runtimes)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    lines = [
        "#GrhWarmStartProfile01",
        f"#islands {islands}",
        "#workloads " + str(nw) + " " + " ".join(f"{w:.6f}" for w in norm_weights),
    ]
    for isl in range(islands):
        p1_cols = "\t".join(f"{per_wl_p1[k][isl]:.3f}" for k in range(nw))
        sum_cols = "\t".join(f"{per_wl_sum[k][isl]:.3f}" for k in range(nw))
        lines.append(f"I\t{isl}\t{p1_cols}\t{sum_cols}")
    for sym in sorted(all_states):
        vals = [per_wl_states[k].get(sym, 0.0) for k in range(nw)]
        if max(vals) <= 1e-6:
            continue
        cols = "\t".join(f"{v:.3f}" for v in vals)
        lines.append(f"S\t{sym}\t{cols}")

    output_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return islands, nw, len(all_states)


def run_cli(argv):
    parser = argparse.ArgumentParser(
        prog="grhsim warmstart-profile",
        description="Build a #GrhWarmStartProfile01 TSV from warmstart-dag.json and task calibration JSON(s).",
    )
    parser.add_argument("--dag", required=True, type=Path,
                        help="path to warmstart-dag.json exported by --export-warmstart-meta")
    parser.add_argument("--runtime", action="append", required=True, metavar="PATH[:WEIGHT]",
                        help="task calibration JSON from +grhsim-task-cal=PATH (repeatable, 1..8 workloads)")
    parser.add_argument("--state-trace", action="append", default=[], type=Path, metavar="PATH",
                        help="optional GrhSrc01/GrhSrc02 trace (1 shared or 1 per --runtime) for activity-weighted state attribution")
    parser.add_argument("-o", "--output", required=True, type=Path,
                        help="output #GrhWarmStartProfile01 TSV path")
    args = parser.parse_args(argv)
    if not args.dag.is_file():
        raise ValueError(f"warmstart DAG file not found: {args.dag}")
    for tp in args.state_trace:
        if not tp.is_file():
            raise ValueError(f"state trace file not found: {tp}")
    dag_mode = int(json.loads(args.dag.read_text(encoding="utf-8")).get("mode", 0))
    weighted = [parse_weighted_path(spec, dag_mode=dag_mode) for spec in args.runtime]
    islands, nw, nstates = build_profile(args.dag, weighted, args.output, state_traces=args.state_trace)
    print(f"grhsim: wrote {args.output} ({islands} islands, {nw} workload(s), {nstates} attributed states)",
          file=sys.stderr)
