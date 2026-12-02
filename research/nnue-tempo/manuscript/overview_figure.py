"""Render Figure 1: four verified endgame traps linking static proxy errors to full search."""

import csv
from pathlib import Path
from xml.etree import ElementTree as ET

import chess
import chess.svg

SVG = "http://www.w3.org/2000/svg"
X_LINK = "http://www.w3.org/1999/xlink"

TEAL = "#17776F"
RUST = "#AD502F"
INK = "#192E3A"
GRAY = "#5C6F7B"

BOARD_COLORS = {
    "square light": "#f2ede3",
    "square dark": "#adbec5",
    "margin": "#ffffff",
    "outer border": "#ffffff00",
    "inner border": "#3a4c52",
    "coord": "#354950",
}


def load_by_key(csv_path, key_col):
    with csv_path.open() as f:
        return {row[key_col]: row for row in csv.DictReader(f)}


def add_rect(parent, x, y, w, h, fill, stroke="none", rx=0, lw=0):
    ET.SubElement(
        parent,
        f"{{{SVG}}}rect",
        {
            "x": str(x),
            "y": str(y),
            "width": str(w),
            "height": str(h),
            "rx": str(rx),
            "fill": fill,
            "stroke": stroke,
            "stroke-width": str(lw),
        },
    )


def add_text(parent, x, y, text, size=8.0, weight="normal", fill=INK, anchor="start"):
    el = ET.SubElement(
        parent,
        f"{{{SVG}}}text",
        {
            "x": str(x),
            "y": str(y),
            "font-family": "DejaVu Sans, sans-serif",
            "font-size": str(size),
            "font-weight": weight,
            "fill": fill,
            "text-anchor": anchor,
        },
    )
    el.text = text
    return el


def build_board_svg(fen, arrows, fill, size=172):
    board = chess.Board(fen)
    svg_str = chess.svg.board(
        board,
        colors=BOARD_COLORS,
        fill=fill,
        arrows=arrows,
        borders=True,
        size=size,
    )
    el = ET.fromstring(svg_str)
    el.attrib["width"] = str(size)
    el.attrib["height"] = str(size)
    return el


def render(out_dir):
    results = out_dir / "results"
    witnesses = load_by_key(results / "unified-phantom-witnesses.csv", "regime")
    with (results / "search-cutoff-witnesses.csv").open() as f:
        cutoff_rows = list(csv.DictReader(f))
    cutoff = next(
        r for r in cutoff_rows
        if r["fen"] == "4k3/8/8/8/4n3/8/5R2/1K6 w - - 0 1" and r["at_nodes"] == "297"
    )
    with (results / "search-path-witness.csv").open() as f:
        path_rows = list(csv.DictReader(f))
    path_nat = next(r for r in path_rows if r["mode"] == "native" and r["scope"] == "full")
    path_tgt = next(r for r in path_rows if r["mode"] == "target" and r["scope"] == "full")
    path_pair = next(r for r in path_rows if r["mode"] == "target" and r["scope"] == "pair")

    cap = witnesses["capture_promotion_4p"]
    cnt = witnesses["counter_promotion_5p"]

    panels = [
        (
            "a  Capture-promotion trap",
            cap["parent_fen"],
            [
                chess.svg.Arrow(chess.E1, chess.E4, color=TEAL),
                chess.svg.Arrow(chess.E1, chess.F1, color=RUST),
                chess.svg.Arrow(chess.G2, chess.F1, color="#C97B63"),
            ],
            {chess.F1: "#AD502F35", chess.E4: "#17776F30"},
            [
                "Qf1 guards g1; allows ...gxf1=Q#",
                f"SF14.1: Qf1={cap['sf141_h']} vs Qe4=+{cap['sf141_l']}",
                "Outcome: Qf1 loses, Qe4 draws",
            ],
        ),
        (
            "b  Counter-promotion race",
            cnt["parent_fen"],
            [
                chess.svg.Arrow(chess.F2, chess.H1, color=TEAL),
                chess.svg.Arrow(chess.G2, chess.H1, color="#C97B63"),
                chess.svg.Arrow(chess.E7, chess.E8, color="#499891"),
            ],
            {chess.H1: "#17776F30", chess.E8: "#17776F25", chess.D3: "#AD502F28"},
            [
                "Nh1 allows ...gxh1=Q, met by e8=Q",
                f"NoThr: Nh1={cnt['sf18_nothreats_l']}, Nd3=+{cnt['sf18_nothreats_h']}",
                f"FullThr: Nh1=+{cnt['sf18_big_raw_l']}, Nd3=+{cnt['sf18_big_raw_h']} (rev.)",
            ],
        ),
        (
            "c  Phantom-fork cutoff",
            cutoff["fen"],
            [
                chess.svg.Arrow(chess.F2, chess.C2, color=RUST),
                chess.svg.Arrow(chess.F2, chess.E2, color=TEAL),
            ],
            {chess.E2: "#17776F30", chess.C3: "#AD502F35", chess.E4: "#D4A35945"},
            [
                "Re2 pins Ne4; c3 fork is illegal",
                f"Eval +{cutoff['static_eval']} > {cutoff['beta']} prunes Re2 (node {cutoff['at_nodes']})",
                "1,024-node search returns Rc2 draw",
            ],
        ),
        (
            "d  Pairwise vs. full search",
            path_nat["fen"],
            [
                chess.svg.Arrow(chess.A1, chess.A2, color=TEAL),
                chess.svg.Arrow(chess.B4, chess.C5, color=RUST),
                chess.svg.Arrow(chess.G2, chess.G1, color="#C97B63"),
            ],
            {chess.A2: "#17776F30", chess.B2: "#17776F1E", chess.C5: "#AD502F30"},
            [
                f"Clamp fixes pair Qb2 > Qf1 ({path_pair['first_correct_nodes']} nodes)",
                "Full root: Kc5 allows ...g1=Q+ draw",
                f"Delays winning Qa2: {path_nat['first_correct_nodes']} -> {path_tgt['first_correct_nodes']} nodes",
            ],
        ),
    ]

    ET.register_namespace("", SVG)
    ET.register_namespace("xlink", X_LINK)
    root = ET.Element(
        f"{{{SVG}}}svg",
        {
            "viewBox": "0 0 780 250",
            "width": "780",
            "height": "250",
        },
    )
    add_rect(root, 0, 0, 780, 250, "#ffffff")

    col_w = 192
    board_size = 170
    for idx, (title, fen, arrows, fill, lines) in enumerate(panels):
        px = 6 + idx * col_w
        add_text(root, px + 8, 16, title, size=9.2, weight="bold")
        board_el = build_board_svg(fen, arrows, fill, size=board_size)
        board_el.attrib["x"] = str(px + 10)
        board_el.attrib["y"] = "23"
        root.append(board_el)
        for li, text in enumerate(lines):
            col = INK if li == 0 else GRAY
            clean = (
            text.replace(" -> ", " → ")
            .replace("=-", "=−")
            .replace(" > -", " > −")
        )
            add_text(root, px + 95, 209 + li * 13.5, clean, size=7.2, fill=col, anchor="middle")

    ET.SubElement(
        root, f"{{{SVG}}}metadata"
    ).text = "Board artwork by Colin M. L. Burnett via python-chess."
    ET.indent(root)
    out_path = out_dir / "paper-overview.svg"
    out_path.write_text(ET.tostring(root, encoding="unicode") + "\n")
    print("Wrote", out_path)


if __name__ == "__main__":
    render(Path(__file__).resolve().parent)
