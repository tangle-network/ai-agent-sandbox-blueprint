#!/usr/bin/env node
// Fails when a folder holds an npm package older than sidecar/package-minimums.json allows. The image build runs it on
// the finished image, so a new advisory is one changed line there. It reads files and starts nothing.
// Usage: check-packages.js <minimums.json> <folder>...
const fs = require('fs')
const path = require('path')

// A string only that package's own code contains. A program that bundles the package has it outside node_modules/<name>.
const signs = {
  glob: 'includeChildMatches',
  tar: 'TAR_ENTRY_INVALID',
  ws: 'Invalid Sec-WebSocket-Accept',
}

function older(version, minimum) {
  const [a, b] = [version, minimum].map((v) => v.split('-')[0].split('.').map(Number))
  for (let i = 0; i < 3; i += 1) if (a[i] !== b[i]) return a[i] < b[i]
  return version.includes('-')
}

function scan(folders, { minimums, allowed = [] }) {
  const old = []
  const bundled = []
  const installed = []
  const names = Object.keys(minimums)
  const visit = (folder) => {
    for (const entry of fs.readdirSync(folder, { withFileTypes: true })) {
      const file = path.join(folder, entry.name)
      if (entry.isDirectory()) visit(file)
      else if (entry.isFile() && entry.name === 'package.json' && path.basename(path.dirname(folder)) === 'node_modules') {
        const name = path.basename(folder)
        if (!names.includes(name)) continue
        const { version } = JSON.parse(fs.readFileSync(file, 'utf8'))
        installed.push(`${name} ${version} ${folder}`)
        const known = allowed.some((entry) => entry.folder === folder && entry.version === version)
        if (!known && older(version, minimums[name])) old.push(`${name} ${version} is older than ${minimums[name]}: ${folder}`)
      } else if (entry.isFile() && /\.[cm]?js$/.test(entry.name)) {
        const text = fs.readFileSync(file, 'latin1')
        for (const name of names) {
          if (signs[name] && text.includes(signs[name]) && !file.includes(`/node_modules/${name}/`)) bundled.push(`${name} ${file}`)
        }
      }
    }
  }
  folders.forEach(visit)
  return { bundled, installed, old }
}

module.exports = { older, scan }

if (require.main === module) {
  const [list, ...folders] = process.argv.slice(2)
  const { bundled, installed, old } = scan(folders, JSON.parse(fs.readFileSync(list, 'utf8')))
  for (const line of installed) console.log(`installed: ${line}`)
  // Their version cannot be read, so they are named and do not fail the build.
  for (const line of bundled) console.log(`bundled inside a program, version unknown: ${line}`)
  if (!installed.length) old.push(`no listed package found in ${folders.join(' ')}: wrong folder?`)
  if (old.length) {
    console.error(old.join('\n'))
    process.exit(1)
  }
}
