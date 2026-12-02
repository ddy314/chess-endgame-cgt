#let author-name = "Daoyu Dong"
#let author-affil = "University of Electronic Science and Technology of China"

#set document(
  date: datetime(year: 2026, month: 12, day: 1),
  title: "Static Tactical Proxies and Their Failure Boundaries in Stockfish NNUE",
  author: author-name,
)
#set page(
  paper: "us-letter",
  columns: 2,
  margin: (left: 0.65in, right: 0.65in, top: 0.65in, bottom: 0.66in),
  header: context if counter(page).get().first() > 1 [
    #set text(size: 8pt, fill: luma(90))
    #align(right)[Static Tactical Proxies and Their Failure Boundaries in Stockfish NNUE]
  ],
  footer: context align(center, text(size: 8.5pt, fill: black, counter(page).display())),
)
#set columns(gutter: 0.26in)
#set text(font: "Libertinus Serif", size: 9pt, fill: black, lang: "en")
#set par(leading: 0.44em, spacing: 0.34em, first-line-indent: 0.8em, justify: true)
#set place(clearance: 6.5pt)
#show raw.where(block: false): set text(font: "Liberation Mono", size: 7.7pt)
#show link: set text(fill: black)
#set list(indent: 0.8em, body-indent: 0.45em, spacing: 0.32em)
#set enum(indent: 0.8em, body-indent: 0.45em, spacing: 0.32em)

#set heading(numbering: "1.1")
#show heading.where(level: 1): it => block(
  above: 8.5pt,
  below: 3pt,
  sticky: true,
  {
    set par(first-line-indent: 0pt, justify: false)
    set text(font: "Libertinus Serif", size: 10.5pt, weight: "bold", fill: black)
    if it.numbering != none {
      counter(heading).display(it.numbering)
      h(0.65em)
    }
    it.body
  },
)
#show heading.where(level: 2): it => block(
  above: 6.5pt,
  below: 2.5pt,
  sticky: true,
  {
    set par(first-line-indent: 0pt, justify: false)
    set text(font: "Libertinus Serif", size: 9.6pt, weight: "bold", fill: black)
    if it.numbering != none {
      counter(heading).display(it.numbering)
      h(0.55em)
    }
    it.body
  },
)

#show figure.where(kind: table): set figure.caption(position: top)
#set figure(gap: 4.5pt)
#show figure.caption: it => {
  set text(size: 8.3pt, fill: black)
  set par(leading: 0.43em, first-line-indent: 0pt, justify: true)
  align(left)[*#it.supplement #context it.counter.display(it.numbering):* #it.body]
}

#let booktabs(cols, aligns, headers, rows, size: 7.8pt, midrules: (), ypad: 2.2pt) = {
  set text(size: size, fill: black)
  set par(leading: 0.39em, first-line-indent: 0pt, justify: false)
  let body = ()
  for (i, row) in rows.enumerate() {
    if i in midrules {
      body.push(table.hline(stroke: 0.35pt + luma(150)))
    }
    body += row
  }
  table(
    columns: cols,
    align: aligns,
    stroke: none,
    inset: (x: 4pt, y: ypad),
    table.hline(stroke: 0.9pt + black),
    table.header(..headers.map(h => text(weight: "bold", h))),
    table.hline(stroke: 0.5pt + black),
    ..body,
    table.hline(stroke: 0.9pt + black),
  )
}

#let refitem(n, body) = block(above: 0pt, below: 2.1pt)[
  #set par(first-line-indent: 0pt, hanging-indent: 2.0em, leading: 0.38em, justify: true)
  #box(width: 2.0em)[[#n]]#body
]

#place(top + center, scope: "parent", float: true, clearance: 12pt)[
  #set par(first-line-indent: 0pt, justify: false)
  #set align(center)
  #block(width: 100%)[
    #text(font: "Libertinus Serif", size: 17.5pt, weight: "bold")[
      #set par(leading: 0.31em)
      Static Tactical Proxies and Their Failure Boundaries in Stockfish NNUE
    ]
    #v(6pt)
    #text(size: 10pt, weight: "semibold")[#author-name]
    #linebreak()
    #text(size: 8.8pt, fill: luma(60))[#author-affil]
  ]
]

#heading(numbering: none, outlined: false)[Abstract]
#par(first-line-indent: 0pt)[
Neural evaluators embedded in alpha-beta chess engines must score impending tactics from a single board position without rolling out the search tree. Because pre-clipping move differences cancel the opponent's piece coordinates identically across candidate destinations, Stockfish's efficiently updatable neural network acquires tactical sensitivity solely when opposing pieces shift accumulator units across threshold boundaries, assembling static geometric proxies for pawn promotions, knight forks, and piece exposure. Combining exact endgame tablebases across common-parent move pairs with reply deletion in the game tree and bidirectional activation patching, we trace these proxies from isolated input coordinates through hidden layers and identify when they break. Because the proxies read static board geometry independently of legal continuations, the same pathways reverse preference when a move blocks a straight promotion while permitting a diagonal capture-promotion, pins a knight while forming an illegal fork alignment, or detects an occupied-square capture while missing an empty-square counter-promotion. Shallow tree search recovers immediate captures in quiescence and deeper tactics within a few plies, yet static misordering substantially increases the nodes required to find an optimal move. Within full search, removing a phantom-fork pathway accelerates discovery on pinned-knight positions, clamping promotion signals improves pairwise static rankings on played capture traps while delaying full-root discovery at small node budgets before helping at larger budgets, and single evaluation-driven cutoffs can prune the sole winning branch.
]

#heading(numbering: none, outlined: false)[Keywords]
#par(first-line-indent: 0pt)[Mechanistic interpretability, Stockfish NNUE, chess endgames, activation patching, Syzygy tablebases]

= Introduction

Chess neural networks operate under sharply contrasting evaluation budgets. Deep value-and-policy transformers such as AlphaZero and Leela Chess Zero process boards through dozens of attention or residual blocks, synthesizing multi-ply continuations directly in hidden state [1, 2, 3]. Classical alpha-beta engines rely instead on microsecond leaf evaluation inside an explicit search tree. Stockfish's efficiently updatable neural network (NNUE) feeds king-relative piece-square features into an additive integer accumulator clipped elementwise, followed by two small dense layers of widths `8` and `32` [4]. Every forward pass must approximate looming tactical threats—an unstoppable pawn push, a checking knight fork, or a rook skewer—without unrolling replies.

A single candidate move isolates the architectural source of that difficulty. Fix a pair of kings and consider two quiet destinations $i$ and $j$ for one moving piece. Before the first clipping threshold, changing destination shifts the accumulator linearly by $u(i) - u(j)$, cancelling the coordinates of all opposing pieces identically. Any sensitivity to opponent replies therefore originates purely from baseline threshold crossings at clipped integer boundaries. How do sparse units inside such a narrow bottleneck stand in for multi-move continuations, when does local geometry diverge from legal play, and how do those static approximations shape the search engine's actual work and final move choice?

@fig:overview illustrates four verified positions from our endgame corpora where geometric cues diverge from exact Syzygy tablebase play [5]. In @fig:overview(a), `Qf1` steps onto the `g`-pawn's straight blockade line, strongly activating Stockfish 14.1's promotion features (`−2403` vs. `+77` for drawing `Qe4`), yet permits the immediate diagonal capture-promotion `...gxf1=Q#`. In @fig:overview(b), `Nh1` allows `...gxh1=Q` on an occupied square—directly encoded by Stockfish 18's pairwise threat inputs—while missing White's empty-square counter-promotion `e8=Q`, turning a correct `−1313` vs. `+163` evaluation without threat inputs into a reversed `+309` vs. `+163` blunder. Inside Stockfish 14.1's search tree, static misjudgments translate directly into pruning and search cost. In @fig:overview(c), `Re2` is White's sole win by pinning `Ne4` to `Ke8`, yet it forms an illegal `c3` fork alignment that inflates Black's static score to `+12` above the `−236` search bound at node `297`, pruning `Re2` so a `1,024`-node search returns drawing `Rc2`. In @fig:overview(d), holding promotion channels fixed corrects the two-move ranking `Qb2 > Qf1` in four nodes, yet in full legal-move search it relaxes urgency against the `g2` pawn, letting `Kc5` appear first at node `58` and delaying winning `Qa2` from `60` to `369` nodes.

