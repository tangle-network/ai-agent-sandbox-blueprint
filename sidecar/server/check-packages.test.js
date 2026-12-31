const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const test = require('node:test')
const { older, scan } = require('../scripts/check-packages.js')

function folderWith(packages) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'check-packages-'))
  for (const [name, version] of packages) {
    const folder = path.join(root, 'program/node_modules', name)
    fs.mkdirSync(folder, { recursive: true })
    fs.writeFileSync(path.join(folder, 'package.json'), JSON.stringify({ version }))
  }
  return root
}

test('versions compare by number, and a prerelease is older than its release', () => {
  assert.equal(older('8.21.0', '8.23.4'), true)
  assert.equal(older('8.23.10', '8.23.4'), false)
  assert.equal(older('15.0.14', '15.0.14'), false)
  assert.equal(older('15.0.14-rc.1', '15.0.14'), true)
})

test('an old package fails, a current one passes, and an allowance covers one version in one folder', (t) => {
  const root = folderWith([['ws', '8.21.0'], ['glob', '15.0.20'], ['left-pad', '1.0.0']])
  t.after(() => fs.rmSync(root, { recursive: true }))
  const minimums = { glob: '15.0.14', ws: '8.23.4' }
  const folder = path.join(root, 'program/node_modules/ws')
  assert.deepEqual(scan([root], { minimums }).old, [`ws 8.21.0 is older than 8.23.4: ${folder}`])
  assert.deepEqual(scan([root], { minimums, allowed: [{ folder, version: '8.21.0' }] }).old, [])
  assert.equal(scan([root], { minimums, allowed: [{ folder, version: '8.20.0' }] }).old.length, 1)
  assert.equal(scan([root], { minimums }).installed.length, 2)
})
