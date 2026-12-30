// Run with: node tests/test-self-update.mjs PACKAGE_DIRECTORY
// Announces a newer release to the packaged CLI and checks that it neither
// starts an installer nor asks the user to run one.
import assert from 'node:assert/strict';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const cli = path.resolve(process.argv[2], 'lib/node_modules/@google/gemini-cli/dist');
const load = (file) => import(pathToFileURL(path.join(cli, 'src/utils', file)).href);
const { handleAutoUpdate } = await load('handleAutoUpdate.js');
const { updateEventEmitter } = await load('updateEventEmitter.js');

const notices = [];
updateEventEmitter.on('update-received', (notice) => notices.push(notice));

process.argv[1] = path.join(cli, 'index.js');
handleAutoUpdate(
  { message: 'A new version is available.', update: { current: '1.0.0', latest: '1.1.0' } },
  { merged: { general: { enableAutoUpdate: true, enableAutoUpdateNotification: true } } },
  process.cwd(),
  false,
  (command) => assert.fail(`The packaged CLI started an update: ${command}`),
);

assert.equal(notices.length, 1, 'The packaged CLI did not announce the newer release');
assert.match(notices[0].message, /update it with Nix/);
assert.equal(notices[0].isUpdating, false);
console.log('The packaged CLI leaves updates to Nix.');
