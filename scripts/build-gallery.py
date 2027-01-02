"""Render the checked-in terminal snapshots as a Markdown and HTML gallery."""
import argparse
from html import escape
import json
from pathlib import Path
import unicodedata

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "fixtures"
NAMES = {
    "branch": "Branching flowchart",
    "sequence": "Sequence diagram",
    "pie": "Pie chart (proportional bars)",
    "state": "State diagram",
    "class": "Class diagram",
    "er": "Entity relationship diagram",
    "mindmap": "Mind map",
    "timeline": "Timeline",
    "gitgraph": "Git graph",
    "flow-merge": "Flowchart · Conditional branches and joins",
    "flow-chain": "Flowchart · Right-to-left chain",
    "sequence-implicit": "Sequence · Implicit participants",
    "flow-feedback": "Flowchart · Back edge",
    "frontmatter": "Shared syntax · Front matter title",
    "pie-fractions": "Pie · Zero and tiny shares",
    "pie-label-cleanup": "Pie · Labels and display width",
    "timeline-label-cleanup": "Timeline · Entity decoding and label width",
    "git-inline": "Git graph · Multiple statements per line",
    "timeline-inline": "Timeline · Inline title and events",
    "class-cardinalities": "Class · Multiplicities at both ends",
    "class-cardinalities-rl": "Class · Reverse layout and multiplicities",
    "flow-subgraph-nested": "Flowchart · Nested subgraphs",
    "flow-multi-endpoints": "Flowchart · Multiple endpoints and chains",
    "flow-multi-4x4": "Flowchart · 16 independent edges between two sets of four",
    "flow-multi-dense": "Flowchart · Many-to-many crossings with circle and cross endpoints",
    "flow-multi-scoped": "Flowchart · Multiple endpoints across subgraphs",
    "flow-multi-styled": "Flowchart · Multiple endpoints and hyphenated style targets",
    "class-metadata-identifiers": "Class · Chinese and dotted identifiers with styles",
    "flow-v2-shapes": "Flowchart · Mermaid v2 node shapes",
    "flow-v2-links": "Flowchart · Thick lines with circle and cross endpoints",
    "flow-subgraph-mixed-axis": "Flowchart · Mixed directions across frames",
    "flow-subgraph-mixed-nested": "Flowchart · Nested directions and feedback edges",
    "flow-subgraph-member-cross": "Flowchart · Internal nodes across subgraphs",
    "flow-subgraph-sibling-cross": "Flowchart · Edges between sibling subgraphs",
    "flow-subgraph-links": "Flowchart · Subgraph frames as endpoints",
    "er-network": "ER · Branching relationships",
    "er-cycles": "ER · Cyclic relationships",
    "state-metadata": "State · Node styles and aliases",
    "state-metadata-nested": "State · Node styles in parallel regions",
    "state-cross-scopes": "State · Entering an internal state and returning",
    "state-cross-mixed": "State · Mixed directions across frames and styled nodes",
    "state-descriptions": "State · Multiple descriptions for one state",
    "er-encoded-attributes": "ER · Arrays, composite keys, and relationship text",
    "flow-han-link": "Flowchart · Chinese identifiers and safe links",
    "flow-label-markup": "Flowchart · HTML and entities in labels",
    "flow-unicode": "Flowchart · Accents, kana, emoji, and links",
    "state-unicode-nested": "State · Grapheme clusters and nested styles",
    "state-composite": "State · Composite states",
    "state-parallel": "State · Parallel regions",
    "state-parallel-lr": "State · Horizontal parallel regions",
    "class-metadata": "Class · Styles and links",
    "class-metadata-duplicate": "Class · Link ownership for identical names",
    "flow-metadata": "Flowchart · Styles and links",
    "class-complex-topology": "Class · Complex relationships",
    "class-namespace": "Class · Namespaces",
    "class-syntax-inline-body": "Class · Inline members",
    "class-syntax-annotation": "Class · Generic aliases and annotations",
    "class-syntax-label": "Class · Display labels",
    "class-syntax-generics": "Class · Generic names and members",
    "class-bidirectional": "Class · Bidirectional relationships",
    "gitgraph-labels": "Git graph · Label cleanup",
    "mindmap-labels": "Mind map · Labels and tab indentation",
    "state-reverse": "State · Reverse layout",
    "sequence-control": "Sequence · Control fragments and self-messages",
    "sequence-activation": "Sequence · Activation and numbering",
    "sequence-note-only": "Sequence · Notes",
    "flow-edge-steps": "Flowchart · Edge styles and static steps",
    "sequence-roles": "Sequence · Groups, message direction, and lifetimes",
    "er-groups": "ER · Groups and internal directions",
}
CASES = [
    ("request", "27", "Single-edge flowchart"),
    ("request", "26", "Single-edge flowchart (narrow viewport)"),
    *((name, name, NAMES[name]) for manifest in ("diagrams.txt", "syntax.txt") for name in (FIXTURES / manifest).read_text(encoding="utf-8").splitlines()),
]

def is_regional(ch: str) -> bool:
    cp = ord(ch)
    return 0x1F1E6 <= cp <= 0x1F1FF


