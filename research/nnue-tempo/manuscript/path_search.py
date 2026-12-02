"""Test promotion and skewer pathways inside full and two-move Stockfish search."""

import argparse
import csv
import gzip
import json
import struct
from collections import Counter, defaultdict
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
from capture_regimes import regime_tag
from cohorts import orbit
from effects import batches, delta
from expansion import bootstrap, init, pair_key
from network import Network, credit, trunc
from node_search import Case, Engine, NETWORK, make_case, summarize, verify
from promotion import load as promotion_panels
from promotion_errors import labels as promotion_labels
from promotion_geometry import relation
from study import check_native
from summarize import write
from tactical import load as tactical_panel
from unified_tactics import rows_4p_to_pairs

BUDGETS = (128, 512, 1024, 4096)
MODES = ("native", "target", "control")
STACK_BYTES = 4 + 32 + 8 * 2048 + 128 + 1024 + 4 + 32


@dataclass
class Entry:
    case: Case
    family: str
    coordinates: tuple
    white: int
    black: int
    link: str = ""


def promotion_family(row):
    w, _, y = row[:3]
    return f"file-{chess.FILE_NAMES[(y ^ (7 if w % 8 < 4 else 0)) % 8]}"


def entry(cohort, coords, a, b, *, group=None, link=""):
    [(orbit_id, fen, pair)] = rows_4p_to_pairs(np.array([coords]), a, b)
    case = make_case(cohort, orbit_id if group is None else group, fen, pair)
    family = promotion_family(coords) if b == chess.PAWN else "skewer"
    return Entry(case, family, tuple(coords), a, b, link)


def promo_label(job):
    a, coords = job
    cap, push, _ = promotion_labels(job)
    w, k, y, h, l, _ = coords
    geometry = regime_tag(relation(a, h, y - 8, w, k), relation(a, l, y - 8, w, k))
    if push and not cap:
        return ("straight", a, coords)
    if cap and not push and geometry in {"H_clr_L_off", "H_clr_L_clr"}:
        return ("capture_off" if geometry.endswith("off") else "capture_clear", a, coords)
    return None


def select_cases(root):
    init(root)
    rng = np.random.default_rng(20936)
    entries = []
    seen = set()
    counts = Counter()

    def add(record, limit):
        case = record.case
        key = pair_key(case.fen, ())[0]
        if key not in seen and counts[case.cohort] < limit:
            entries.append(record)
            seen.add(key)
            counts[case.cohort] += 1

    jobs = [(a, r.tolist()) for cells in promotion_panels(root, "validation").values()
            for a, rows in cells for r in rows]
    jobs = [jobs[i] for i in rng.permutation(len(jobs))]
    with ProcessPoolExecutor(8, mp_context=get_context("fork")) as pool:
        for item in pool.map(promo_label, jobs, chunksize=96):
            if item is not None:
                cohort, a, coords = item
                if counts[cohort] < 1536:
                    add(entry(cohort, coords, a, chess.PAWN), 1536)

    work = root / "manuscript/expansion"
    archives = [work / "pairs.jsonl.gz", *sorted(work.glob("2014-*.jsonl.gz"))]
    game_index = {}
    for archive in archives:
        with gzip.open(archive, "rt") as f:
            for panel, _, a, gid, fen, moves, wdl, flags in map(json.loads, f):
                if panel != "games_4p_exposed" or v.sign(wdl[0]) == v.sign(wdl[1]):
                    continue
                if gid in game_index:
                    continue
                board = chess.Board(fen)
                pawn = board.pieces(chess.PAWN, chess.BLACK)
                if len(pawn) != 1 or chess.square_rank(next(iter(pawn))) != 1:
                    continue
                h = int(wdl[1] > wdl[0])
                first, second = [chess.Move.from_uci(moves[i]) for i in (h, 1 - h)]
                if first.from_square != second.from_square or flags[h][1] <= flags[1-h][1]:
                    continue
                w, k, y = board.king(chess.WHITE), board.king(chess.BLACK), next(iter(pawn))
                x, z = first.to_square, second.to_square
                if regime_tag(relation(a, x, y - 8, w, k), relation(a, z, y - 8, w, k)) != "H_clr_L_off":
                    continue
                key = pair_key(fen, ())[0]
                if key in seen:
                    continue
                coords = (w, k, y, x, z, first.from_square)
                game_index[gid] = len(game_index)
                add(entry("game_capture_off", coords, a, chess.PAWN,
                          group=game_index[gid]), 4096)

    matched = tactical_panel(root, "validation", chess.BISHOP, chess.ROOK)
    for i in rng.permutation(len(matched)):
        if counts["matched_bishop"] == 1536:
            break
        row = matched[i]
        records = [entry(label, row, a, chess.ROOK, link=str(i))
                   for a, label in ((chess.BISHOP, "matched_bishop"),
                                    (chess.QUEEN, "matched_queen"))]
        if all(pair_key(r.case.fen, ())[0] not in seen for r in records):
            for record in records:
                add(record, 1536)

    for a, label in ((chess.BISHOP, "transfer_bishop"), (chess.QUEEN, "transfer_queen")):
        rows = tactical_panel(root, "transfer", a, chess.ROOK)
        for i in rng.permutation(len(rows)):
            add(entry(label, rows[i], a, chess.ROOK), 1536)
            if counts[label] == 1536:
                break
    return sorted(entries, key=lambda r: r.family)