Tracing these four phenomena links pairwise static interpretability directly to move ordering, node expenditure, and pruning in full search:

1. *A specificity spectrum across tactical motifs.* Disjoint-orbit interventions in Stockfish 14.1 reveal a progression from file-specific promotion-ray detectors across all eight files, through co-localized knight-fork weights routed selectively via first-layer (`H1`) units `0`, `1`, and `4`, to second-layer (`H2`) unit `2` acting as a broad exposure readout silenced in queen endings by a material-shifted clipping floor.
2. *Mechanistic reversal and game distribution shift.* Removing promotion channels aids capture-promotion decisions where `h` clears the ray (`+12.60` points), and removing `H1` fork routing improves pinned phantom forks (`+3.37` points, `n = 13,704`). In 2014 Lichess games (`11.6` million records), net capture-trap patch gains vanish despite `+21.16` synthetic gains because higher native accuracy and weaker transformer differences limit leverage.
3. *Occupied-square threats across releases.* Evaluating `63,724` held-out pairs across Stockfish 12, 14.1, and 18 isolates genuine gains from Stockfish 18's `& occupied` `FullThreats` on 1-ply traps (`+22.14` and `+9.51` points), zero horizon extension over Stockfish 14.1 despite weight co-adaptation on capture-free 2-ply tactics, and `−14.29` to `−16.77` point degradation on counter-promotion races.
4. *Search horizons, node cost, and pruning.* Across fixed-depth runs (`1–8` plies) and `492,612` node-budget searches (`64–4,096` nodes), static misordering multiplies nodes to first optimal discovery (`104.0` vs. `14.6` on knight forks), fork-pathway knockout accelerates pinned-knight discovery (`−14.0` nodes vs. control), promotion clamping reverses optimal-play effects between `128` (`−10.41` points) and `4,096` (`+4.32` points) nodes, and single-cutoff replays restore optimal lines lost to evaluation-driven futility pruning.

= Related Work

Linear concept probes and representation audits have established rich chess structure inside neural evaluators. McGrath et al. [1] tracked the emergence of tactical and positional concepts during AlphaZero training, Schut et al. [6] distilled transferable concepts that improve engine play, and Pálsson and Björnsson [3] recovered linear probes for forks, king safety, and material imbalance inside Stockfish 14.1's `H1` activations. Moving from correlation to causal mechanism, Jenner et al. [2] applied activation patching to Leela Chess Zero's deep transformer and found internal look-ahead signals representing candidate future moves several plies ahead.

#figure(
  placement: top,
  scope: "parent",
  caption: [*Four verified endgame witnesses linking static proxy failures to search pruning and node cost.* Scores follow Black's perspective (negative favors White); teal arrows denote optimal moves and rust arrows denote misordered or pruned moves. *(a)* `Qf1` guards `g1` at `−2403` yet walks into `...gxf1=Q#`. *(b)* Stockfish 18's occupied-square threats spot `...gxh1=Q` while missing the empty-square `e8=Q` counter-promotion draw, reversing `Nh1` vs. `Nd3`. *(c)* `Re2` pins `Ne4` while creating an illegal `c3` fork alignment (`+12 > −236`), triggering a futility cutoff at node `297` so `1,024`-node search returns `Rc2`. *(d)* Clamping promotion channels fixes pairwise `Qb2 > Qf1` (`4` nodes) yet diverts `1,024`-node full search toward `Kc5` at node `58`, delaying winning `Qa2` from `60` to `369` nodes.],
  image("paper-overview.svg", width: 100%, alt: "Four endgame chessboards showing capture-promotion trap, counter-promotion race, phantom-fork cutoff, and pairwise versus full search delay."),
) <fig:overview>

Because Stockfish NNUE operates inside an alpha-beta search tree using microsecond leaf calls [4, 7], we examine the opposite end of the compute spectrum. Taking common-parent legal sibling move pairs with distinct exact endgame tablebase outcomes [5], we isolate causal chess continuations through move deletion in the game tree and trace downstream weights via native integer patching. Prior patching methodology highlights sensitivity to donor construction, metric choice, and activation scale [8, 9], so we average both patching directions across legal sibling donors, test activity-matched controls, and verify every claim with board-only predictors. Crucially, pairwise static `ordering credit` measures two-move discrimination cleanly at ply zero, whereas actual engine `move ordering` also reflects history tables, killer moves, transposition hits, full-root move competition, and evaluation-driven pruning cutoffs [7]; we close that loop directly through fixed-depth, fixed-node, weight-knockout, and single-cutoff replay experiments.

= Architecture and Counterfactual Design

== Three Generations of Stockfish NNUE

