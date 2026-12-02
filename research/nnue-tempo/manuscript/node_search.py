"""Measure tablebase-optimal root decisions under paired native search budgets."""

import argparse
import csv
import gzip
import json
import random
import struct
import subprocess
from collections import Counter
from concurrent.futures import ProcessPoolExecutor
from contextlib import ExitStack
from dataclasses import dataclass
from hashlib import sha256
from itertools import batched
from multiprocessing import get_context
from pathlib import Path

import chess
import numpy as np
import validate as v
from expansion import bootstrap, init, pair_key
from expansion_root import sample
from summarize import write
from tactical import FORK
from unified_tactics import fork_channels

BUDGETS = (64, 256, 1024, 4096)
NETWORK = "nn-13406b1dcbe0.nnue"
MODES = ("native", "fork", "control", "no_rfp", "fork_no_rfp")
SYNTHETIC = {
    "2ply_rook_fork_4p": "fork",
    "1ply_pinned_phantom_fork_4p": "pinned",
    "2ply_bishop_skewer_4p": "skewer",
}


@dataclass
class Case:
    cohort: str
    group: int
    fen: str
    pair: tuple
    optimal: frozenset
    static_credit: float | None


def make_case(cohort, group, fen, pair=(), credit=None, *, pieces=4):
    board = chess.Board(fen)
    board.halfmove_clock = 0
    assert board.is_valid() and board.turn == chess.WHITE and len(board.piece_map()) == pieces
    labels = {}
    for move in tuple(board.legal_moves):
        board.push(move)
        child_wdl = v.tb.probe_wdl(board)
        board.pop()
        assert child_wdl in {-2, 0, 2}
        labels[move.uci()] = -child_wdl
    best = max(labels.values())
    assert best == v.tb.probe_wdl(board)
    if pair:
        assert labels[pair[0]] < labels[pair[1]], (fen, pair, labels)
    return Case(cohort, group, board.fen(), tuple(pair),
                frozenset(m for m, wd in labels.items() if wd == best), credit)


def cases(root):
    init(root)
    with gzip.open(root / "manuscript/unified_search_samples.json.gz", "rt") as stream:
        samples = json.load(stream)
    seen = set()
    selected = []

    def add(cohort, rows, cap=384):
        count = 0
        for group, fen, pair, credit in rows:
            key = pair_key(fen, ())[0]
            if key in seen:
                continue
            selected.append(make_case(cohort, group, fen, pair, credit))
            seen.add(key)
            count += 1
            if count == cap:
                break

    for name, cohort in SYNTHETIC.items():
        add(cohort, ((r["group"], r["fen"], r["moves"], r["static_sf141"])
                     for r in samples[name]))

    work = root / "manuscript/expansion"
    with gzip.open(work / "pairs.jsonl.gz", "rt") as stream:
        captures = []
        for panel, _, _, group, fen, moves, wdl, flags in map(json.loads, stream):
            if panel != "4p_enriched" or v.sign(wdl[0]) == v.sign(wdl[1]):
                continue
            bad = int(wdl[1] > wdl[0])
            if flags[bad][1] > flags[1 - bad][1]:
                captures.append((group, fen, (moves[bad], moves[1 - bad]), None))
    random.Random(28967).shuffle(captures)
    add("capture", captures)
    for panel, rows in sample(work).items():
        add(panel, ((group, fen, (), None) for group, fen, _ in rows), cap=768)
    return selected


def make_networks(root, out, work):
    from network import Network

    net = Network(root)
    targets, controls = fork_channels(root, out, net)
    assert len(targets) == len(controls) == 8 and set(targets).isdisjoint(controls)
    data = (root / "clean-sf141/src" / NETWORK).read_bytes()
    assert sha256(data).hexdigest().startswith("13406b1dcbe0")
    stack_size = 4 + 32 + 8 * 2048 + 128 + 1024 + 4 + 32
    start = len(data) - 8 * stack_size + 4 + 32
    for label, inputs in (("fork", targets), ("control", controls)):
        altered = bytearray(data)
        for unit in FORK:
            for channel in inputs:
                ix = start + unit * 2048 + channel
                assert struct.unpack_from("b", data, ix)[0] == net.w1[unit, channel]
                altered[ix] = 0
        (work / f"{label}.nnue").write_bytes(altered)
        print(label, inputs, sha256(altered).hexdigest(), flush=True)


