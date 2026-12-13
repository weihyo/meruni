import assert from 'node:assert/strict';
import test from 'node:test';
import {metadataDifferences, referenceSpanMetadata} from './metadata-diff.mjs';

const link = {role:'text', text:'Same', href:'/a', classes:['hot']};
const bare = {role:'text', text:'Same'};
const reference = {metadata:referenceSpanMetadata([[link],[bare]]), classDefs:{hot:{fill:'red',stroke:'black'}}};

test('a swapped link between equal-looking spans is still a regression', () => {
  const swapped = {...reference, metadata:referenceSpanMetadata([[bare],[link]])};
  assert.deepEqual(metadataDifferences(reference, reference, true), []);
  assert.deepEqual(metadataDifferences(reference, swapped, true), ['metadata']);
});
test('unexpected decorations and class definitions are detected with an empty oracle', () => {
  assert.deepEqual(metadataDifferences({}, reference, true), ['classDefs','metadata']);
  assert.deepEqual(metadataDifferences(reference, {}, true), ['classDefs','metadata']);
});
test('different layouts with links must be reviewed for ownership, independent of CSS key order', () => {
  const keysSwapped = {...reference, classDefs:{hot:{stroke:'black',fill:'red'}}};
  assert.deepEqual(metadataDifferences(reference, keysSwapped, false), ['metadata-placement-unreviewed']);
  assert.deepEqual(metadataDifferences(reference, keysSwapped, true), []);
});

test('serialized JSON key order does not count as a metadata mismatch', () => {
  const cli = {metadata:[{classes:['hot'], href:'/a', row:0, span:0}], classDefs:reference.classDefs};
  assert.deepEqual(metadataDifferences(reference, cli, true), []);
});