Stockfish 12 (`HalfKP`) encodes each piece square jointly with the king square of each side, excluding kings from the feature plane [10]. Stockfish 14.1 (`HalfKAv2_hm`, network `nn-13406b1dcbe0.nnue`) generalizes this encoding to include king placements and horizontal symmetry mirroring, projecting active features into two `1,024`-dimensional accumulators—one from Black's king view (coordinates `0–1023`) and one from White's king view (`1024–2047`) [4]. Each coordinate is clipped to `[0, 127]` (`ClippedReLU`) before passing through two dense quantized layers (`H1` with `8` units and `H2` with `32` units, each scaled by `1/64` with downward integer rounding and clipped to `[0, 127]`) to a scalar positional output, which sums with an additive direct piece-square table (`PSQT`) term before final division by `16`. We use zero-based indices throughout: `FT1424` denotes coordinate `1424` of the concatenated transformer output (index `400` of White's view).

Stockfish 18 augments `HalfKAv2_hm` with a large (`1,024`-unit accumulator) and a small (`128`-unit accumulator) network governed by a fast material selector (`use_smallnet`, triggered when static material imbalance exceeds `962` unless the small-network score falls below `277`), and introduces `Full_Threats(Friend)` (`FullThreats`, `79,856` dimensions) into the large network [10]. Crucially, inspection of `full_threats.cpp` shows that Stockfish 18 generates active threat features by intersecting pawn and piece attack bitboards with the *occupied* board mask (`& occupied`). Consequently, `FullThreats` directly encodes attacks and defenses targeting currently occupied squares—such as captures, pins onto an occupied piece, or pawn defenses of an occupied rook—while leaving threats or defenses aimed at *empty* target squares unrepresented at the input layer.

== Why Interactions Require Clipping

Consider a fixed pair of kings, a white moving piece, and a single opposing black piece on square $y$. Before clipping, feature coordinate $k$ in a king-relative accumulator takes the linear sum
$ R_k (x, y) = c_k + u_k (x) + v_k (y), $
where $c_k$ combines bias and king terms, $u_k (x)$ is the moving piece's weight at destination $x$, and $v_k (y)$ is the opposing piece's weight at $y$. Across two candidate destinations $i$ and $j$, the raw pre-clipping difference is $Delta R_k = u_k (i) - u_k (j)$, which cancels $v_k (y)$ identically. Any additive score of the form $f(x) + g(y)$—including Stockfish's classical piece-square table and NNUE's direct `PSQT` branch—therefore assigns the same move margin $S(i, y) - S(j, y)$ regardless of $y$. Across the entire four-piece Syzygy atlas (`214,063,938` legal boards, or `107,031,969` under horizontal reflection), there are `1,313,752` four-board configurations in which moving the black piece reverses the true outcome ranking of two legal White moves while Stockfish's classical score ties both rows. Stockfish 14.1's NNUE captures both opposing directions on `663,639` of those configurations (`50.5%`), whereas its additive `PSQT` branch resolves zero.

NNUE achieves this interaction solely because $v_k (y)$ shifts the baseline accumulator relative to the `[0, 127]` clipping thresholds, and analogous shifts alter integer division by `64` and clipping in `H1` and `H2`. To isolate state-dependent interactions across two opponent placements $y$ and $z$, we hold the move destinations $(i, j)$ fixed and measure the signed contrast
$ q = (D(y) - D(z)) / 2, quad "where" quad D(y) = S(i, y) - S(j, y), $
so any fixed destination preference cancels while opponent-induced score sensitivity remains. Appendix A.1 derives an exact secant accounting that allocates $q$ across the feature transformer, `H1`, and `H2`.

== Data Splits, Metrics, and Counterfactuals

*Pair selection and ordering credit.* Unless stated otherwise, each comparison starts from a legal White-to-move parent position and evaluates two legal quiet moves by the same white piece (`a in {N, B, R, Q}`) whose child positions have strictly distinct three-valued Syzygy win/draw/loss (WDL) outcomes [5] at a fresh halfmove clock, with no checks, captures, promotions, or en passant replies on the candidate move. Four-piece atlas pairs additionally tie in Stockfish 14.1's unrounded classical score (with lazy cutoffs disabled and specialized endgame rules active). All static scores are oriented from Black's perspective (`h` denotes the child with higher Black WDL, `l` the lower), so a positive margin $m = S(h) - S(l)$ is correct. We score each pair by *ordering credit*: `1` for $m > 0$, `0.5` for $m = 0$, and `0` for $m < 0$, reporting 95% bootstrap confidence intervals resampled over whole king-layout symmetry orbits (`2,000` draws) for synthetic data or over whole games for human play.

*Disjoint splits.* We partition all `(White king, Black king)` placements under dihedral symmetry and king interchange into disjoint discovery and validation orbits before any material or outcome filtering. All channel rankings, regression weights, and correction terms are frozen on discovery orbits and tested strictly out-of-sample on held-out orbits or independent game archives.

*Tree and network counterfactuals.* We pair two interventions on the exact same move pairs:
1. *Chess move deletion:* To test which legal continuation causes an outcome difference, we delete all Black replies matching a chess predicate (e.g., straight promotions, capturing promotions, direct captures, or checking forks/skewers), re-probe Syzygy on the remaining replies, and label the continuation class *decisive* when deleting it erases the strict WDL preference between `h` and `l`.
2. *Bidirectional sibling patching:* To measure causal reliance on selected internal units, we swap those coordinates' clipped activations (or specific outgoing edge differences) from `h` into `l` and from `l` into `h`, recompute downstream layers with native integer arithmetic, and average the resulting ordering credits. Because hybrid activations can momentarily leave the natural manifold, we corroborate every key finding with board-only predictors and single-coordinate tests.

= Static Tactical Proxies Across a Specificity Spectrum

How does NNUE approximate future tactics across its tiny dense head? Probing promotion, knight-fork, and rook-skewer panels reveals a clear gradient in circuit specialization, from file-localized input detectors to shared multi-motif output readouts.

== File-Specific Promotion-Ray Detectors

In four-piece pawn endgames where Black has a pawn on the third rank (`f3`) escorted by its king, matching both kings, white move squares, and WDL outcomes across `2,830` rook-to-queen pairs (`23` king-king-pawn layouts) reveals a sharp material split: rooks route ordering primarily through `H1` unit `2`, whereas queens route through `H1` units `6` and `7`. On `2,586` rook escort comparisons across ranks 3–7, retaining only `H1` unit `2` achieves `76.28%` credit versus `77.88%` natively. Inspecting a matched geometry (`White Kd4, Re6; Black Kh1, Pf3`, moves `e7` vs. `f6`) traces this switch to Black's king view: `FT625` activates for the rook (`+39` into unit `2`, `−29`/`−41` into units `6`/`7`) and vanishes for the queen, while `FT961` flips from `0` to `127`. Transplanting just `FT625`, `FT961`, and `FT333` from the queen into the rook drops unit-2 ordering accuracy from `91.24%` to `49.81%`.

Advancing the black pawn from the third rank to the second rank (ready to promote) shifts activation sharply into promotion-line channels. Across `2,487` paired rank-edits holding all other squares fixed, the mean absolute move difference at `H1` unit `7` jumps from `0.17` to `104.64` activation units. On White-oriented `c2`, `FT1424` fires strongly when the white piece stands off the ray to `c1` (`100.69` mean activation) or when a king blocks the ray (`123.49`), and drops to `2.14` when the piece gains a clear line to the promotion square (@fig:promotion-inputs(a)); sliding the white king one square to clear the ray reduces `FT1424` in all `641` eligible edits.

#figure(
  placement: top,
  scope: "parent",
  caption: [*Promotion-ray proxies across all eight files.* *(a)* Mean activation of `FT1424` in legal rook-versus-pawn placements with the pawn on White-oriented `c2`: clearing the defending ray suppresses the feature, whereas placing a king in the way restores it. *(b)* Ordering credit lost on `13,523` held-out promotion-decisive pairs (`1,497–1,819` per file) when equalizing the top discovery-ranked channel, the top four channels, or four activity-matched controls. Bars show 95% king-orbit bootstrap intervals.],
  image("paper-promotion.svg", width: 100%, alt: "FT1424 suppression on clear promotion rays and ordering loss across all eight files after equalizing top promotion channels."),
) <fig:promotion-inputs>

A single-view screen requiring unique pawn-square weight maxima across all 32 White-king buckets and strong off-ray vs. clear-ray contrasts across knights, bishops, rooks, and queens recovers dedicated channels on files `a`, `c`, `d`, `e`, and `f`, while missing `b`, `g`, and `h` (`FT1869` on `b` shows only a `13.4`-unit contrast for queens vs. `42.8–72.4` for minor pieces and rooks, and `g`/`h` candidates satisfy the maximum-weight test in `29` and `31` of `32` buckets). Examining Black's king view resolves `b` and `g`: both map to Black-oriented `b2` via `FT273`, which drops from `110.20` to `0` on `6,454` `b`-file king relocations across the `d`/`e` symmetry boundary and from `100.08` to `0` on `5,583` `g`-file relocations. On `h`, the signal distributes across coordinates (`FT1282`, `FT1166`, `FT1867`, `FT1192`). Equalizing the top four discovery-ranked channels per oriented file across `13,523` held-out promotion-decisive pairs reduces ordering credit by `10.79–28.33` percentage points on every file, compared with near-zero change (`−0.32` to `+0.17` points) for four activity-matched controls (@fig:promotion-inputs(b)). On `1,314` promotion-decisive move pairs sampled from rated 2013 Lichess games, the same four channels account for `12.44` percentage points of ordering credit.

== Co-Localized Weight Routing for Knight Forks

Unlike promotion rays, a checking knight fork in `KRvKN` requires coordinating three pieces: the black knight (`y`), the white king (`w`), and the white rook (`x`) must jointly admit a safe empty fork square $f in N(w) inter N(x) inter N(y)$. In `2,051` matched rook-vs-queen fork comparisons, retaining just `H1` units `0`, `1`, and `4` reproduces `72.17%` of the `72.21%` native rook accuracy. Ranking all `2,048` transformer coordinates on discovery orbits by their signed contribution through `H1` units `{0, 1, 4}` yields eight top channels, seven in White's king view.

#figure(
  placement: top,
  scope: "parent",
  caption: [*Co-localized feature routing and phantom-fork reversal.* *(a)* Empirical CDF of cross-piece weight correlation over potential checking squares across all White-view features; six of the seven selected White-view fork inputs lie in the 96.1st–99.8th percentiles (ticks). *(b)* Ordering credit lost when removing the eight selected inputs along `H1` units `{0, 1, 4}`, along complementary `H1` units, or using eight activity-matched controls. On true rook forks, silencing the `{0, 1, 4}` pathway degrades ordering (`+8.38` pp loss); on pinned-knight phantom forks, silencing the exact same edges *improves* ordering (`−3.37` pp loss, i.e., `+3.37` pp gain).],
  image("paper-fork.svg", width: 100%, alt: "High cross-piece weight correlation in selected knight-fork features and bidirectional sign reversal between true forks and pinned phantom forks."),
) <fig:fork>

Holding the king bucket fixed, we compute for each White-view channel the correlation between weights on knight squares that attack a king-checking square and weights on rook squares attacked from that same checking square. Six of the seven selected White-view features fall in the `96.1`st–`99.8`th percentiles across all `1,024` channels (@fig:fork(a)). To test whether this co-localization acts causally through clipping, we construct `18,181` legal 2×2 crossover configurations (`225` king orbits) in which both pieces stay two knight jumps from the white king on all four corners, so simple king proximity is identical everywhere and raw mixed differences vanish identically (`0`). Clipping turns this zero raw interaction into positive activations on all eight selected channels and a final score contrast of `+83.66` native units (`95%` CI `+75.02` to `+92.68`).

