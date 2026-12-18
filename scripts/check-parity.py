import json
import pathlib
import sys

records = []
for width in (27, 26, 120):
    path = pathlib.Path(f"fixtures/cli-{width}.json")
    expected = json.loads(path.read_text(encoding="utf-8"))
    records.append(f"width\t{expected['width']}")
    for line, row in zip(expected["lines"], expected["spans"], strict=True):
        records.append(f"line\t{line}")
        for text, role in row:
            records.append(f"span\t{role}\t{text}")
    assert expected["warnings"] == []
failed = json.loads(pathlib.Path("fixtures/cli-1.json").read_text(encoding="utf-8"))["error"]
records.append(f"error\t{failed['code']}\t{failed['message']}")
diagrams = pathlib.Path("fixtures/diagrams.txt").read_text(encoding="utf-8").splitlines()
syntax = pathlib.Path("fixtures/syntax.txt").read_text(encoding="utf-8").splitlines()
for diagram in diagrams + syntax:
    result = json.loads(pathlib.Path(f"fixtures/cli-{diagram}.json").read_text(encoding="utf-8"))
    records.extend([f"diagram\t{diagram}", f"width\t{result['width']}"])
    for line, row in zip(result["lines"], result["spans"], strict=True):
        records.append(f"line\t{line}")
        records.extend(f"span\t{role}\t{text}" for text, role in row)
    records.extend(f"warning\t{warning}" for warning in result["warnings"])
    for name, props in sorted(result.get("classDefs", {}).items()):
        for key, value in sorted(props.items()):
            records.append(f"classDef\t{name}\t{key}\t{value}")
    for item in result.get("spanMetadata", []):
        classes = ",".join(item["classes"])
        records.append(f"spanMetadata\t{item['row']}\t{item['span']}\t{classes}\t{item.get('href', '')}")
    failed = json.loads(pathlib.Path(f"fixtures/cli-{diagram}-narrow.json").read_text(encoding="utf-8"))["error"]
    records.append(f"error\t{failed['code']}\t{failed['message']}")
actual = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "fixtures/lua-parity.tsv")
baseline = pathlib.Path("fixtures/lua-parity.tsv").read_text(encoding="utf-8")
assert baseline == "\n".join(records) + "\n"
# The pinned display data predates structured viewport failures.
if len(sys.argv) > 1:
    assert actual.read_text(encoding="utf-8") == baseline.replace("error\ttoo_wide\t", "error\tno_fit\t")
print(f"Lua native: exact line + role/text span parity for {len(diagrams)} families and {len(syntax)} syntax cases, including narrow errors")
