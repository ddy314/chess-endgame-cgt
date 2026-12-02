# Static Tactical Proxies and Their Failure Boundaries in Stockfish NNUE

This directory contains the manuscript source, figure generators, and unified experimental pipeline for *"Static Tactical Proxies and Their Failure Boundaries in Stockfish NNUE"* (`Daoyu Dong`, University of Electronic Science and Technology of China).

## Thesis Overview

Stockfish NNUE evaluates the current board during tree search. This study traces how Stockfish 14.1 uses board geometry to anticipate promotion, knight forks, and rook skewers in small endgames. It compares the internal signals across synthetic positions and played games, then measures how later evaluations and explicit search affect the same classes of decisions.

## Key Scripts & Outputs

### 1. Unified Phantom-Circuit, Cross-Release, and Search Pipeline
- Script: `unified_tactics.sh` / `unified_tactics.py`
- Scratch cache directory expected by default: `../../../.scratch/nnue` (containing compiled engines `sf12`, `sf141`, `sf18` and 3–5 piece Syzygy tables under `manuscript/expansion/tables/`).
- Outputs in `results/`:
  - `results/unified-phantom-circuits.csv` — Equalizing activation-patching ablations on true vs. pinned phantom knight forks (`n = 13,704` pinned, `n = 384` single-source balanced, `n = 272` king-blocked, `n = 9,576` queen forks) and true vs. pinned rook skewers (`n = 3,979` true bishop skewer, `n = 1,784` pinned rook).
  - `results/unified-phantom-witnesses.csv` — Concrete FEN witnesses and exact raw static evaluations across `SF12`, `SF14.1`, `SF18_Rel`, `SF18_Big_Raw`, and `SF18_NoThreats_Raw`.
  - `results/unified-cross-release.csv` — Cross-release and `FullThreats`-ablation ordering credit (`63,724` pairs across the 11 primary cohorts; `68,310` total cohort-row evaluations across 1–ply and 2–ply cohorts) with `2,000`-draw king-orbit bootstrap confidence intervals.
  - `results/unified-search-horizons.csv` — UCI tree search at depths `1, 2, 4, 8` across `SF12`, `SF14.1`, and `SF18` (`Threads=1`, `Hash=8`, `SyzygyProbeLimit=0`).

### 2. Full-Root Search and Node Budgets

`unified_tactics.sh ... nodes` builds an audit copy of Stockfish 14.1 using `search_audit.patch` and runs `node_search.py`. The audit records completed iterations, wall-clock-independent node counts, and reverse futility cutoffs. Use the pinned `clean-sf141` checkout and its default network. The run consumes `manuscript/unified_search_samples.json.gz` from the `releases` stage, the expansion pair cache, the discovery panels, and the existing Syzygy tables. It writes modified weights, the instrumented engine, and per-run observations under the scratch root.

- `results/search-node-budgets.csv` has the requested and observed node budgets, the engine's returned moves summarized by outcome, last-completed-iteration outcomes within the exact cap, and first-correct-iteration costs.
- `results/search-static-strata.csv` compares first-correct-iteration cost by the original static preference on two-move searches.
- `results/search-pathway-contrasts.csv` records paired differences against activity-matched edges and the pathway-by-pruning interaction.
- `results/search-cutoff-screen.csv` and `results/search-cutoff-witnesses.csv` give the conditional replay counts and the successful single-cutoff witnesses.

### 3. Promotion and Skewer Pathways in Full Search

`path_search.py` clamps discovery-ranked promotion inputs by pawn file and clamps the skewer readout at its outgoing edge. Control clamps match input activity or the size of the outgoing score contributions. Each constant is the rounded discovery mean. The targeted and control networks retain the remaining parameters, and the audit verifies native search parity. The case selector uses the original four-piece holdouts, the expansion archive, and the monthly 2014 game caches used by `promotion_match.py`.

`search_replication.py` pairs fixed-node search in Stockfish 14.1 and Stockfish 18. It uses the cached native observations from `path_search.py` for the four-piece positions. It adds full-root defended forks and skewers with five pieces and restricted-root counter-promotion decisions with five and six pieces. Run `pathways` first. `replication` requires the pinned `clean-sf18` checkout and both default network files.