Causal interventions confirm narrow tactical routing (@fig:fork(b)). On `972` held-out `KRvKN` fork comparisons, removing the eight selected input differences solely on edges entering `H1` units `{0, 1, 4}` reduces ordering credit from `75.15%` to `66.77%` (`8.38` points lost, `95%` CI `6.48–10.27`), whereas removing their edges into the remaining five `H1` units leaves credit unchanged at `75.15%` (`0.00` loss), and activity-matched controls on `{0, 1, 4}` lose just `0.28` points. Applying the identical edge ablation to `34,180` held-out non-fork `KRvKN` comparisons costs only `0.20` points. Under queen substitution (`KQvKN`, `n = 16,454`), the effect broadens slightly (`4.99` points through `{0, 1, 4}` and `2.20` points through complementary edges).

== Material-Gated Exposure Readouts in Rook Skewers

A rook skewer checks the white king along a rank or file with a more valuable white piece behind it. On `3,029` geometry- and outcome-matched `KBvKR` vs. `KQvKR` comparisons where deleting checking skewers erases the WDL preference in both materials, equalizing `H2` unit `2` drops bishop ordering credit from `70.86%` to `50.21%` (`20.65` points lost), while queen credit moves from `69.10%` to `69.02%` (`0.07` points lost).

#figure(
  placement: bottom,
  scope: "parent",
  caption: [*A material-shifted clipping floor silences `H2` unit `2` in queen endings.* *(a)* Distribution of `H2` unit-2 preactivations (scaled to `[0, 127]`) across `3,029` matched bishop and queen pairs. Replacing the bishop with a queen shifts `H1` units `1` and `3` from near zero to saturation, pushing unit `2` below the zero clipping floor. *(b)* Share of pairs with zero difference at unit `2`, nonzero difference leaving both donor orders unchanged, or altered ordering verdicts.],
  image("paper-skewer.svg", width: 100%, alt: "H2 unit 2 preactivations shift below the zero floor for queens, eliminating ordering sensitivity when unit 2 is equalized."),
) <fig:skewer>

Tracing the upstream weights explains this asymmetry without invoking distinct tactical detectors (@fig:skewer). In `3,029` matched bishop pairs, `H1` units `1` and `3` average `1.88` and `3.07` and feed `H2` unit `2` with weights `−34` and `−17`, leaving unit `2`'s scaled preactivation comfortably positive (mean `+73.77`). Substituting a queen reverses `FT1691`, `FT577`, and `FT961` (`79.75 -> 0.57`, `2.54 -> 34.10`, `0 -> 123.84`), saturating `H1` units `1` and `3` (`125.33` and `126.99`) and pushing `H2` unit `2`'s mean preactivation down to `−8.43`. Consequently, `69.2%` of queen pairs (`2,096 / 3,029`) clip both move endpoints to an identical zero difference at `H2` unit `2` (versus `23.7%` for bishops), and in another `919` pairs the small surviving difference is swamped by larger margins (median `107` vs. `11`). Transplanting just `H1` units `1` and `3` from queen to bishop clips `97.67%` of endpoints to zero and erases unit `2`'s effect; the reverse transplant reopens unit `2` on the queen (`15.37`-unit gap).

#figure(
  placement: top,
  scope: "parent",
  caption: [*Action-controlled ablations show `H2` unit `2` is a general exposure readout.* Ordering credit lost on `18,000` held-out pairs per defending piece when equalizing `H2` unit `2` across disjoint chess-deletion strata: direct captures, skewers, and quiet pairs lacking both tactics. *(a)* All margins. *(b)* Small native margins (`1–31` units), ruling out margin swamping as the sole cause of queen insensitivity.],
  image("paper-rook-controls.svg", width: 100%, alt: "H2 unit 2 affects direct captures, skewers, and quiet controls similarly in minor-piece endings while remaining silent for queens even at small margins."),
) <fig:readout>

Does `H2` unit `2` encode skewers specifically, or general vulnerability to rook attacks? First, across `2,576` 2×2 configurations contrasting a bishop skewer row against an equal-WDL direct-capture control row (`Ra2` moved to `g5`), unit `2` supplies `+32.14` units to the skewer margin yet `−7.05` relative to the control. Second, sampling `72,000` held-out pairs across knights, bishops, rooks, and queens (`18,000` per material) and separating pure direct captures, pure skewers, and quiet positions lacking both reveals that equalizing `H2` unit `2` hurts bishop accuracy substantially across *all three* regimes (`13.35` points on direct captures, `19.60` on skewers, and `17.73` on quiet controls; @fig:readout(a)). Even when restricting to small native margins (`1–31` units, @fig:readout(b)), `H2` unit `2` stays near zero for queens—where both endpoints still clip to zero on `70.1%` of small-margin skewers versus `0.3%` for bishops—establishing `H2` unit `2` as a broad, material-gated piece-exposure readout shared across direct captures, skewers, and quiet positions.

= Predictable Failure Boundaries of Static Proxies

Static geometric proxies carry an inherent vulnerability: they recognize piece alignments without checking whether an immediate tactical refutation overrides the geometry. Across promotions, forks, skewers, and multi-pawn endgames, this blind spot produces predictable sign reversals.

== Self-Defeating Promotion Defense

Returning to @fig:overview(a) (`White Ka1, Qe1; Black Kb3, Pg2`), `Qf1` guards the straight promotion square `g1` (`−2403` vs. `+77` for `Qe4` from Black's view), creating a signed interaction contrast of `(−2480 − (−423)) / 2 = −1028.5` relative to moving the black pawn to `d2` (where `Qf1` genuinely wins). Because the unclipped feature sums cancel the pawn coordinate identically (`0` residual), our exact secant decomposition attributes `−60.86`, `−1215.32`, and `+247.47` score units to clipping in the feature transformer, `H1`, and `H2`, with `FT273` and `FT1282` dropping from `(127, 127)` on `Qe4` to `(56, 0)` on `Qf1` while remaining zero on both `d2` endpoints.

#figure(
  placement: bottom,
  scope: "parent",
  caption: [*Opposite-signed channel effects and a board-only capture repair.* *(a)* Bidirectional channel patching across `13,523` held-out pairs partitioned by chess deletion: equalizing the four promotion channels harms straight-promotion decisions (`−23.30` pp) while *improving* capture-promotion decisions where the better move allows a clear promotion line and the worse move sits off-line (`+12.60` pp). *(b)* Ordering credit before and after adding a discovery-fitted constant (`2,800` units) when Black has a surviving queen or rook capture-promotion.],
  image("paper-capture.svg", width: 100%, alt: "Promotion channels show opposite intervention signs across straight vs capture-promotion regimes, and a board-only surviving-capture term repairs four-piece errors."),
) <fig:capture>

Across all `1,840` held-out validation pairs where deleting capture-promotions alone erases the WDL preference, equalizing the four promotion channels appears nearly neutral overall (`+0.63` points, `50.76% -> 51.39%`). Stratifying by whether the defending piece sits on or off the straight promotion ray exposes why (@fig:capture(a)): when both moves offer clear rays, removing the channels *loses* `13.23` points (`n = 548`); when the higher-WDL child clears the straight ray and the lower-WDL child lies off-line (`n = 837`), removing those exact same channels *gains* `12.60` points (`29.99% -> 42.59%`). The channels reward blocking `g1` even when stepping onto `f1` permits `...gxf1=Q`.

To verify this mechanism without hybrid donor activations, we construct a board-only indicator marking positions where Black possesses a legal capturing promotion to a queen or rook that avoids stalemate and survives immediate recapture. In four-piece endgames, this locally verifiable action eliminates White's sole non-king piece and guarantees a winning rook or queen ending across all `74,195` canonical representatives in the adjacent-capture geometry (whereas simply having *any* legal capture-promotion includes `3,971` draws). Fitting a single nonnegative bonus on discovery pairs selects `+2,800` native units. Applied frozen to all `16,518` four-piece validation pairs (@fig:capture(b) and @tab:correction), the surviving-capture indicator raises ordering credit by `4.84` percentage points (`91.08% -> 95.92%`, `95%` CI `4.51–5.19`), rescuing `805` errors with `0` harms; on the targeted clear/off-line capture-promotion slice (`n = 731`), credit jumps from `24.62%` to `100.0%`. Using any legal capture-promotion rescues `906` pairs (`96.30%`) at the cost of `38` false alarms.

