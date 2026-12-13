// Compare metadata in both directions. Never use visible label text as a node
// identity: two distinct IDs can have the same displayed label.
export function referenceSpanMetadata(styled) {
  return styled.flatMap((spans, row) => spans.flatMap(({classes, href}, span) =>
    classes?.length || href ? [{row, span, classes: classes ?? [], ...(href ? {href} : {})}] : []));
}

function definitions(map) {
  return Object.entries(map ?? {}).sort(([a], [b]) => a.localeCompare(b)).map(([name, properties]) =>
    [name, Object.entries(properties).sort(([a], [b]) => a.localeCompare(b))]);
}

function positions(entries) {
  return (entries ?? []).map(({row, span, classes, href}) => [row, span, classes ?? [], href ?? null])
    .sort(([y1, x1], [y2, x2]) => y1 - y2 || x1 - x2);
}

export function metadataDifferences(reference, candidate, sameLayout) {
  const before = positions(reference.metadata);
  const after = positions(candidate.metadata);
  const differences = [];
  if (JSON.stringify(definitions(reference.classDefs)) !== JSON.stringify(definitions(candidate.classDefs))) {
    differences.push('classDefs');
  }
  if (before.length === 0 && after.length === 0) return differences;
  if (before.length === 0 || after.length === 0) {
    differences.push('metadata');
  } else if (!sameLayout) {
    // The physical span coordinates cannot prove semantic ownership across layouts.
    differences.push('metadata-placement-unreviewed');
  } else if (JSON.stringify(before) !== JSON.stringify(after)) {
    differences.push('metadata');
  }
  return differences;
}