class Engine:
    def __init__(self, binary, *, audited=True, modern_networks=()):
        self.audited = audited
        self.network = NETWORK
        self.modern_networks = frozenset(modern_networks)
        self.proc = subprocess.Popen(
            [binary], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
        )

    def send(self, *commands):
        self.proc.stdin.write("\n".join(commands) + "\n")
        self.proc.stdin.flush()

    def until(self, prefix):
        for line in self.proc.stdout:
            if line.startswith(prefix):
                return
        raise RuntimeError(f"Stockfish exited before {prefix}")

    def __enter__(self):
        self.send("uci")
        self.until("uciok")
        self.send("setoption name Threads value 1", "setoption name Hash value 8",
                  "setoption name MultiPV value 1", "setoption name SyzygyProbeLimit value 0")
        return self

    def __exit__(self, *_):
        if self.proc.poll() is None:
            self.send("quit")
        self.proc.communicate(timeout=10)

    def load_network(self, path):
        self.network = str(path)
        self.send(f"setoption name EvalFile value {self.network}")

    def go(self, case, budget, scope, *, trace=False, skip=0, history=None):
        command = f"go nodes {budget}"
        optimal = case.optimal
        if scope == "pair":
            command += " searchmoves " + " ".join(case.pair)
            optimal = {case.pair[1]}
        board = chess.Board(case.fen)
        legal = {m.uci() for m in board.legal_moves} if scope == "full" else set(case.pair)
        if self.audited and not self.modern_networks:
            self.send(f"setoption name Audit Trace Cutoffs value {str(trace).lower()}",
                      f"setoption name Audit Skip Cutoff value {skip}")
        self.send("ucinewgame", "isready")
        self.until("readyok")
        self.send("position fen " + case.fen, command)
        first = None
        in_budget = None
        end = None
        events = []
        last_uci = None
        networks_verified = set()
        for line in self.proc.stdout:
            fields = line.split()
            if line.startswith("info depth "):
                if "tbhits" in fields:
                    assert int(fields[fields.index("tbhits") + 1]) == 0
                if "pv" in fields and "nodes" in fields:
                    last_uci = (int(fields[1 + fields.index("nodes")]),
                                fields[1 + fields.index("pv")])
            elif line.startswith("info string NNUE evaluation using "):
                if self.modern_networks:
                    networks_verified.add(Path(fields[5]).name)
                else:
                    assert line.strip() == f"info string NNUE evaluation using {self.network} enabled"
                    networks_verified.add(self.network)
            elif line.startswith("info string audit iteration "):
                _, nodes, move = fields[4:]
                assert move in legal
                if int(nodes) <= budget:
                    if history is not None:
                        history.append((int(nodes), move))
                    in_budget = move
                    if first is None and move in optimal:
                        first = int(nodes)
            elif line.startswith("info string audit cutoff "):
                events.append(fields[4:])
            elif line.startswith("info string audit end "):
                end = tuple(map(int, fields[4:]))
            elif line.startswith("bestmove "):
                move = fields[1]
                expected = self.modern_networks or {self.network}
                assert networks_verified == expected and move in legal, (case, budget, move)
                if end is None:
                    assert last_uci is not None
                    return move, last_uci, None
                nodes, cutoffs, skipped = end
                assert first is None or first <= nodes
                if trace:
                    assert cutoffs == len(events)
                result = (move, move in optimal, first, nodes, cutoffs, skipped,
                          in_budget in optimal, in_budget)
                return result, last_uci, events
        raise RuntimeError(f"Stockfish exited while searching {case.fen}")


def run_batch(job):
    work, rows = job
    with ExitStack() as stack:
        binary = work / "sf141/src/stockfish"
        engines = {name: stack.enter_context(Engine(binary)) for name in MODES}
        for name, engine in engines.items():
            if name.startswith("fork") or name == "control":
                label = "fork" if name.startswith("fork") else name
                engine.load_network(work / (label + ".nnue"))
            if name.endswith("no_rfp"):
                engine.send("setoption name Audit Reverse Futility value false")
        return [
            (index, scope, budget, name, engine.go(case, budget, scope)[0])
            for index, case in rows
            for scope in (("full", "pair") if case.pair else ("full",))
            for budget in BUDGETS
            for name, engine in engines.items()
        ]


def verify(root, work, selected):
    with Engine(root / "clean-sf141/src/stockfish", audited=False) as original, \
         Engine(work / "sf141/src/stockfish") as audited:
        for case in selected[::23]:
            for budget in (64, 1024):
                clean_best, clean_pv, _ = original.go(case, budget, "full")
                result, audit_pv, _ = audited.go(case, budget, "full")
                assert (result[0], audit_pv) == (clean_best, clean_pv), (case, budget)
    print("native parity verified", flush=True)


