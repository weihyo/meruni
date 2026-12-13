"""Render the checked-in terminal snapshots as a Markdown and HTML gallery."""
from html import escape
import json
from pathlib import Path
import unicodedata

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "fixtures"
NAMES = {
    "branch": "分支流程图",
    "sequence": "时序图",
    "pie": "饼图（终端比例条）",
    "state": "状态图",
    "class": "类图",
    "er": "实体关系图",
    "mindmap": "思维导图",
    "timeline": "时间线",
    "gitgraph": "Git 提交图",
    "flow-merge": "流程图 · 条件分支与汇合",
    "flow-chain": "流程图 · 从右到左的多步链",
    "sequence-implicit": "时序图 · 隐式参与者",
    "flow-feedback": "流程图 · 回退边",
    "frontmatter": "公共语法 · Frontmatter 标题",
    "pie-fractions": "饼图 · 零值与微小比例",
    "pie-label-cleanup": "饼图 · 标签和显示宽度",
    "timeline-label-cleanup": "时间线 · 实体解码和标签宽度",
    "git-inline": "Git 图 · 同行多个语句",
    "timeline-inline": "时间线 · 同行标题与事件",
    "class-cardinalities": "类图 · 关系两端的多重性",
    "class-cardinalities-rl": "类图 · 反向布局与多重性",
    "flow-subgraph-nested": "流程图 · 嵌套子图",
    "flow-multi-endpoints": "流程图 · 多端点与连线链",
    "flow-multi-4x4": "流程图 · 四对四的 16 条独立连线",
    "flow-multi-dense": "流程图 · 多对多交叉连线与圆叉端点",
    "flow-multi-scoped": "流程图 · 多端点跨子图连线",
    "flow-multi-styled": "流程图 · 多端点和带连字符的样式目标",
    "class-metadata-identifiers": "类图 · 中文、点分标识符和样式",
    "flow-v2-shapes": "流程图 · Mermaid v2 节点形状",
    "flow-v2-links": "流程图 · 粗线与圆叉端点",
    "flow-subgraph-mixed-axis": "流程图 · 混合方向跨框连线",
    "flow-subgraph-mixed-nested": "流程图 · 多层方向与反馈边",
    "flow-subgraph-member-cross": "流程图 · 跨子图连接内部节点",
    "flow-subgraph-sibling-cross": "流程图 · 跨兄弟子图连线",
    "flow-subgraph-links": "流程图 · 子图框作为连线端点",
    "er-network": "ER 图 · 多分支关系",
    "er-cycles": "ER 图 · 循环关系",
    "state-metadata": "状态图 · 节点样式与别名",
    "state-metadata-nested": "状态图 · 并行区的节点样式",
    "state-cross-scopes": "状态图 · 从外部直接进入内部状态并返回",
    "state-cross-mixed": "状态图 · 混合方向跨框与带样式的节点",
    "state-descriptions": "状态图 · 同一状态的多条描述",
    "er-encoded-attributes": "ER 图 · 数组、组合键及关系文字",
    "flow-han-link": "流程图 · 中文标识符与安全超链接",
    "flow-label-markup": "流程图 · HTML 和实体标签",
    "flow-unicode": "流程图 · 重音文字、假名、Emoji 和链接",
    "state-unicode-nested": "状态图 · 字素簇和嵌套样式",
    "state-composite": "状态图 · 复合状态",
    "state-parallel": "状态图 · 并行区域",
    "state-parallel-lr": "状态图 · 并行区域横排",
    "class-metadata": "类图 · 样式和链接",
    "class-metadata-duplicate": "类图 · 同名节点的链接归属",
    "flow-metadata": "流程图 · 样式和链接",
    "class-complex-topology": "类图 · 复杂关系",
    "class-namespace": "类图 · 命名空间",
    "class-syntax-inline-body": "类图 · 同行成员",
    "class-syntax-annotation": "类图 · 泛型别名与注解",
    "class-syntax-label": "类图 · 显示标签",
    "class-syntax-generics": "类图 · 泛型类名与成员",
    "class-bidirectional": "类图 · 双向关系",
    "gitgraph-labels": "Git 图 · 标签清理",
    "mindmap-labels": "思维导图 · 标签和 Tab 缩进",
    "state-reverse": "状态图 · 反向布局",
    "sequence-control": "时序图 · 控制片段和自消息",
    "sequence-activation": "时序图 · 激活与编号",
    "sequence-note-only": "时序图 · 注释",
    "flow-edge-steps": "流程图 · 边样式与静态步骤",
    "sequence-roles": "时序图 · 分组、消息方向与生命周期",
    "er-groups": "ER 图 · 分组与内部方向",
}
CASES = [
    ("request", "27", "单边流程图"),
    ("request", "26", "单边流程图（窄窗口）"),
    *((name, name, NAMES[name]) for manifest in ("diagrams.txt", "syntax.txt") for name in (FIXTURES / manifest).read_text().splitlines()),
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


md = ["# Meruni 图表预览", "", "以下字符图和着色片段来自实际 CLI 输出；每个图种附一份可直接运行的 Mermaid 输入。", ""]
body = [
    """<!doctype html>
<html lang="zh-CN">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Meruni 图表预览</title>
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
<h1>Meruni 图表预览</h1>
<p>同一个 Zig 库。蓝灰是框线，绿色是连线，橙色是边标签。以下均为实际输出快照。</p>"""
]

for source_name, snapshot, title in CASES:
    raw_source = (FIXTURES / f"{source_name}.mmd").read_text().strip()
    art = json.loads((FIXTURES / f"cli-{snapshot}.json").read_text())
    width = art["width"]
    md.extend([f"## {title} · {width} 列", "", f"[Mermaid 源码](../fixtures/{source_name}.mmd)", "", "```text", *art["lines"], "```", ""])
    warnings = art.get("warnings", [])
    md.extend(f"> {warning}\n" for warning in warnings)
    notices = "".join(f"<p>{escape(warning)}</p>" for warning in warnings)
    colored = "".join(
        '<span class="ln">'
        + "".join(f'<span class="{escape(role)}">{format_span_text(text)}</span>' for text, role in row)
        + "</span>"
        for row in art["spans"]
    )
    body.append(f'<section><h2>{escape(title)} · {width} 列</h2><pre class="art"><code>{colored}</code></pre>{notices}'
                f'<details><summary>Mermaid 源码</summary><pre><code>{escape(raw_source)}</code></pre></details></section>')

md.extend(["这是一组样例，不代表完整 Mermaid 语法支持。对照版本、限制和复验方法见 [README](../README.md)。", ""])
body.append("<p>这是静态快照，不在浏览器中运行渲染器。</p></html>")
(ROOT / "docs").mkdir(exist_ok=True)
(ROOT / "docs/gallery.md").write_text("\n".join(md))
(ROOT / "preview.html").write_text("\n".join(body) + "\n")