#figure(
  placement: bottom,
  caption: [*Ordering credit after adding the frozen `+2,800`-unit surviving-capture indicator across four- and five-piece cohorts.*],
  booktabs(
    (1.55fr, .65fr, .70fr, .72fr),
    (left, right, right, right),
    ([Cohort], [Pairs], [Native], [Adjusted]),
    (
      ([Four-piece validation], [16,518], [91.08%], [95.92%]),
      ([Played games, Apr–Sep 2013], [870], [97.18%], [98.16%]),
      ([Played games, Oct–Dec 2013], [809], [97.59%], [98.58%]),
      ([Five-piece added pawn (ranks 2–6)], [18,129], [95.84%], [97.29%]),
      ([Five-piece seventh-rank stress], [3,589], [56.03%], [92.39%]),
      ([Seventh-rank stress + reply filter], [3,589], [56.03%], [72.19%]),
    ),
  ),
) <tab:correction>

== Phantom Knight Forks and Pinned-Rook Alignments

Just as straight-ray detectors fire blindly on capture-promotion traps, the knight-fork pathway fires blindly on geometric alignments whose fork square is legally blocked. On `13,704` held-out `KRvKN` pairs (`56` king orbits) where White's move pins Black's knight to its king while creating a geometric fork square against a classically tied drawing alternative without a fork alignment, silencing the eight fork inputs along `H1` units `{0, 1, 4}` reverses its sign completely, *raising* ordering credit from `87.95%` to `91.32%` (`+3.37` percentage points gained, `95%` CI `2.27–4.58`, @fig:fork(b)), while complementary `H1` edges shift by only `+0.22` points (`−0.01` to `+0.52`) and activity-matched controls on `{0, 1, 4}` shift by `+0.48` points (`−0.03` to `+0.98`). Sampling strictly one drawing sibling per pinned target board (`n = 384`) reproduces the exact dissociation: silencing `{0, 1, 4}` gains `+4.43` points (`87.37% -> 91.80%`, `95%` CI `2.61–6.32`), versus `+0.13` on complementary edges and `−0.20` on activity controls. A smaller effect holds when Black's own king occupies the sole geometric fork square (`n = 272`, `+1.75` points gained, `76.10% -> 77.85%`).

By contrast, in `KBvKR` positions where White's bishop diagonally pins Black's rook while creating a geometric rank/file skewer alignment (`n = 1,784`, `39` orbits), Stockfish 14.1 scores only `34.30%`, yet removing `H2` unit `2` drops credit further to `27.63%` (`−6.67` points, `95%` CI `3.88–9.53`). Because `H2` unit `2` scores general exposure of the bishop on the unpinned drawing alternative, the pin misjudgment originates outside unit `2`.

== Competing Replies and Pawn-Defended Squares in Five- and Six-Piece Endgames

When a fifth piece enters the board, local 1-ply conditions cease to certify endgame outcomes. Adding a white pawn on ranks 2–6 to the four-piece capture-promotion pairs yields `1,188` boards offering a surviving black capture-promotion (out of `40,668` valid children), which already include `136` draws and `1` Black loss; nevertheless, the frozen `+2,800` term rescues `262` of `18,129` unequal-WDL pairs (`95.84% -> 97.29%`) with zero harms. Requiring a white pawn on its seventh rank (`n = 3,589` strict pairs sampled prior to checking outcomes) exposes systematic failure: the surviving-capture option points to the worse Black outcome on `273` pairs, and applying the frozen bonus rescues `1,547` pairs while overturning `241` correct native rankings (`56.03% -> 92.39%`, @fig:transfer). In `8/4P1K1/8/k7/8/8/5Np1/8 w - - 0 1`, `Nh1` permits the surviving capture-promotion `...gxh1=Q`, yet White immediately counter-promotes `e8=Q` to draw while `Nd3` loses; the local capture rule reverses the correct native order. Restricting the bonus to boards where White lacks an immediate counter-promotion eliminates all `241` harms while keeping `580` rescues (`72.19%`).

#figure(
  placement: top,
  scope: "parent",
  caption: [*Rescues and harms when transferring the four-piece capture rule to five pieces.* Horizontal bars plot strict rescues (teal) and strict harms (rust) as shares of each cohort, with raw counts printed at bar ends. Adding a seventh-rank white pawn introduces counter-promotion replies that cause `241` harms under the local rule, which an immediate-counter-promotion filter trades against rescue coverage.],
  image("paper-transfer.svg", width: 100%, alt: "Four-piece capture rule rescues pairs cleanly on four pieces and non-7th-rank pawns, but causes 241 harms on seventh-rank counter-promotion stress pairs."),
) <fig:transfer>

Adding a white pawn on ranks 2–6 also creates *defended* 2-ply tactics, where a square targeted by a fork or skewer is covered by a white pawn. Generating held-out, capture-free `KRPvKN`/`KQPvKN` pairs (`n = 2,033`) and `KBPvKR`/`KRPvKR` pairs (`n = 1,461`) in which one quiet move permits a pawn-defended tactical alignment that favors White over the sibling move, Stockfish 14.1 achieves `78.73%` and `75.26%` ordering credit—below its `97.83%` straight-promotion reliability, leaving roughly a fifth to a quarter of defended tactical pairs misranked.

== Synthetic vs. Played-Game Distribution Shift

Across `1,314` promotion-decisive pairs from rated 2013 Lichess games, patching the four promotion channels causes a substantial `12.44`-point drop, confirming circuit activity in human play. Yet on four-piece clear/off-line capture-promotion pairs—where patching *improves* synthetic pairs (`n = 2,016`) by `+21.16` percentage points (`17.09% -> 38.24%`)—the same intervention produces virtually zero net shift in two independent six-month 2014 Lichess samples (`4,861,993` Jan–Jun games giving `n = 235`, `−0.74` points; `6,716,411` Jul–Dec games giving `n = 271`, `−0.18` points, `95%` CI `−3.32` to `+2.77`).

Two factors separate human play from synthetic enumeration (@tab:match-stages). First, baseline accuracy starts much higher in games (`80.64%` and `72.88%`) than in synthetic pairs (`17.09%`, where queens dominate `92.9%` vs. `42.1%` and `37.3%` in games), leaving far fewer wrong native margins available for repair; even within already-wrong native pairs, patching gains `+5.56` and `+16.44` points in games versus `+28.89` synthetically, while overturning `6.22` points of initially correct replication pairs. Second, matching each game pair to up to three synthetic pairs on defender type, oriented pawn file, capture side, lower WDL sign, king/piece coordinates, and signed native margin (`n = 68` supported Jan–Jun games; `n = 98` Jul–Dec games; mean absolute margins `259` vs. `254` and `374` vs. `376`) balances repair opportunity yet leaves a persistent `+16.05`-point (`1.72–39.96`) and `+14.29`-point (`3.10–30.61`) synthetic-minus-game gap. Crossing native margins with geometry-matched patch responses assigns `+12.07` and `+8.16` points of that gap to weaker score responses in games. Activation inspection traces this weaker response directly to the transformer output: across the four selected features, absolute activation differences average `41.0` vs. `64.5` (Jan–Jun) and `58.9` vs. `76.3` (Jul–Dec), yielding smaller signed margin shifts (`88.2` vs. `154.0` and `146.6` vs. `250.4`), with logit replay attributing `+79.3` (`27.8–146.2`) and `+63.8` (`10.4–128.7`) score units directly to the smaller incoming input change.

