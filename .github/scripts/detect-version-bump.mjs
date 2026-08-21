#!/usr/bin/env node
// Detects a version bump in fxmanifest.lua between the previous push (BEFORE_SHA)
// and HEAD, and if found, writes release-notes.md and sets workflow outputs.
//
// Release notes come from CHANGELOG.md whenever that version has an entry.
// Commit-parsed notes are a fallback for when it doesn't.
//
// Outputs (via $GITHUB_OUTPUT):
//   changed=true|false
//   tag=<vX.Y.Z>           (only if changed)
//   version=<X.Y.Z>        (only if changed)
//   prev_tag=<vA.B.C>      (latest existing tag before this, or empty)
//   source=changelog|commits
//   published_at=<ISO>     (now)

import { execSync } from 'node:child_process';
import { existsSync, readFileSync, writeFileSync, appendFileSync } from 'node:fs';
import { getFxFileMatcher } from './fxmanifest-files.mjs';
import {
  CHANGELOG_PATH,
  curatedNotes,
  changelogVersions,
  hasChangedFilesSection,
  changedFilesList,
} from './changelog-notes.mjs';

function setOutput(name, value) {
  const file = process.env.GITHUB_OUTPUT;
  if (!file) { console.log(`OUTPUT ${name}=${value}`); return; }
  if (String(value).includes('\n')) {
    const delim = `EOF_${Math.random().toString(36).slice(2)}`;
    appendFileSync(file, `${name}<<${delim}\n${value}\n${delim}\n`);
  } else {
    appendFileSync(file, `${name}=${value}\n`);
  }
}

