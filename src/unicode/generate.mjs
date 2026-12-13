// Run with a directory containing the flat Unicode 17.0.0 UCD text files.
// https://www.unicode.org/Public/17.0.0/ucd/{EastAsianWidth,DerivedCoreProperties,
// extracted/DerivedGeneralCategory,auxiliary/GraphemeBreakProperty,emoji/emoji-data}.txt
import { readFileSync, writeFileSync } from 'node:fs';
const bits = new Uint16Array(0x110000);
function update(name, values, mask) {
  const rows = readFileSync(process.argv[2] + '/' + name + '.txt', 'utf8').split('\n');
  for (const row of rows) {
    const [range, ...props] = row.split('#')[0].split(';').map(s => s.trim());
    const value = values[props.join('.')];
    if (value === undefined) continue;
    const [a, b = a] = range.split('..').map(x => parseInt(x, 16));
    for (let i = a; i <= b; i++) bits[i] = (bits[i] & ~mask) | value;
  }
}
const names = ['Other','CR','LF','Control','Extend','ZWJ','Regional_Indicator','Prepend',
  'SpacingMark','L','V','T','LV','LVT'];
update('GraphemeBreakProperty', Object.fromEntries(names.map((n,i)=>[n,i])), 15);
update('DerivedCoreProperties', {'InCB.Consonant':16,'InCB.Linker':32,'InCB.Extend':48}, 48);
update('emoji-data', {Extended_Pictographic:64}, 64);
update('EastAsianWidth', {W:128,F:128}, 384);
update('DerivedGeneralCategory', {Mn:256, Me:256, Cf:256, Cc:256}, 384);
update('DerivedCoreProperties', {Default_Ignorable_Code_Point:256}, 384);
for (let i=0x1160; i<=0x11ff; ++i) bits[i] |= 256;
bits[0xad] &= ~256;
const ids = new Map(), head = Buffer.alloc(bits.length/128*2), pages = [];
for (let i=0; i<bits.length; i+=128) {
  const page = Buffer.alloc(256);
  for (let j=0; j<128; ++j) page.writeUInt16LE(bits[i+j],j*2);
  const key=page.toString('base64');
  if (!ids.has(key)) { ids.set(key, pages.length); pages.push(page); }
  head.writeUInt16LE(ids.get(key), i/128*2);
}
writeFileSync(new URL('./ucd.bin',import.meta.url),Buffer.concat([head,...pages]));