- `results/search-path-clamps.csv` fixes the units and replacement values.
- `results/search-path-budgets.csv` records the outcomes by cohort, budget, and intervention. `results/search-path-effects.csv` adds paired contrasts with the controls and the bishop-to-queen comparison.
- `results/search-path-witness.csv` records the completed search iterations in a played promotion example.
- `results/search-releases.csv` records the paired comparison of the two releases.

### 4. Earlier Mechanistic, Prediction, Matching, and Expansion Scripts
- `run.sh`, `promotion.py`, `tactical.py`, `capture_regimes.py`, `specificity.py`, `transfer.py`: core `HalfKAv2_hm` (`FT1424`, `H1_{0,1,4}`, `H2_2`) attribution and intervention sweeps (`results/promotion.csv`, `results/capture-regimes.csv`, `results/promotion-specificity.csv`, `results/fork-colocalization.csv`, `results/fork-controls.csv`, `results/fork-rectangles.csv`, `results/skewer-specificity.csv`, `results/tactical-switch.csv`, `results/verdicts.csv`).
- `prediction.sh`, `promotion_prediction.py`, `promotion_census.py`, `promotion_residuals.py`, `promotion_extension.py`, `promotion_stress.py`, `skewer_controls.py`: out-of-sample capture-promotion repairs and 5-piece seventh-rank counter-promotion stress tests (`results/prediction-promotion.csv`, `results/prediction-promotion-census.csv`, `results/prediction-promotion-residuals.csv`, `results/prediction-five-piece.csv`, `results/prediction-five-piece-options.csv`, `results/prediction-five-piece-reply-filter.csv`, `results/prediction-five-piece-stress.csv`, `results/prediction-five-piece-stress-witnesses.csv`, `results/prediction-skewer-controls.csv`).
- `promotion_match.py`: Lichess 2013 played transitions (`results/played.csv`) and 2014 exact piece-matched legal move pairs (`results/promotion-matched.csv`, `results/promotion-match-strata.csv`, `results/promotion-match-swap.csv`, `results/promotion-match-path.csv`).
- `expansion.sh`, `expansion.py`, `expansion_donors.py`, `expansion_root.py`, `expansion_search.py`, `expansion_classical.py`, `expansion_modern.py`: multi-release SF12–SF18 static and root-search evaluation (`results/expansion-static.csv`, `results/expansion-root.csv`, `results/expansion-sf18-selector.csv`).

### 5. Figures & Manuscript Compilation
- `overview_figure.py` generates `paper-overview.svg` (Figure 1: four verified endgame traps spanning static ordering failures, Stockfish 18 threat reversals, futility cutoffs, and full-root delay).
- `paper_figures.py` generates `paper-promotion.svg`, `paper-fork.svg`, `paper-skewer.svg`, `paper-rook-controls.svg`, `paper-capture.svg`, `paper-transfer.svg`, `paper-threats-search.svg`, `paper-node-search.svg`, and `paper-search-paths.svg` (Figures 2–10, plus `paper-search.svg`).
- `paper.typ` includes `paper-appendix.typ` and compiles to `paper.pdf`.

## Reproduction Commands

```bash
# Run unified phantom-circuit, cross-release, and search experiments
bash unified_tactics.sh ../../../.scratch/nnue all

# Run fixed-node search, pathway knockouts, and cutoff replays
bash unified_tactics.sh ../../../.scratch/nnue nodes --workers 8

# Test promotion and skewer paths, then compare both releases
bash unified_tactics.sh ../../../.scratch/nnue pathways --workers 8
bash unified_tactics.sh ../../../.scratch/nnue replication --workers 8

# Regenerate manuscript figures
python3 overview_figure.py
PYTHONPATH="../atlas/horizon/kings/routes:../atlas/horizon/kings:../atlas/horizon:../atlas:../circuits:..:../../../.scratch/nnue/pychess" python3 paper_figures.py ../../../.scratch/nnue

# Compile the Typst manuscript
typst compile paper.typ paper.pdf
cp paper.pdf ../../../../output/pdf/stockfish-nnue-promotion-revision.pdf
```
