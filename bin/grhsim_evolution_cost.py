"""Attribute task timings to Evolution state costs."""
from collections import defaultdict
import math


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

        # Stop at the first writers. A reconvergent path must not give the
        # same writer another vote, even through a chain of diamonds.
        first_writers = {}
        writer_weights = {}
        writer_totals = {}
        for tid in reversed(topo):
            _, writers, _ = tasks[tid]
            if writers:
                first_writers[tid] = {tid}
                writer_weights[tid] = [(sym, writer_weight(sym, ow)) for sym, ow in writers]
                writer_totals[tid] = sum(w for _, w in writer_weights[tid])
            else:
                reachable = set()
                for v in succs.get(tid, ()):
                    reachable.update(first_writers.get(v, ()))
                first_writers[tid] = reachable

        writer_ticks = defaultdict(float)
        sink_accum = {}
        for tid in topo:
            tk = task_mean.get((isl, tid), 0.0)
            if tk <= 0.0:
                continue
            targets = first_writers[tid]
            if not targets:
                sink_accum[tid] = tk
                continue
            total = math.fsum(writer_totals[v] for v in targets)
            for v in targets:
                writer_ticks[v] += tk * (writer_totals[v] / total)

        for tid, tk in writer_ticks.items():
            for sym, weight in writer_weights[tid]:
                state_ticks[sym] += tk * (weight / writer_totals[tid])

        # Attribute sink non-writer tasks to owned read states (or island live states).
        owned_set = isl_states[isl]
        for tid, tk in sink_accum.items():
            _, _, rsyms = tasks[tid]
            owned_r = [s for s in rsyms if s in owned_set]
            cands = owned_r if owned_r else sorted(owned_set)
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