#figure(
  placement: none,
  caption: [*Matched synthetic vs. Lichess game patching gains (pp) on shared support.* Holding identical game pairs fixed across stages, matching defender, local geometry, and native score margin leaves a `14.3–16.1` pp gap.],
  booktabs(
    (1.65fr, 1.0fr, 1.0fr),
    (left, right, right),
    ([Matching stage], [#box[Jan–Jun ($n=68$)]], [#box[Jul–Dec ($n=98$)]]),
    (
      ([Defender type only], [+17.97], [+17.32]),
      ([Local geometry + defender], [+10.78], [+8.42]),
      ([Geometry + native margin sign], [+15.20], [+10.80]),
      ([Geometry + signed margin size], [+16.79], [+14.54]),
      ([Observed Lichess game gain], [+0.74], [+0.26]),
    ),
    midrules: (4,),
  ),
) <tab:match-stages>

= Threat Features, Search Horizons, and Engine Efficiency

If `HalfKA` clipping creates fragile geometric proxies, can explicit pairwise threat inputs in Stockfish 18 (`FullThreats`) close the gap—or where must static evaluation hand off to tree search?

== What Stockfish 18's Occupied-Square Threats Fix and Break

Evaluating all `63,724` held-out pairs across the eleven cohorts in @tab:cross-release on Stockfish 12, Stockfish 14.1, Stockfish 18's release selector (`SF18 Rel`), Stockfish 18's forced large network (`SF18 Big`), and Stockfish 18's large network with `FullThreats` zeroed (`SF18 NoThr`) cleanly isolates two distinct effects (@fig:threats-search(a)): genuine *cross-generation capability gains* (`SF18 Big − SF14.1`) versus *within-network co-adaptation* (`SF18 Big − SF18 NoThr`).

#figure(
  placement: bottom,
  scope: "parent",
  caption: [*Cross-release static evaluation across 1-ply occupied traps, 2-ply empty-square tactics, and multi-ply races.* All scores report ordering credit (%). `SF18 Big` forces Stockfish 18's large network; `NoThr` zeroes `FullThreats`; `ΔGen` (`SF18 Big − SF14.1`) and `ΔThr` (`SF18 Big − NoThr`) are in percentage points with 95% king-orbit intervals in text.],
  booktabs(
    (1.85fr, 0.62fr, 0.56fr, 0.58fr, 0.62fr, 0.62fr, 0.62fr, 0.62fr, 0.62fr),
    (left, right, right, right, right, right, right, right, right),
    ([Cohort], [Pairs], [SF12], [SF14.1], [SF18 Rel], [SF18 Big], [NoThr], [ΔGen], [ΔThr]),
    (
      ([1p: Capture-promotion (4p)], [4,527], [75.78], [50.03], [57.22], [72.18], [37.06], [+22.14], [+35.12]),
      ([1p: Pinned phantom fork (4p)], [384], [36.07], [87.37], [97.01], [96.88], [87.24], [+9.51], [+9.64]),
      ([1p: Direct capture (4p)], [4,223], [51.02], [59.76], [60.56], [60.69], [57.45], [+0.93], [+3.24]),
      ([2p: Straight promotion (4p)], [11,659], [73.50], [97.83], [96.55], [97.37], [88.36], [−0.47], [+9.01]),
      ([2p: Rook fork (4p)], [972], [80.56], [75.15], [78.70], [78.70], [77.88], [+3.55], [+0.82]),
      ([2p: Bishop skewer (4p)], [3,979], [65.73], [81.30], [70.33], [70.86], [68.47], [−10.44], [+2.39]),
      ([2p: Queen skewer (4p)], [33,828], [64.14], [71.64], [61.53], [72.14], [58.46], [+0.50], [+13.68]),
      ([2p: Defended fork (5p)], [2,033], [77.27], [78.73], [72.31], [73.19], [66.43], [−5.53], [+6.76]),
      ([2p: Defended skewer (5p)], [1,461], [73.31], [75.26], [70.29], [71.87], [65.95], [−3.39], [+5.92]),
      ([Race: Counter-promo (5p)], [336], [82.44], [84.82], [84.38], [80.06], [94.35], [−4.76], [−14.29]),
      ([Race: Counter-promo (6p)], [322], [82.30], [84.47], [80.75], [79.19], [95.96], [−5.28], [−16.77]),
    ),
    midrules: (3, 9),
  ),
) <tab:cross-release>

Three structural patterns govern @tab:cross-release:

1. *Occupied-square 1-ply traps improve across generations.* On four-piece capture-promotions (`4,527` pairs), `SF18 Big` jumps `+22.14` points over `SF14.1` (`50.03% -> 72.18%`, `95%` CI `20.27–24.03`) and `+35.12` points over `SF18 NoThr` (`37.06%`). Likewise, on pinned-knight phantom forks (`384` pairs), `SF18 Big` reaches `96.88%`, beating `SF14.1` (`87.37%`) by `+9.51` points (`5.63–13.83`) and `SF18 NoThr` (`87.24%`) by `+9.64` points (`6.75–12.62`). Note that Stockfish 18's release selector routes `78.5%` of four-piece capture-promotion pairs through the small network (which lacks `FullThreats`), forfeiting `14.86` points overall (`57.22%` vs. `72.08%` scaled big network, `22.44` points on queen endings `40.53% -> 62.97%`); similarly, forcing the small network off raises four-piece exposed game ordering from `83.64%` to `91.06%` and queen skewers from `61.53%` to `71.58%` (`+10.05` points).
2. *Capture-free 2-ply tactics gain nothing over Stockfish 14.1.* Because `FullThreats` intersects attack masks with `& occupied`, it cannot directly see empty fork squares, empty counter-promotion squares, or unplayed skewer rays. Across every capture-free 2-ply cohort, `SF18 Big` fails to match or barely matches `SF14.1`: `−0.47` points on straight promotions, `+0.50` on queen skewers, `−10.44` on bishop skewers, `−5.53` on capture-free pawn-defended forks, and `−3.39` on capture-free pawn-defended skewers. Notice that zeroing `FullThreats` still drops `SF18 NoThr` substantially on queen skewers (`−13.68` points) and straight promotions (`−9.01`), because Stockfish 18's jointly trained weights offload general piece-interaction capacity onto `FullThreats`—illustrating why within-model ablations must be read alongside cross-release baselines.
3. *Counter-promotion races actively degrade with `FullThreats`.* On five- and six-piece seventh-rank counter-promotion races where Black's capture-promotion lands on an occupied piece but White's immediate reply lands on an empty promotion square (`n = 336` and `322`), `FullThreats` overweights the visible occupied threat: `SF18 Big` drops `−4.76` and `−5.28` points below `SF14.1` and falls `−14.29` (`−18.60` to `−10.59`) and `−16.77` (`−21.46` to `−12.42`) points below `SF18 NoThr` (`94.35%` and `95.96%`). In random 4–6 piece synthetic and 2014 Lichess game panels (@tab:expanded-static in Appendix A.3), Stockfish 18 matches or modestly lags behind Stockfish 14.1 (`93.03%`, `85.52%`, `79.34%` vs. `93.49%`, `84.87%`, `79.51%` synthetically; `91.09%` vs. `93.45%` on four-piece games).

== Tactical Resolution Horizons Under Shallow Search

#figure(
  placement: top,
  scope: "parent",
  caption: [*Cross-generation threat gaps and shallow-search resolution horizons.* *(a)* Paired comparison of cross-generation capability change (`SF18 Big − SF14.1`, navy circles) against within-model threat ablation (`SF18 Big − NoThr`, rust diamonds) with 95% king-orbit bootstrap intervals. *(b)* Static evaluation (`S`) and fixed-depth UCI search (`1, 2, 4, 8` plies, tablebases disabled, normal quiescence retained) on identical paired subsets (`n = 384` or full adverse cohorts).],
  image("paper-threats-search.svg", width: 100%, alt: "Cross-generation vs threat ablation comparison and depth 1 to 8 search curves across 1-ply, 2-ply, and counter-promotion cohorts."),
) <fig:threats-search>

Running Stockfish 12, 14.1, and 18 (`1` thread, `8` MiB hash, Syzygy disabled, normal quiescence active) at depths `1, 2, 4, 8` across identical 384-pair samples reveals crisp depth separation (@fig:threats-search(b)):

