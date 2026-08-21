#!/usr/bin/env node
// Resolves the announcement body for an already-published release and writes
// it to release-notes.md.
//
// Order of preference:
//   1. The CHANGELOG.md entry for RELEASE_TAG  <- the source of truth
//   2. The GitHub release body (RELEASE_BODY)
//   3. A minimal placeholder, so an announcement is never blank
//
// This is what makes CHANGELOG.md authoritative on the manual-release path too:
// `release-discord.yml` used to post `github.event.release.body` verbatim,
// which meant a release cut by hand ignored the changelog entirely.

import { existsSync, writeFileSync } from 'node:fs';
import { appendFileSync } from 'node:fs';
import {
  CHANGELOG_PATH,
  curatedNotes,
  changelogVersions,
  hasChangedFilesSection,
  changedFilesList,
  previousTag,
} from './changelog-notes.mjs';

const TAG  = (process.env.RELEASE_TAG || '').trim();
const BODY = process.env.RELEASE_BODY || '';

if (!TAG) throw new Error('Missing env: RELEASE_TAG');

function setOutput(name, value) {
  const file = process.env.GITHUB_OUTPUT;
  if (!file) { console.log(`OUTPUT ${name}=${value}`); return; }
  appendFileSync(file, `${name}=${value}\n`);
}

const curated = curatedNotes(TAG);
let notes;
let source;

if (curated) {
  const files = changedFilesList(previousTag(TAG), TAG);
  notes = hasChangedFilesSection(curated) || !files
    ? curated
    : `${curated}\n\n## Changed Files\n${files}`;
  source = 'changelog';
} else if (BODY.trim()) {
  if (!existsSync(CHANGELOG_PATH)) {
    console.log(`::warning::No ${CHANGELOG_PATH} in this repo — announcing the GitHub release body instead.`);
  } else {
    console.log(`::warning::${CHANGELOG_PATH} has no entry for ${TAG} (found: ${changelogVersions().join(', ') || 'none'}) — announcing the GitHub release body instead. Add a "## ${TAG}" section so the changelog drives the announcement.`);
  }
  notes = BODY;
  source = 'release-body';
} else {
  console.log(`::warning::No changelog entry and no release body for ${TAG} — posting a minimal announcement.`);
  notes = `_No release notes were provided for ${TAG}._`;
  source = 'placeholder';
}

writeFileSync('release-notes.md', notes);
setOutput('source', source);

console.log(`\n--- release-notes.md (source: ${source}) ---\n${notes}\n--- end ---\n`);
