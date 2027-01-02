import assert from 'node:assert/strict';
import fs from 'node:fs';
import { execFileSync, spawnSync } from 'node:child_process';

const cli = 'zig-out/bin/meruni.exe';
const ver = spawnSync(cli, ['--version'], { encoding: 'utf8' });
assert.equal(ver.status, 0);
assert.match(ver.stdout, /^meruni \d+\.\d+\.\d+/);
const src = fs.readFileSync('fixtures/request.mmd', 'utf8');
const ok = spawnSync(cli, ['--json', '--columns', '26'], { input: src, encoding: 'utf8' });
assert.equal(ok.status, 0);
const result = JSON.parse(ok.stdout);
assert.equal(result.protocol_version, 2);
assert.equal(result.frame.width, 26);
assert.deepEqual(result.frame.lines.map(l => l.text), JSON.parse(fs.readFileSync('fixtures/cli-26.json', 'utf8')).lines);
const narrow = spawnSync(cli, ['--json', '--columns', '25'], { input: src, encoding: 'utf8' });
assert.equal(narrow.status, 2);
assert.equal(JSON.parse(narrow.stdout).error.code, 'no_fit');
assert.ok(fs.existsSync('zig-out/include/meruni.h'));

const dll = ['zig-out/bin/meruni.dll', 'zig-out/lib/meruni.dll'].find(path => fs.existsSync(path));
assert.ok(dll, 'Missing C ABI DLL');
execFileSync('zig-out/check-abi.exe', [dll], { stdio: 'inherit' });