- *1-ply traps resolve at depth 1.* On four-piece capture-promotions, quiescence search immediately spots the recapture/promotion, lifting all three releases from `52.34%–75.13%` statically to `97.79%–100.0%` at depth `1` (and `99.87%–100.0%` on exposed four-piece games). Similarly, on pinned phantom forks, depth `8` reaches `98.31%–100.0%`.
- *2-ply empty-square tactics stall at depth 1 in Stockfish 18 and resolve across depths 2–4.* Because Stockfish's depth-1 quiescence restricts expansion to captures and promotions, omitting quiet 2-ply checks, Stockfish 18 stays flat from static to depth `1` on bishop skewers (`70.44% -> 69.40%`), rook forks (`80.21% -> 80.21%`), capture-free five-piece defended forks (`73.18% -> 73.31%`), and capture-free five-piece defended skewers (`70.57% -> 72.79%`). Stepping to depth `2` immediately brings Stockfish 18 to `98.44%`, `88.80%`, `96.09%`, and `90.23%`, and depth `4–8` clears `97.7%–100.0%`.
- *Counter-promotion races require greater depth.* On six-piece adverse counter-promotion pairs (`n = 322`), shallow search initially misfires at depth `1` (`58.07%` in SF12, `70.03%` in SF14.1, `80.12%` in SF18) and requires depth `8` for all three releases to reach `91.61%–96.58%`. Across `768` full-root four-piece ordinary and exposed game positions (without restricting candidate moves), depth `8` preserves WDL optimality on `97.27%–100.0%` of ordinary games (`94.79%` human rate) and `96.35%–100.0%` of exposed games.

Fixed-depth comparisons allocate an identical nominal ply horizon to every root while leaving variable node expenditure, full-root competition across all legal moves, and evaluation-driven tree pruning unmeasured.

== Node-Budget Cost, Fork-Pathway Knockout, and Pruning Cutoffs

To connect static ordering directly to search efficiency, we ran `92,100` Stockfish 14.1 searches across `3,070` distinct four-piece root positions (`1,535` synthetic tactical roots and `1,535` roots sampled from rated 2014 games), imposing node caps of `64`, `256`, `1,024`, and `4,096` (`1` thread, cleared `8` MiB hash, tablebases disabled internally and evaluated offline). Because Stockfish checks node limits periodically, we track both the returned move and the move selected by the last completed iteration inside the exact node cap, keeping runs without a completed iteration as abstentions in the denominator, alongside the nodes elapsed to the first completed iteration choosing an optimal legal move (scored at cap when unreached). We compare all-move full-root search with two-move restricted searches over the exact candidate pair.

#figure(
  placement: top,
  scope: "parent",
  caption: [*Full-root decisions, static error cost, and fork-pathway knockouts in Stockfish 14.1.* *(a)* WDL-optimal moves at the last completed iteration across node budgets (`64–4,096`, counting abstentions in the denominator). *(b)* Mean nodes to the first optimal completed iteration at the `1,024`-node cap stratified by native static pair correctness. *(c)* Change in mean first-optimal nodes at `1,024` nodes when zeroing the eight fork weights into `H1` units `{0, 1, 4}` relative to activity-matched controls, with 95% king-orbit or game bootstrap intervals.],
  image("paper-node-search.svg", width: 100%, alt: "Three-panel chart showing full-root optimal rates by node budget, elevated first-optimal node costs on static errors, and speedup on pinned knights after fork-pathway knockout."),
) <fig:node-search>

*Static misordering multiplies discovery cost.* On unrestricted full-root knight forks at `1,024` nodes, `380 / 384` runs visit an optimal move in a completed iteration while `366 / 384` (`95.31%`) retain one at the last completed iteration (@fig:node-search(a)). Stratifying the `384` two-move knight-fork roots by initial static accuracy shows that static misordering raises mean search work more than sevenfold (@fig:node-search(b)): native search expends `104.0` mean nodes (`98` misordered roots, `5` unreached at cap) versus `14.6` nodes when static evaluation ranks the pair correctly (`285` roots, `1` unreached). Pinned-knight pairs exhibit an even sharper `10.2×` ratio (`44.7` vs. `4.4` nodes across `47` vs. `333` roots), while rook skewers spend `20.2` vs. `15.7` nodes (`78` vs. `302` roots), reflecting both initial root-move ordering and deeper tactical difficulty across misordered boards.

*Causal fork-pathway knockout in full search.* Zeroing the eight fork weights entering `H1` units `{0, 1, 4}` inside the four-piece material stack modifies every search evaluation using that stack, paired against an identically zeroed eight-channel activity-matched knockout. Under full-root legal moves at the strict `1,024`-node cap, removing the fork pathway leaves final optimal play intact on both true forks (`+0.52` pp vs. control, `95%` CI `−1.31` to `+2.53`) and pinned knights (`+0.26` pp vs. native, `99.22%` vs. `98.96%`). Crucially, the knockout accelerates discovery on pinned-knight roots, reducing mean capped first-optimal nodes from `71.2` natively (`76.4` under activity-matched controls) down to `62.4` nodes—a `−8.8`-node gain over native (`−14.5` to `−4.1`) and a `−14.0`-node advantage over the matched control (`−24.6` to `−4.6`; @fig:node-search(c)). That speedup persists identically whether reverse futility pruning is active or disabled (interaction `−0.8` nodes, `−2.4` to `+0.9`).

*Evaluation-driven futility cutoffs.* At shallow non-principal-variation nodes, Stockfish's reverse futility pruning prunes subtrees whose static evaluation exceeds the search bound by a depth-dependent margin. Globally disabling reverse futility pruning at `1,024` nodes shifts budget across branches, rescuing `80` suboptimal roots while harming `96` across the `3,070`-root benchmark. To isolate individual evaluation-induced prunings directly, we replayed up to eight top-margin cutoffs per root along optimal White branches on the `85` roots where disabling pruning improved the returned move (`143` conditional cutoff replays at losing Black children). Skipping a single cutoff restores an optimal returned move in `24` replays across `10` roots (`17` at the strict last completed iteration). @fig:overview(c) (`4k3/8/8/8/4n3/8/5R2/1K6 w - - 0 1`) pins down the mechanism: `Re2` is White's sole win by pinning `Ne4` to `Ke8`, yet the illegal `c3` phantom-fork geometry keeps Black's static evaluation at `+12`, triggering a zero-margin futility cutoff against the `−236` bound at node `297` and forcing a `1,024`-node search to settle for drawing `Rc2`.

== Pairwise Ranking vs. Full-Root Competition Under Pathway Clamping

Next, we measure whether fixing the promotion inputs or the skewer readout inside the full search tree alters engine accuracy or node cost across `9,574` distinct four-piece roots (`229,776` Stockfish 14.1 searches over `128`, `512`, `1,024`, and `4,096` nodes in both pairwise and full-root scopes). For each White-oriented pawn file, we clamp its four discovery-ranked promotion inputs to their rounded discovery means and fold the resulting constant into downstream `H1` biases; for skewers, we clamp `H2` unit `2` at its discovery mean in the four-piece stack, matched against activity-balanced promotion clamps and an outgoing-contribution-matched `H2` control (`380` vs. `418` pre-scaling units).

#figure(
  placement: top,
  scope: "parent",
  caption: [*Static pairwise gains vs. budget-dependent full-search trade-offs under pathway clamping.* *(a)* Change in static ordering credit across four promotion regimes and two skewer cohorts relative to the native evaluator and an activity- or magnitude-matched clamp. *(b)* On `509` played capture-promotion traps, full legal-move search (navy) drops sharply at `128` nodes before turning positive at `4,096` nodes relative to matched clamps, whereas two-move restricted search (teal) misses the full-root competition.],
  image("paper-search-paths.svg", width: 100%, alt: "Static ordering effects after clamping and budget-dependent sign reversal between full legal moves and two-candidate search in played capture traps."),
) <fig:search-paths>

*Pairwise gains vs. full-root search delay.* Relative to the matched clamp, holding promotion inputs constant drops static pairwise accuracy on straight promotions by `18.59` points while raising pairwise accuracy on synthetic off-line capture traps (`+9.44` points) and `509` played capture traps from 2014 Lichess games (`+5.50` points, `95%` CI `2.55–8.45`; @fig:search-paths(a)). On the same `509` played traps restricted solely to the two candidate moves, clamping alters `1,024`-node first-optimal discovery by only `−0.03` nodes (`−0.10` to `+0.01`). With all legal moves competing at the root, however, clamping removes the urgency penalty against leaving the black pawn unguarded, diverting early search onto unrelated quiet moves: clamped full-root search loses `10.41` percentage points at `128` nodes (`−13.16` to `−7.86`), delays first optimal discovery by `+30.0` nodes at `1,024` nodes (`20.0–39.9`), and turns positive only once `4,096` nodes clear unguarded promotion blunders (`+4.32` points gained, `2.35–6.48`; @fig:search-paths(b)). @fig:overview(d) (`8/8/8/8/1K6/8/6pk/Q7 w - - 0 1`) catches this divergence explicitly: on two candidate moves (`Qb2` vs. `Qf1`), clamping fixes the ordering and solves in `4` nodes alongside native; with all legal moves open, native search finds winning `Qa2` at node `60`, whereas the clamp selects drawing `Kc5` at node `58` and stalls until node `369`.