def mean_activations(net, root):
    profiles = {}
    for f, items in promotion_panels(root, "discovery").items():
        total = np.zeros(2048)
        count = 0
        for a, rows in items:
            raw, _, _ = net.encode(rows, a, chess.PAWN)
            total += raw.clip(0, 127).sum((0, 1))
            count += 2 * len(rows)
        profiles[f"file-{chess.FILE_NAMES[f]}"] = total / count

    rows = tactical_panel(root, "discovery", chess.BISHOP, chess.ROOK)
    total = np.zeros(32)
    activity = np.zeros(32)
    for part in batches(rows):
        raw, ps, _ = net.encode(part, chess.BISHOP, chess.ROOK)
        h2 = net.forward(raw, ps)["h2"]
        total += h2.sum((0, 1))
        activity += (abs(delta(h2)) * abs(net.out)).sum(0)
    choices = [i for i in range(32) if i != 2 and net.out[i] != 0]
    control = min(choices, key=lambda i: (abs(activity[i] - activity[2]), i))
    return profiles, total / (2 * len(rows)), control, activity / len(rows)


def make_networks(root, out, work, net):
    data = (root / "clean-sf141/src" / NETWORK).read_bytes()
    assert sha256(data).hexdigest().startswith("13406b1dcbe0")
    offset = len(data) - 8 * STACK_BYTES + 4
    as_i32 = lambda offset, count: np.frombuffer(data, "<i4", count, offset)
    assert np.array_equal(as_i32(offset, 8), net.b1)
    assert np.array_equal(np.frombuffer(data, "i1", 8 * 2048, offset + 32)
                          .reshape(8, 2048), net.w1)
    end = offset + STACK_BYTES - 4
    assert as_i32(end - 36, 1)[0] == net.offset[0]
    assert np.array_equal(np.frombuffer(data, "i1", 32, end - 32), net.out)

    profiles, h2_mean, control, h2_activity = mean_activations(net, root)
    params = {}
    with (out / "promotion.csv").open() as f:
        for row in csv.DictReader(f):
            kind = {"first_four": "target", "activity_four": "control"}.get(row["intervention"])
            if kind:
                family = "file-" + row["file"]
                ids = tuple(map(int, row["ft"].split()))
                params[family, kind] = (ids, np.rint(profiles[family][list(ids)]).astype(int))
    for kind, unit in (("target", 2), ("control", control)):
        params["skewer", kind] = ((unit,), np.rint([h2_mean[unit]]).astype(int))

    meta = []
    for (family, kind), (ids, means) in params.items():
        altered = bytearray(data)
        if family == "skewer":
            [unit] = ids
            struct.pack_into("<i", altered, end - 36, int(net.offset[0] + net.out[unit] * means[0]))
            altered[end - 32 + unit] = 0
        else:
            biases = (net.b1 + net.w1[:, ids] @ means).astype(int)
            struct.pack_into("<8i", altered, offset, *biases)
            for u in range(8):
                for i in ids:
                    altered[offset + 32 + u * 2048 + i] = 0
        assert altered[:offset] == data[:offset] and altered[end:] == data[end:]
        path = work / f"{family}-{kind}.nnue"
        path.write_bytes(altered)
        meta.append({"family": family, "mode": kind, "units": " ".join(map(str, ids)),
                     "clamp": " ".join(map(str, means)),
                     "discovery_weighted_activity": h2_activity[ids[0]] if family == "skewer" else ""})
    write(out / "search-path-clamps.csv", meta)
    return params


