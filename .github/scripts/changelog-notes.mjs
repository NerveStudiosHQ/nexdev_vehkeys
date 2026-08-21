// Single source of truth for release notes: CHANGELOG.md.
//
// Every path that announces a release (version-bump auto-release, manual
// GitHub release, manual re-announce) resolves its notes through here, so the
// Discord post and the GitHub release body always match what is written in
// CHANGELOG.md.

import { existsSync, readFileSync } from 'node:fs';
import { execSync } from 'node:child_process';
import { getFxFileMatcher } from './fxmanifest-files.mjs';

export const CHANGELOG_PATH = 'CHANGELOG.md';

// Matches the version headings actually used across the nexdev repos:
//   ## v1.0.5            ## 1.0.5
//   ## [1.0.0] - 2026-06-27
//   ## v1.1.0 — 2026-07-12
// Two-, three-, and four-part versions all parse.
const VERSION_HEADING = /^##\s+\[?\s*v?(\d+(?:\.\d+)+)\s*\]?/;

const normalize = (v) => String(v ?? '').trim().replace(/^v/i, '');

/** Every version heading in CHANGELOG.md, newest-first as written. */
export function changelogVersions(path = CHANGELOG_PATH) {
  if (!existsSync(path)) return [];
  return readFileSync(path, 'utf8')
    .split(/\r?\n/)
    .map((l) => l.match(VERSION_HEADING))
    .filter(Boolean)
    .map((m) => m[1]);
}

/**
 * The body of the CHANGELOG.md entry for `version` — everything between its
 * heading and the next version heading. Returns null when there is no entry,
 * so callers can fall back to generated notes.
 */
export function curatedNotes(version, path = CHANGELOG_PATH) {
  if (!existsSync(path)) return null;
  const lines = readFileSync(path, 'utf8').split(/\r?\n/);
  const want = normalize(version);
  if (!want) return null;

  let start = -1;
  for (let i = 0; i < lines.length; i++) {
    const m = lines[i].match(VERSION_HEADING);
    if (m && m[1] === want) { start = i + 1; break; }
  }
  if (start === -1) return null;

  let end = lines.length;
  for (let i = start; i < lines.length; i++) {
    if (VERSION_HEADING.test(lines[i])) { end = i; break; }
  }

  const body = lines.slice(start, end).join('\n').trim();
  return body || null;
}

/** True when `notes` already carries its own "Changed Files" heading. */
export function hasChangedFilesSection(notes) {
  return /^#{1,3}\s+[^\n]*changed\s+files/im.test(String(notes ?? ''));
}

/**
 * Files touched between two refs, filtered to what fxmanifest.lua actually
 * ships and collapsed so a UI rebuild reads as one `web/*` line. Returns null
 * when nothing shippable changed.
 */
export function changedFilesList(fromRef, toRef = 'HEAD') {
  if (!fromRef) return 'All files - complete reinstall required';
  let raw;
  try {
    raw = execSync(`git diff --name-only ${fromRef}..${toRef}`, {
      encoding: 'utf8',
      stdio: ['pipe', 'pipe', 'ignore'],
    });
  } catch {
    return 'All files - complete reinstall required';
  }

  const fxMatch = getFxFileMatcher();
  const files = raw.split('\n').map((f) => f.trim()).filter(Boolean).filter(fxMatch);
  if (files.length === 0) return null;

  const collapsed = new Set();
  for (const f of files) {
    if (f === 'web' || f.startsWith('web/')) collapsed.add('web/*');
    else collapsed.add(f);
  }

  const list = [...collapsed].sort();
  if (list.length > 15) return 'All files - complete reinstall required';
  return list.join('\n');
}

/** The newest existing tag that is not `excludeTag`. */
export function previousTag(excludeTag = null) {
  try {
    const tags = execSync('git tag --sort=-v:refname', { encoding: 'utf8' })
      .split('\n').map((t) => t.trim()).filter(Boolean);
    if (!excludeTag) return tags[0] || null;
    const i = tags.indexOf(excludeTag);
    if (i >= 0) return tags[i + 1] || null;
    return tags[0] || null;
  } catch {
    return null;
  }
}