*Search absorption on skewers and cross-release efficiency.* Across `1,536` matched `KBvKR`/`KQvKR` layouts, clamping `H2` unit `2` shifts static credit by `−20.12` points on bishops versus `+0.16` on queens (`−2.44` bishop-minus-queen gap vs. matched clamp, `−3.23` to `−1.63`), whereas `1,024`-node full search compresses that differential to `−0.33` points (`−1.70` to `+1.13`). Across `170,736` paired cross-release searches where Stockfish 14.1 and 18 vary jointly in evaluator weights and search heuristics, Stockfish 18 resolves `100.0%` (`509 / 509`) of played capture traps at `1,024` nodes versus `84.28%` for Stockfish 14.1 (`−72.5` nodes to first optimal choice), reaches first optimal moves `36.9` and `25.2` nodes sooner on five-piece defended forks and skewers (`n = 384` each, final optimality within `1` pp), and shifts from `−9.23` points (`512` nodes, five-piece) to `+4.97` points (`4,096` nodes, six-piece) on two-move counter-promotion races.

= Discussion

Our findings map an architectural chain from elementwise threshold crossings in NNUE's accumulator through static tactical proxies down to node allocation and pruning in alpha-beta search. Unlike deep transformers that assemble multi-move look-ahead inside deep hidden layers [2, 3], Stockfish NNUE converts zero raw interaction differences at clipping thresholds into specialized promotion detectors, co-localized `H1` knight-fork pathways, and a material-gated `H2` exposure unit. Each approximation improves average ordering across template positions while failing predictably whenever unmodeled legal continuations—diagonal capture-promotions, pinned knights, occupied captures hiding empty counter-promotions, or fifth-piece pawn defenses—overturn local board geometry.

Evaluating Stockfish 18's `& occupied` `FullThreats` inputs and fixed-budget engine searches clarifies two practical boundaries for neural search design. First, input-level threat engineering solves visible 1-ply occupied traps across generations while leaving empty-square 2-ply tactics unimproved despite strong internal ablation coupling, and it can misrank multi-ply counter-promotion races when an occupied threat eclipses an empty promotion reply. Second, static pairwise accuracy underdetermines full-engine performance: suppressing a phantom-fork pathway measurably speeds discovery without degrading final choices, single evaluation-driven cutoffs still discard optimal winning branches, and clamping promotion proxies shows that fixing a two-move trap can simultaneously slow full-root search at tight node budgets by distracting tree allocation onto unguarded root moves.

These conclusions carry three explicit experimental boundaries. Our causal pathway knockouts, clamps, and single-cutoff replays examine pinned Stockfish 14.1 weights on four-piece Syzygy and 2014 Lichess game roots, while cross-release node-budget runs jointly capture changes in network architecture and search policies between Stockfish 14.1 and 18 across four- to six-piece cohorts. Mapping how deeper quiescence extensions and Stockfish 18's dual-network selector interact with midgame pruning heuristics remains a concrete target for future mechanistic work.

= Conclusion

Stockfish NNUE anticipates impending endgame tactics by mapping local piece geometry across `[0, 127]` clipping thresholds, tracing a spectrum from file-specific promotion rays and co-localized `H1` fork routing to material-gated `H2` exposure readouts. Because those proxies evaluate surface geometry independently of legal move generation, they invert systematically on diagonal capture-promotions, pinned phantom forks, and competing five- and six-piece promotions. Stockfish 18's occupied-square `FullThreats` close 1-ply occupied gaps while leaving empty-square 2-ply tactics to tree search. Inside actual search, static errors substantially inflate node counts to optimal discovery, removing a phantom-fork pathway speeds pinned-knight discovery, single futility cutoffs prune winning moves inflated by geometric misranking, and clamping promotion cues exposes a trade-off between two-move ordering gains and full-root move competition across node budgets.

#include "paper-appendix.typ"

#heading(numbering: none, outlined: false)[References]
#text(size: 7.9pt)[
  #refitem(1)[McGrath, T., Kapishnikov, A., Tomašev, N., Pearce, A., Wattenberg, M., Hassabis, D., Kim, B., Paquet, U., and Kramnik, V. (2022). #link("https://doi.org/10.1073/pnas.2206625119")[Acquisition of Chess Knowledge in AlphaZero]. *PNAS*, 119(47).]
  #refitem(2)[Jenner, E., Kapur, S., Georgiev, V., Allen, C., Emmons, S., and Russell, S. (2024). #link("https://papers.nips.cc/paper_files/paper/2024/hash/37d9f19150fce07bced2a81fc87d47a6-Abstract-Conference.html")[Evidence of Learned Look-Ahead in a Chess-Playing Neural Network]. *NeurIPS*.]
  #refitem(3)[Pálsson, A. and Björnsson, Y. (2023). #link("https://doi.org/10.24963/ijcai.2023/541")[Unveiling Concepts Learned by a World-Class Chess-Playing Agent]. *IJCAI*, 4864–4872.]
  #refitem(4)[Stockfish developers. #link("https://github.com/official-stockfish/Stockfish/tree/sf_14.1/src")[Stockfish 14.1 evaluation and NNUE source], network `nn-13406b1dcbe0.nnue`.]
  #refitem(5)[de Man, R. #link("https://github.com/syzygy1/tb")[Syzygy endgame tablebase generator].]
  #refitem(6)[Schut, L., et al. (2025). #link("https://pmc.ncbi.nlm.nih.gov/articles/PMC12002201/")[Bridging the human–AI knowledge gap through concept discovery and transfer in AlphaZero]. *PNAS*, 122.]
  #refitem(7)[Marsland, T. A. (1986). #link("https://doi.org/10.3233/ICG-1986-9102")[A Review of Game-Tree Pruning]. *ICCA Journal*, 9(1), 3–19.]
  #refitem(8)[Zhang, F. and Nanda, N. (2024). #link("https://proceedings.iclr.cc/paper_files/paper/2024/hash/06a52a54c8ee03cd86771136bc91eb1f-Abstract-Conference.html")[Towards Best Practices of Activation Patching in Language Models]. *ICLR*.]
  #refitem(9)[Heimersheim, S. and Nanda, N. (2024). #link("https://arxiv.org/abs/2404.15255")[How to use and interpret activation patching]. *arXiv:2404.15255*.]
  #refitem(10)[Stockfish developers. #link("https://github.com/official-stockfish/Stockfish/tree/sf_12/src")[Stockfish 12 source] and #link("https://github.com/official-stockfish/Stockfish/tree/sf_18/src")[Stockfish 18 source and evaluation].]
  #refitem(11)[Lichess Open Database. #link("https://database.lichess.org/")[Rated standard games, 2013–2014].]
]

#for name in (
  "unified-phantom-circuits",
  "unified-phantom-witnesses",
  "unified-cross-release",
  "unified-search-horizons",
  "search-node-budgets",
  "search-static-strata",
  "search-pathway-contrasts",
  "search-cutoff-screen",
  "search-cutoff-witnesses",
  "search-path-clamps",
  "search-path-budgets",
  "search-path-effects",
  "search-path-witness",
  "search-releases",
  "expansion-static",
  "expansion-sf18-selector",
  "expansion-root",
  "promotion",
  "capture-regimes",
  "prediction-promotion",
  "prediction-five-piece",
  "prediction-five-piece-reply-filter",
  "prediction-five-piece-stress",
  "fork-colocalization",
  "fork-controls",
  "skewer-specificity",
  "prediction-skewer-controls",
  "played",
  "promotion-matched",
  "promotion-match-strata",
) {
  let filename = name + ".csv"
  pdf.attach(filename, read("results/" + filename, encoding: none),
    relationship: "data", mime-type: "text/csv")
}
