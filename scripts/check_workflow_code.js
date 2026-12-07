// Runs the JavaScript of the Code nodes from the exported workflow on the files in samples/
// (saved by scripts/fetch_samples.sh), so the parsing can be checked on real responses
// before the workflow runs in n8n. Nothing is written to the database.
//
// Usage (from the repository root):  node scripts/check_workflow_code.js

const fs = require('fs');
const path = require('path');

const workflow = JSON.parse(fs.readFileSync('workflows/company_boards_daily_snapshot.json', 'utf8'));
const codeOf = name => workflow.nodes.find(n => n.name === name).parameters.jsCode;

// Minimal stand-ins for n8n's $input and $('Node').itemMatching(i)
function runNode(name, items, refs = {}) {
  const $input = { all: () => items };
  const $ = node => ({ itemMatching: i => refs[node][i] });
  const quietConsole = { log: () => {} };
  return new Function('$input', '$', 'console', codeOf(name))($input, $, quietConsole);
}

const files = fs.readdirSync('samples');
const jsonBoards = [], jsonResponses = [], personioBoards = [], personioResponses = [];

for (const file of files) {
  const m = file.match(/^(greenhouse|ashby)_(.+)\.json$/);
  if (m) {
    let body;
    try {
      body = JSON.parse(fs.readFileSync(path.join('samples', file), 'utf8'));
    } catch (e) {
      body = { error: { message: `could not read ${file}: ${e.message}` } }; // e.g. an empty file after a failed download
    }
    jsonBoards.push({ json: { snapshot_date: 'test', ats: m[1], slug: m[2] } });
    jsonResponses.push({ json: body });
  }
  const p = file.match(/^personio_(.+)_default\.xml$/); // the workflow reads the feed without ?language=en
  if (p) {
    personioBoards.push({ json: { snapshot_date: 'test', ats: 'personio', slug: p[1] } });
    personioResponses.push({ json: { data: fs.readFileSync(path.join('samples', file), 'utf8') } });
  }
}

const results = [
  ...runNode('JSON board results', jsonResponses, { 'JSON boards': jsonBoards }),
  ...runNode('Personio board results', personioResponses, { 'Personio boards': personioBoards }),
];

console.log('ats         slug                  ok     postings  with_text  error');
for (const r of results) {
  const j = r.json;
  const withText = j.jobs.filter(job => Object.keys(job.description).length).length;
  console.log(
    `${j.ats.padEnd(11)} ${j.slug.padEnd(21)} ${String(j.ok).padEnd(6)} ${String(j.jobs.length).padStart(8)}  ${String(withText).padStart(9)}  ${j.error ?? ''}`
  );
}

const snapshotRows = runNode('Snapshot rows', results);
const textRows = runNode('Text rows', results);
const logRows = runNode('Log rows', results);
console.log(`\nrows: fetch_log ${logRows.length}, snapshot ${snapshotRows.length}, texts ${textRows.length}`);

// One example per source, shortened, to see what goes into the snapshot
for (const ats of ['greenhouse', 'ashby', 'personio']) {
  const row = snapshotRows.find(r => r.json.ats === ats);
  if (row) console.log(`\nexample ${ats} payload: ${row.json.payload.slice(0, 300)}…`);
}