def iter_clusters(text: str):
    """Split text into terminal grapheme clusters with approximate cell width (1 or 2)."""
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        end = i + 1
        if is_regional(ch) and end < n and is_regional(text[end]):
            end += 1
        while end < n:
            nxt = text[end]
            cat = unicodedata.category(nxt)
            if nxt == "\u200d":
                end += 1
                if end < n:
                    end += 1
                continue
            if cat in ("Mn", "Me") or nxt in ("\ufe0e", "\ufe0f") or 0x1F3FB <= ord(nxt) <= 0x1F3FF:
                end += 1
                continue
            break
        cluster = text[i:end]
        cells = 1
        if len(cluster) >= 2 and (
            "\u200d" in cluster
            or "\ufe0f" in cluster
            or (is_regional(cluster[0]) and is_regional(cluster[1]))
        ):
            cells = 2
        elif unicodedata.east_asian_width(ch) in ("W", "F"):
            cells = 2
        yield cluster, cells
        i = end


def format_span_text(text: str) -> str:
    """Lock 2-cell wide graphemes into exact 2ch boxes so CJK/emoji align with box-drawing."""
    if text.isascii():
        return escape(text)
    out: list[str] = []
    buf: list[str] = []
    for cluster, cells in iter_clusters(text):
        if cells == 2:
            if buf:
                out.append(escape("".join(buf)))
                buf.clear()
            out.append(f'<i class="w">{escape(cluster)}</i>')
        else:
            buf.append(cluster)
    if buf:
        out.append(escape("".join(buf)))
    return "".join(out)


md = ["# Meruni diagram gallery", "", "These diagrams and color spans come from CLI output. Each example links to runnable Mermaid source.", ""]
body = [
    """<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Meruni diagram gallery</title>
<style>
html { color-scheme: dark; background: #151a22; color: #dce5f2 }
body { max-width: 56rem; margin: 2em auto; padding: 0 1em; font: 16px/1.5 system-ui,sans-serif }
section { margin: 1em 0; background: #222937; padding: .8em 1.1em; border-radius: .6em }
pre { overflow: auto; line-height: 1.45; margin-bottom: 1.1em }
code { font: 1em ui-monospace,SFMono-Regular,Menlo,Consolas,monospace; font-variant-ligatures: none }
pre.art { overflow-x: auto; overflow-y: hidden; padding: 2px 0; line-height: 1.18; font-size: 16px }
pre.art code { display: inline-block; line-height: 1.18 }
pre.art .ln { display: block; height: 1.18em; line-height: 1.18em; white-space: pre }
pre.art .border, pre.art .edge { display: inline-block; line-height: 1.18em; transform: scaleY(1.12); transform-origin: center }
pre.art i.w { font-style: normal; display: inline-block; width: 2ch; text-align: center; line-height: 1; vertical-align: baseline }
.border { color: #90a9c9 } .edge { color: #73dbba } .edgeLabel { color: #ffcb82 }
.title,.text { color: #f3f6fa } .title { font-weight: bold }
</style>
<h1>Meruni diagram gallery</h1>
<p>These snapshots come from the same Zig library. Blue-gray marks borders, green marks edges, and orange marks edge labels.</p>"""
]

for source_name, snapshot, title in CASES:
    raw_source = (FIXTURES / f"{source_name}.mmd").read_text(encoding="utf-8").strip()
    art = json.loads((FIXTURES / f"cli-{snapshot}.json").read_text(encoding="utf-8"))
    width = art["width"]
    md.extend([f"## {title} · {width} columns", "", f"[Mermaid source](../fixtures/{source_name}.mmd)", "", "```text", *art["lines"], "```", ""])
    warnings = art.get("warnings", [])
    md.extend(f"> {warning}\n" for warning in warnings)
    notices = "".join(f"<p>{escape(warning)}</p>" for warning in warnings)
    colored = "".join(
        '<span class="ln">'
        + "".join(f'<span class="{escape(role)}">{format_span_text(text)}</span>' for text, role in row)
        + "</span>"
        for row in art["spans"]
    )
    body.append(f'<section><h2>{escape(title)} · {width} columns</h2><pre class="art"><code>{colored}</code></pre>{notices}'
                f'<details><summary>Mermaid source</summary><pre><code>{escape(raw_source)}</code></pre></details></section>')

md.extend(["These examples cover only a subset of Mermaid syntax. See the [README](../README.md) for reference versions, limits, and verification steps.", ""])
body.append("<p>These are static snapshots. The renderer does not run in your browser.</p></html>")
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--check", action="store_true", help="fail on stale files without writing")
args = parser.parse_args()
for name, content in (("docs/gallery.md", "\n".join(md)), ("preview.html", "\n".join(body) + "\n")):
    target = ROOT / name
    expected = content.encode("utf-8")
    if args.check:
        if target.read_bytes() != expected:
            raise SystemExit(f"{name} is stale. Review the snapshots before regenerating the gallery.")
    else:
        target.parent.mkdir(exist_ok=True)
        target.write_bytes(expected)