def static_checks(net, entries, params):
    result = {}
    grouped = defaultdict(list)
    for i, r in enumerate(entries):
        grouped[r.family, r.white, r.black].append((i, r.coordinates))
    for (family, a, b), rows in grouped.items():
        for chunk in batched(rows, 512):
            ix, coordinates = zip(*chunk)
            raw, ps, _ = net.encode(np.array(coordinates), a, b)
            trace = net.forward(raw, ps)
            check_native(a, b, np.array(coordinates), trace)
            scores = {"native": trace["score"]}
            for kind in ("target", "control"):
                ids, means = params[family, kind]
                if family == "skewer":
                    adjusted = trace["pos"] + ((means - trace["h2"][..., ids]) @ net.out[list(ids)])
                    scores[kind] = trunc(adjusted + ps, 16)
                else:
                    features = raw.clip(0, 127)
                    features[..., ids] = means
                    scores[kind] = net.forward(features, ps)["score"]
            for i, *cs in zip(ix, *(credit(delta(x)) for x in scores.values())):
                result[i] = dict(zip(MODES, cs))
    return result


def run_batch(job):
    work, family, rows = job
    with ExitStack() as stack:
        binary = work.parent / "sf141/src/stockfish"
        engines = {mode: stack.enter_context(Engine(binary)) for mode in MODES}
        for mode in ("target", "control"):
            engines[mode].load_network(work / f"{family}-{mode}.nnue")
        return [(i, scope, budget, mode, engine.go(case, budget, scope)[0])
                for i, case in rows for scope in ("full", "pair")
                for budget in BUDGETS for mode, engine in engines.items()]


def effects(entries, observations, static):
    cells = defaultdict(dict)
    for i, scope, budget, mode, r in observations:
        cells[scope, budget, mode][i] = (int(r[6]), r[2] or budget)
    for mode in MODES:
        cells["static", 0, mode] = {i: [x[mode]] for i, x in static.items()}

    cohorts = defaultdict(list)
    for i, r in enumerate(entries):
        cohorts[r.case.cohort].append(i)

    def row(cohort, scope, budget, metric, group, effect, comparison):
        lo, hi = bootstrap(group, effect)
        return dict(cohort=cohort, scope=scope, budget=budget, metric=metric,
                    comparison=comparison, n=len(effect), clusters=len(set(group)),
                    effect=effect.mean(), lower=lo, upper=hi)

    rows = []
    matched = {entries[i].link: i for i in cohorts["matched_queen"]}
    keys = sorted({k[:2] for k in cells})
    for scope, budget in keys:
        for cohort, ix in cohorts.items():
            metrics = ("credit",) if scope == "static" else ("optimal", "first_nodes")
            group = [entries[i].case.group for i in ix]
            values = {mode: np.array([cells[scope, budget, mode][i] for i in ix]) for mode in MODES}
            for col, metric in enumerate(metrics):
                for control in ("native", "control"):
                    effect = (values["target"] - values[control])[:, col]
                    rows.append(row(cohort, scope, budget, metric, group, effect, control))
                if cohort == "matched_bishop":
                    other = [matched[entries[i].link] for i in ix]
                    queen = np.array([cells[scope, budget, "target"][i][col] -
                                      cells[scope, budget, "control"][i][col] for i in other])
                    contrast = (values["target"] - values["control"])[:, col] - queen
                    rows.append(row("bishop_minus_queen", scope, budget, metric,
                                    group, contrast, "control"))
    return rows


