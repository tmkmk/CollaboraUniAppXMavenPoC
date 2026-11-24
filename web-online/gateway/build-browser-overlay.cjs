'use strict';
// Apply after patch_official_bundle.py; input remains immutable.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const esbuild = require('esbuild');
async function main() {
 const [input, output] = process.argv.slice(2);
 if (!input || !output || path.resolve(input) === path.resolve(output) || fs.existsSync(output)) throw Error('New separate output required');
 const source = fs.readFileSync(input, 'utf8');
 if (!source.includes('globalThis.collaboraInputBarrier=Object.freeze')) throw Error('Input barrier overlay required');
 const polyfills = await esbuild.build({
  stdin: {contents: "require('core-js/actual/array/at');require('core-js/actual/string/at');require('core-js/actual/typed-array/at');require('core-js/actual/structured-clone');", resolveDir: __dirname},
  bundle: true, write: false, platform: 'browser', target: ['chrome87'], minify: true,
  legalComments: 'inline'
 });
 const transformed = await esbuild.transform(source, {target: ['chrome87'], charset: 'utf8', legalComments: 'inline'});
 const result = polyfills.outputFiles[0].text + '\n' + transformed.code;
 fs.writeFileSync(output, result, {flag: 'wx'});
 console.log(JSON.stringify({target: 'chrome87', esbuild: esbuild.version, sha256: crypto.createHash('sha256').update(result).digest('hex'), bytes: Buffer.byteLength(result)}));
}
main().catch(error => { console.error(error.message); process.exitCode = 1; });