function readManifestVersion(path = 'fxmanifest.lua') {
  if (!existsSync(path)) return null;
  const c = readFileSync(path, 'utf8');
  const m = c.match(/^\s*version\s*\(?\s*['"]([^'"]+)['"]/m);
  return m ? m[1] : null;
}

function readManifestVersionAtRef(ref, path = 'fxmanifest.lua') {
  try {
    const c = execSync(`git show ${ref}:${path}`,
      { encoding: 'utf8', stdio: ['pipe', 'pipe', 'ignore'] });
    const m = c.match(/^\s*version\s*\(?\s*['"]([^'"]+)['"]/m);
    return m ? m[1] : null;
  } catch { return null; }
}

const newVersion = readManifestVersion();
if (!newVersion) {
  console.log('No `version` field in fxmanifest.lua — skipping.');
  setOutput('changed', 'false');
  process.exit(0);
}

const beforeSha = process.env.BEFORE_SHA;
let prevVersion = null;
if (beforeSha && !/^0+$/.test(beforeSha)) {
  prevVersion = readManifestVersionAtRef(beforeSha);
}

if (!prevVersion) {
  console.log(`No previous version found at ${beforeSha || '(no BEFORE_SHA)'}. Bump version once after install to trigger.`);
  setOutput('changed', 'false');
  process.exit(0);
}

if (prevVersion === newVersion) {
  console.log(`Version unchanged (${newVersion}) — no release.`);
  setOutput('changed', 'false');
  process.exit(0);
}

const tag = newVersion.startsWith('v') ? newVersion : `v${newVersion}`;

const existingTags = execSync('git tag', { encoding: 'utf8' })
  .split('\n').map(t => t.trim()).filter(Boolean);
if (existingTags.includes(tag)) {
  console.log(`Tag ${tag} already exists — skipping release.`);
  setOutput('changed', 'false');
  process.exit(0);
}

const sortedTags = execSync('git tag --sort=-v:refname', { encoding: 'utf8' })
  .split('\n').map(t => t.trim()).filter(Boolean);
const prevTag = sortedTags[0] || null;

const fxMatch = getFxFileMatcher();

// ---------------------------------------------------------------------------
// Preferred source: the hand-written CHANGELOG.md entry for this version.
// ---------------------------------------------------------------------------
const curated = curatedNotes(newVersion);

if (!curated) {
  const known = changelogVersions();
  if (!existsSync(CHANGELOG_PATH)) {
    console.log(`::warning::No ${CHANGELOG_PATH} in this repo — falling back to commit-parsed notes.`);
  } else {
    console.log(`::warning::${CHANGELOG_PATH} has no entry for ${newVersion} (found: ${known.join(', ') || 'none'}) — falling back to commit-parsed notes. Add a "## v${newVersion}" section to control the announcement.`);
  }
}

// ---------------------------------------------------------------------------
// Fallback source: commit subjects since the previous tag.
// ---------------------------------------------------------------------------

// Pull each commit's subject AND the files it touched, so commits that only
// affect repo plumbing (.github, README, etc.) can be dropped from release notes.
const COMMIT_SEP = '---NEXDEV_COMMIT---';
let commits = [];
try {
  const range = prevTag ? `${prevTag}..HEAD` : 'HEAD';
  const log = execSync(
    `git log ${range} --no-merges --name-only --pretty=format:${COMMIT_SEP}%n%s`,
    { encoding: 'utf8' }
  );
  for (const chunk of log.split(COMMIT_SEP + '\n')) {
    const lines = chunk.split('\n');
    const subject = (lines.shift() || '').trim();
    if (!subject) continue;
    const files = lines.map(l => l.trim()).filter(Boolean);
    commits.push({ subject, files });
  }
} catch (e) {
  console.error('git log failed:', e.message);
}

function categorize(raw) {
  const msg = raw.trim();
  // skip version-bump-only commits
  if (/^(bump|release)\b.*v?\d+\.\d+/i.test(msg)) return null;
  if (/^v?\d+\.\d+\.\d+$/.test(msg)) return null;
  if (/^chore.*version/i.test(msg)) return null;

  // conventional-commit prefix
  const conv = msg.match(/^(\w+)(\([^)]+\))?!?:\s*(.+)$/);
  let text = msg;
  let typeFromPrefix = null;
  if (conv) {
    typeFromPrefix = conv[1].toLowerCase();
    text = conv[3];
  }

  if (typeFromPrefix) {
    if (['feat', 'feature', 'add'].includes(typeFromPrefix))         return { cat: 'added',   text };
    if (['fix', 'bugfix', 'hotfix'].includes(typeFromPrefix))        return { cat: 'fixed',   text };
    return { cat: 'changed', text };
  }

  if (/^(add|added|adds|adding|new|create|created|introduce|introduced|implement|implemented|enable|enabled|support)\b/i.test(msg))
    return { cat: 'added', text: msg };
  if (/^(fix|fixed|fixes|fixing|bug|patch|patched|resolve|resolved|repair|repaired|correct|corrected)\b/i.test(msg))
    return { cat: 'fixed', text: msg };
  return { cat: 'changed', text: msg };
}

const buckets = { added: [], changed: [], fixed: [] };
let droppedCommits = 0;
for (const { subject, files } of commits) {
  // Drop commits whose touched files are all outside the fxmanifest scope —
  // they don't affect the running script, so they don't belong in the changelog.
  if (files.length && !files.some(fxMatch)) { droppedCommits++; continue; }
  const r = categorize(subject);
  if (!r) continue;
  const t = r.text.charAt(0).toUpperCase() + r.text.slice(1);
  buckets[r.cat].push(t);
}

const changedFiles = changedFilesList(prevTag, 'HEAD');

// ---------------------------------------------------------------------------
// Assemble.
// ---------------------------------------------------------------------------
let notes;
if (curated) {
  // The changelog entry is authoritative for the prose. Only the machine-
  // derived file list is appended, and only when the author didn't write one —
  // otherwise the GitHub release body and the Discord post would disagree.
  notes = hasChangedFilesSection(curated) || !changedFiles
    ? curated
    : `${curated}\n\n## Changed Files\n${changedFiles}`;
} else {
  const sections = [];
  if (buckets.added.length)   sections.push('## Added\n'   + buckets.added.map(t   => `- ${t}`).join('\n'));
  if (buckets.changed.length) sections.push('## Changed\n' + buckets.changed.map(t => `- ${t}`).join('\n'));
  if (buckets.fixed.length)   sections.push('## Fixed\n'   + buckets.fixed.map(t   => `- ${t}`).join('\n'));
  if (changedFiles)           sections.push(`## Changed Files\n${changedFiles}`);
  if (!sections.length)       sections.push('_Version bumped without categorizable changes._');
  notes = sections.join('\n\n');
}

writeFileSync('release-notes.md', notes);

console.log(`\n--- release-notes.md (${curated ? `from ${CHANGELOG_PATH}` : 'auto-generated from commits'}) ---\n${notes}\n--- end ---\n`);

setOutput('changed', 'true');
setOutput('tag', tag);
setOutput('version', newVersion);
setOutput('prev_tag', prevTag || '');
setOutput('source', curated ? 'changelog' : 'commits');
setOutput('published_at', new Date().toISOString());

console.log(`OK  ${prevVersion} -> ${newVersion}  (tag ${tag})`);
if (!curated) {
  console.log(`Commits considered: ${commits.length} (${droppedCommits} skipped — no fxmanifest files touched)`);
  console.log(`  Added: ${buckets.added.length}, Changed: ${buckets.changed.length}, Fixed: ${buckets.fixed.length}`);
}
