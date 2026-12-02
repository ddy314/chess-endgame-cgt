"""Compare pinned Stockfish releases under an exact completed-iteration node cap."""

import argparse
import gzip
import json
from collections import Counter, defaultdict
from concurrent.futures import ProcessPoolExecutor
from itertools import batched
from multiprocessing import get_context
from pathlib import Path

import chess
import numpy as np
import validate as v
from expansion import init, pair_key
from node_search import Case, Engine, make_case, summarize
from path_search import BUDGETS, select_cases
from summarize import write

MODERN = ("nn-c288c895ea92.nnue", "nn-37f18f62d772.nnue")
COHORTS = {
    "2ply_pawn_defended_fork_5p": "defended_fork_5p",
    "2ply_pawn_defended_skewer_5p": "defended_skewer_5p",
}


def larger_cases(root):
    init(root)
    result = []
    seen = set()
    work = root / "manuscript"
    with gzip.open(work / "unified_search_samples.json.gz", "rt") as f:
        samples = json.load(f)
    for name, cohort in COHORTS.items():
        for row in samples[name]:
            key = pair_key(row["fen"], ())[0]
            if key not in seen:
                result.append(make_case(cohort, row["group"], row["fen"], row["moves"], pieces=5))
                seen.add(key)

    groups = defaultdict(list)
    with gzip.open(work / "expansion/pairs.jsonl.gz", "rt") as f:
        for panel, _, _, group, fen, moves, wdl, flags in map(json.loads, f):
            if panel not in {"5p_enriched", "6p_enriched"} or v.sign(wdl[0]) == v.sign(wdl[1]):
                continue
            bad = int(wdl[1] > wdl[0])
            if flags[bad][1] < flags[1 - bad][1]:
                groups[panel].append((group, fen, (moves[bad], moves[1 - bad])))

    rng = np.random.default_rng(31055)
    for panel, items in sorted(groups.items()):
        cohort = f"counter_promotion_{panel[:2]}"
        size = 0
        for i in rng.permutation(len(items)):
            group, fen, pair = items[i]
            key = pair_key(fen, ())[0]
            if key in seen:
                continue
            board = chess.Board(fen)
            board.halfmove_clock = 0
            outcomes = []
            for move in pair:
                board.push_uci(move)
                outcomes.append(v.tb.probe_wdl(board))
                board.pop()
            assert outcomes[0] > outcomes[1] and all(x in {-2, 0, 2} for x in outcomes)
            result.append(Case(cohort, group, board.fen(), pair, frozenset(), None))
            seen.add(key)
            size += 1
            if size == 768:
                break
    return result


def run(job):
    binary, mode, rows = job
    modern = MODERN if mode == "sf18" else ()
    with Engine(binary, modern_networks=modern) as engine:
        result = []
        for i, case in rows:
            for scope in (("full", "pair") if case.optimal else ("pair",)):
                for budget in BUDGETS:
                    evaluation, _, _ = engine.go(case, budget, scope)
                    result.append((i, scope, budget, mode, evaluation))
        return result


def check_parity(root, work, cases):
    with Engine(root / "clean-sf18/src/stockfish", audited=False, modern_networks=MODERN) as clean, \
         Engine(work / "sf18/src/stockfish", modern_networks=MODERN) as audited:
        for case in cases[::73]:
            scope = "full" if case.optimal else "pair"
            for budget in (128, 1024):
                best, pv, _ = clean.go(case, budget, scope)
                result, audit_pv, _ = audited.go(case, budget, scope)
                assert (result[0], audit_pv) == (best, pv), (case, budget, pv, audit_pv)
    print("Stockfish 18 native parity verified", flush=True)


def main(root, out, workers):
    work = root / "node-search"
    cases = [r.case for r in select_cases(root)]
    n4 = len(cases)
    cases.extend(larger_cases(root))
    print(Counter(c.cohort for c in cases), flush=True)
    check_parity(root, work, cases)
    with gzip.open(work / "pathways/observations.json.gz", "rt") as f:
        observations = [r for r in json.load(f) if r[3] == "native"]
    assert len(observations) == n4 * len(BUDGETS) * 2
    jobs = [(work / "sf18/src/stockfish", "sf18", rows)
            for rows in batched(enumerate(cases), 128)]
    jobs += [(work / "sf141/src/stockfish", "native", rows)
             for rows in batched(enumerate(cases[n4:], n4), 128)]
    with ProcessPoolExecutor(workers, mp_context=get_context("fork")) as pool:
        for chunk in pool.map(run, jobs):
            observations.extend(chunk)
            print(len(observations), "combined observations", flush=True)
    keys = [tuple(r[:4]) for r in observations]
    expected = sum(2 if c.optimal else 1 for c in cases) * len(BUDGETS) * 2
    assert len(keys) == len(set(keys)) == expected
    write(out / "search-releases.csv", summarize(cases, observations))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("results", type=Path)
    parser.add_argument("--workers", type=int, default=8)
    args = parser.parse_args()
    main(args.root.resolve(), args.results.resolve(), args.workers)