def summarize(selected, observations):
    by_cell = {}
    for index, scope, budget, mode, observation in observations:
        by_cell.setdefault((selected[index].cohort, scope, budget, mode), {})[index] = observation
    rows = []
    for (cohort, scope, budget, mode), by_index in by_cell.items():
        native = by_cell[cohort, scope, budget, "native"]
        groups = [selected[i].group for i in by_index]
        data = list(by_index.values())
        success = np.array([r[1] for r in data], dtype=int)
        base = np.array([native[i][1] for i in by_index], dtype=int)
        contrast = success - base
        capped = np.array([r[6] for r in data], dtype=int)
        capped_base = np.array([native[i][6] for i in by_index], dtype=int)
        capped_lo, capped_hi = bootstrap(groups, capped - capped_base)
        values = bootstrap(groups, contrast)
        first = np.array([r[2] if r[2] is not None else budget for r in data])
        found = sum(r[2] is not None for r in data)
        nodes = np.array([r[3] for r in data])
        costs = np.minimum(first, budget)
        native_costs = np.array([min(native[i][2] or budget, budget) for i in by_index])
        clo, chi = bootstrap(groups, costs - native_costs)
        rows.append({
            "cohort": cohort, "scope": scope, "budget": budget, "mode": mode,
            "n": len(data), "clusters": len(set(groups)), "optimal": success.mean(),
            "gain": contrast.mean(), "lower": values[0], "upper": values[1],
            "capped_optimal": capped.mean(), "capped_gain": (capped - capped_base).mean(),
            "capped_lower": capped_lo, "capped_upper": capped_hi,
            "capped_abstentions": sum(r[7] is None for r in data),
            "capped_rescued": int(((capped - capped_base) == 1).sum()),
            "capped_harmed": int(((capped - capped_base) == -1).sum()),
            "rescued": int((contrast == 1).sum()), "harmed": int((contrast == -1).sum()),
            "found": found, "mean_capped_first_nodes": costs.mean(),
            "first_nodes_gain": (costs - native_costs).mean(),
            "first_nodes_lower": clo, "first_nodes_upper": chi,
            "median_actual_nodes": np.median(nodes),
            "min_actual_nodes": nodes.min(), "max_actual_nodes": nodes.max(),
            "mean_cutoff_candidates": np.mean([r[4] for r in data]),
            "mean_skipped": np.mean([r[5] for r in data]),
        })
    return rows


def static_strata(selected, observations):
    grouped = {}
    for index, scope, budget, mode, result in observations:
        case = selected[index]
        if scope == "pair" and mode == "native" and case.static_credit is not None:
            key = (case.cohort, budget, case.static_credit)
            grouped.setdefault(key, []).append(result)
    rows = []
    for (cohort, budget, credit), data in sorted(grouped.items()):
        rows.append({
            "cohort": cohort, "budget": budget, "static_credit": credit, "n": len(data),
            "optimal": np.mean([r[1] for r in data]),
            "capped_optimal": np.mean([r[6] for r in data]),
            "found": sum(r[2] is not None for r in data),
            "mean_capped_first_nodes": np.mean([min(r[2] or budget, budget) for r in data]),
        })
    return rows


def pathway_contrasts(selected, observations):
    grouped = {}
    for index, scope, budget, mode, result in observations:
        key = (selected[index].cohort, scope, budget)
        grouped.setdefault(key, {}).setdefault(mode, {})[index] = (
            int(result[1]), int(result[6]), result[2] or budget,
        )
    rows = []
    for (cohort, scope, budget), data in sorted(grouped.items()):
        indices = list(data["native"])
        scores = {name: np.array([v[i] for i in indices]) for name, v in data.items()}
        groups = [selected[i].group for i in indices]
        fork_delta = scores["fork"] - scores["native"]
        pruned_delta = scores["fork_no_rfp"] - scores["no_rfp"]
        for label, effect in (
            ("fork_vs_control", scores["fork"] - scores["control"]),
            ("fork_rfp_interaction", pruned_delta - fork_delta),
        ):
            for label_metric, values in zip(("bestmove", "last_completed", "capped_first_nodes"), effect.T):
                lo, hi = bootstrap(groups, values)
                rows.append({
                    "cohort": cohort, "scope": scope, "budget": budget, "contrast": label,
                    "metric": label_metric, "n": len(indices), "gain": values.mean(),
                    "lower": lo, "upper": hi,
                })
    return rows