def witness(work, entries, observations, static):
    budget = 1024
    games = {i for i, r in enumerate(entries) if r.case.cohort == "game_capture_off"}
    cells = defaultdict(dict)
    for i, scope, cap, mode, result in observations:
        if i in games and cap == budget:
            cells[i][scope, mode] = result

    candidates = []
    for i, results in cells.items():
        native, target, control = (results["full", mode][2] for mode in MODES)
        case = entries[i].case
        if (static[i]["native"] == 0 and static[i]["target"] == 1
            and case.pair[1] in case.optimal and all(x is not None for x in (native, target, control))
            and target > max(native, control)
            and results["pair", "native"][2] == results["pair", "target"][2] is not None):
            candidates.append((target - max(native, control), i))
    if not candidates:
        return []

    _, i = max(candidates)
    record = entries[i]
    case = record.case
    rows = []
    for mode in MODES:
        with Engine(work.parent / "sf141/src/stockfish") as engine:
            if mode != "native":
                engine.load_network(work / f"{record.family}-{mode}.nnue")
            for scope in ("full", "pair"):
                history = []
                observed, _, _ = engine.go(case, budget, scope, history=history)
                assert observed == tuple(cells[i][scope, mode])
                rows.append({
                    "fen": case.fen, "file": record.family, "mode": mode, "scope": scope,
                    "budget": budget, "static_credit": static[i][mode],
                    "weaker_move": case.pair[0], "stronger_move": case.pair[1],
                    "optimal_moves": " ".join(sorted(case.optimal)),
                    "first_correct_nodes": observed[2], "last_completed_move": observed[7],
                    "completed_iterations": " ".join(f"{n}:{move}" for n, move in history),
                    "candidate_roots": len(candidates),
                })
    return rows


def main(root, out, workers, summarize_only):
    work = root / "node-search/pathways"
    work.mkdir(parents=True, exist_ok=True)
    net = Network(root)
    params = make_networks(root, out, work, net)
    entries = select_cases(root)
    cases = [r.case for r in entries]
    print("cohorts", Counter(r.cohort for r in cases), flush=True)
    grouped = defaultdict(list)
    for i, r in enumerate(entries):
        grouped[r.family].append((i, r.case))
    cache = work / "observations.json.gz"
    if summarize_only:
        with gzip.open(cache, "rt") as f:
            observations = json.load(f)
    else:
        verify(root, work.parent, cases[::4])
        jobs = [(work, f, part) for f, rows in grouped.items() for part in batched(rows, 96)]
        observations = []
        with ProcessPoolExecutor(workers, mp_context=get_context("fork")) as pool:
            for part in pool.map(run_batch, jobs):
                observations.extend(part)
                print(len(observations), "searches", flush=True)
        with gzip.open(cache, "wt") as f:
            json.dump(observations, f)
    assert len(observations) == len(cases) * len(BUDGETS) * len(MODES) * 2
    write(out / "search-path-budgets.csv", summarize(cases, observations))
    static = static_checks(net, entries, params)
    write(out / "search-path-effects.csv", effects(entries, observations, static))
    witnesses = witness(work, entries, observations, static)
    if witnesses:
        write(out / "search-path-witness.csv", witnesses)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("results", type=Path)
    parser.add_argument("--workers", type=int, default=8)
    parser.add_argument("--summarize-only", action="store_true")
    args = parser.parse_args()
    main(args.root.resolve(), args.results.resolve(), args.workers, args.summarize_only)
