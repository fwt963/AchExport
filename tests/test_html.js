// 浏览器版转换核心回归测试：node tests/test_html.js
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('assert');

const html = fs.readFileSync(path.join(__dirname, '..', 'tools', '转Excel.html'), 'utf8');
const script = html.split('<script>')[1].split('</script>')[0];
const sandbox = { module: { exports: {} }, console, TextEncoder, TextDecoder };
vm.runInNewContext(script, sandbox);
const { convert } = sandbox.module.exports;

const sample = fs.readFileSync(path.join(__dirname, 'sample.lua'), 'utf8');
const r = convert(sample);
assert.strictEqual(r.character, '吴彦狙');
assert.strictEqual(r.nDone, 2);
assert.strictEqual(r.nTodo, 2);
assert.ok(r.bytes.length > 1000, 'xlsx bytes');
// zip 魔数 PK\x03\x04
assert.deepStrictEqual([...r.bytes.slice(0, 4)], [0x50, 0x4B, 0x03, 0x04]);
console.log('html converter ok, xlsx bytes =', r.bytes.length);