def cutoff_witnesses(work, selected, observations):
    budget = 1024
    paired = {}
    for index, scope, limit, mode, result in observations:
        if scope == "full" and limit == budget and mode in {"native", "no_rfp"}:
            paired.setdefault(index, {})[mode] = result
    candidates = [
        index for index, data in paired.items()
        if data["no_rfp"][1] and not data["native"][1]
    ]
    rows = []
    counters = Counter()
    with Engine(work / "sf141/src/stockfish") as engine:
        for index in candidates:
            case = selected[index]
            base, _, events = engine.go(case, budget, "full", trace=True)
            assert base == tuple(paired[index]["native"])
            # Replay high static evaluations first, then by native event order.
            eligible = []
            for event in events:
                _, _, root_move, ply, _, _, static, beta, margin, _, *fen = event
                if root_move not in case.optimal or int(ply) % 2 == 0:
                    continue
                if int(static) - int(margin) < int(beta):
                    continue
                node = chess.Board(" ".join(fen))
                if v.tb.probe_wdl(node) == -2:
                    eligible.append((event, node.fen()))
            counters["eligible_events"] += len(eligible)
            eligible.sort(key=lambda candidate: -int(candidate[0][6]))
            for event, node in eligible[:8]:
                counters["replayed_events"] += 1
                seq, at, root_move, ply, depth, used, static, beta, margin, _, *fen = event
                changed, _, replay = engine.go(case, budget, "full", trace=True, skip=int(seq))
                assert changed[5] == 1
                assert events[:int(seq) - 1] == replay[:int(seq) - 1]
                assert replay[int(seq) - 1][:9] == event[:9]
                assert replay[int(seq) - 1][9] == "1" and replay[int(seq) - 1][10:] == fen
                if not changed[1]:
                    continue
                rows.append({
                    "cohort": case.cohort, "budget": budget, "fen": case.fen,
                    "native_move": base[0], "replay_move": changed[0],
                    "optimal_moves": " ".join(sorted(case.optimal)),
                    "cutoff": int(seq), "at_nodes": int(at), "cutoff_root_move": root_move,
                    "ply": int(ply), "depth": int(depth), "used_eval": int(used),
                    "static_eval": int(static), "beta": int(beta), "margin": int(margin),
                    "cutoff_wdl": -2, "cutoff_fen": node,
                    "native_nodes": base[3], "replay_nodes": changed[3],
                    "native_capped_move": base[7], "replay_capped_move": changed[7],
                    "capped_rescue": int(changed[6] and not base[6]),
                })
    print(f"cutoff screen: {len(candidates)} candidate roots, {counters['eligible_events']} "
          f"eligible events, {counters['replayed_events']} replays, {len(rows)} single-cutoff rescues", flush=True)
    summary = {
        "budget": budget, "candidate_roots": len(candidates),
        "eligible_events": counters["eligible_events"],
        "replayed_events": counters["replayed_events"], "rescued_events": len(rows),
        "rescued_roots": len({r["fen"] for r in rows}),
        "capped_rescued_events": sum(r["capped_rescue"] for r in rows),
    }
    return summary, rows


def main(root, out, workers, summarize_only):
    work = root / "node-search"
    selected = cases(root)
    print("cohorts", Counter(c.cohort for c in selected), flush=True)
    cache = work / "search-observations.json.gz"
    if summarize_only:
        with gzip.open(cache, "rt") as stream:
            observations = json.load(stream)
    else:
        make_networks(root, out, work)
        verify(root, work, selected)
        jobs = [(work, batch) for batch in batched(enumerate(selected), 64)]
        observations = []
        with ProcessPoolExecutor(workers, mp_context=get_context("fork")) as pool:
            for batch in pool.map(run_batch, jobs):
                observations.extend(batch)
                print(f"{len(observations)} searches", flush=True)
        with gzip.open(cache, "wt") as stream:
            json.dump(observations, stream)
    write(out / "search-node-budgets.csv", summarize(selected, observations))
    write(out / "search-static-strata.csv", static_strata(selected, observations))
    write(out / "search-pathway-contrasts.csv", pathway_contrasts(selected, observations))
    screen, witnesses = cutoff_witnesses(work, selected, observations)
    write(out / "search-cutoff-screen.csv", [screen])
    if witnesses:
        write(out / "search-cutoff-witnesses.csv", witnesses)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("results", type=Path)
    parser.add_argument("--workers", type=int, default=6)
    parser.add_argument("--summarize-only", action="store_true")
    args = parser.parse_args()
    main(args.root.resolve(), args.results.resolve(), args.workers, args.summarize_only)
