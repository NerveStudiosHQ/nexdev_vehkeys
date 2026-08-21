#!/usr/bin/env node
import { existsSync } from 'node:fs';
import { changedFilesList, previousTag } from './changelog-notes.mjs';

const env = process.env;
const req = (n) => { if (!env[n]) throw new Error(`Missing env: ${n}`); return env[n]; };

// Announcements channel. Overridable per repo with the DISCORD_CHANNEL_ID
// Actions *variable* — channel IDs are not sensitive, so this is deliberately
// not a secret and not something each repo has to be configured with.
const DEFAULT_CHANNEL_ID = '1528573125128622251';

// HTTP header values must be ByteStrings (each char <= 0xFF). Secrets pasted
// from some editors carry a leading BOM (U+FEFF, 65279) or other non-Latin1
// characters, which makes `fetch` throw before the request is even sent. Strip
// anything outside Latin1 from values that end up in a header.
const headerSafe = (s) => String(s ?? '').replace(/[^\x00-\xFF]/g, '').trim();

const TOKEN        = headerSafe(env.DISCORD_BOT_TOKEN);
const CHANNEL_ID   = (env.DISCORD_CHANNEL_ID?.trim() || DEFAULT_CHANNEL_ID).replace(/\D/g, '');
const BRAND_NAME   = headerSafe(env.BRAND_NAME) || 'NEX.dev';
const COLOR_HEX    = (env.EMBED_COLOR?.trim() || '#FF3B3B').replace(/^#/, '');
const REPO_OWNER   = req('REPO_OWNER');
const REPO_NAME    = req('REPO_NAME');
const REPO_FULL    = req('REPO_FULL');
const BRANCH       = env.REPO_DEFAULT_BRANCH?.trim() || 'main';
const TAG          = req('RELEASE_TAG');
const RELEASE_BODY = env.RELEASE_BODY || '';
const RELEASE_URL  = req('RELEASE_URL');
const PUBLISHED_AT = req('RELEASE_PUBLISHED_AT');

if (!env.DRY_RUN && !TOKEN) throw new Error('Missing env: DISCORD_BOT_TOKEN');
if (!CHANNEL_ID) throw new Error('DISCORD_CHANNEL_ID resolved to an empty value');

const sub = (tpl) => tpl
  ? tpl.replaceAll('{repo}', REPO_NAME).replaceAll('{owner}', REPO_OWNER).replaceAll('{tag}', TAG)
  : '';

const STORE_URL = (env.STORE_URL_OVERRIDE?.trim()) || sub(env.STORE_URL_TEMPLATE);
const DOCS_URL  = (env.DOCS_URL_OVERRIDE?.trim())  || sub(env.DOCS_URL_TEMPLATE);
const CFX_URL   = (env.CFX_URL_OVERRIDE?.trim())   || sub(env.CFX_URL_TEMPLATE);

const COLOR_INT = parseInt(COLOR_HEX, 16);

function detectBanner() {
  if (env.BANNER_OVERRIDE_URL?.trim()) return env.BANNER_OVERRIDE_URL.trim();
  const names = ['banner.png', 'banner.jpg', 'banner.jpeg', 'banner.gif', 'banner.webp'];
  for (const n of names) {
    if (existsSync(n)) return `https://raw.githubusercontent.com/${REPO_FULL}/${BRANCH}/${n}`;
  }
  return null;
}

// Headings recognized inside a CHANGELOG.md entry. Order matters: the longer
// "changed files" must be tested before "changed".
const HEADING_MAP = [
  ['changed files', 'files'],
  ['added',         'added'],
  ['new',           'added'],
  ['changed',       'changed'],
  ['updated',       'changed'],
  ['improved',      'changed'],
  ['fixed',         'fixed'],
  ['removed',       'removed'],
  ['deprecated',    'removed'],
  ['note',          'notes'],
  ['important',     'notes'],
  ['breaking',      'notes'],
];

/**
 * Splits a CHANGELOG entry into buckets. Two rules keep this lossless, which
 * is the whole point — a changelog line that reaches here must never vanish
 * from the announcement:
 *   * text before any heading falls into Notes, so plain-prose entries survive;
 *   * an unrecognized heading keeps its own title and its body is appended to
 *     Notes rather than being dropped on the floor.
 */
function parseSections(body) {
  const keys = ['added', 'changed', 'fixed', 'removed', 'notes', 'files'];
  const buf = Object.fromEntries(keys.map((k) => [k, []]));
  let cur = 'notes';

  for (const line of body.split(/\r?\n/)) {
    const h = line.match(/^#{1,4}\s+(.+?)\s*$/);
    if (h) {
      const s = h[1].toLowerCase().replace(/[^a-z0-9 ]/g, '').trim();
      const hit = HEADING_MAP.find(([prefix]) => s.startsWith(prefix));
      if (hit) {
        cur = hit[1];
      } else {
        // Unknown heading: keep it visible under Notes instead of discarding.
        cur = 'notes';
        buf.notes.push(`**${h[1].trim()}**`);
      }
      continue;
    }
    buf[cur].push(line);
  }

  const out = {};
  for (const k of keys) out[k] = buf[k].join('\n').replace(/^\n+|\n+$/g, '');
  return out;
}

// Discord renders raw newlines literally, so 80-column hard-wrapped changelog
// text would break mid-sentence. Rejoin soft-wrapped continuation lines; blank
// lines, bullets, numbered items, headings, quotes, tables, and fenced code
// blocks keep their breaks.
function unwrapSoftBreaks(text) {
  const isBlockStart = (l) =>
    l.trim() === '' || /^\s*([-*+]\s|\d+[.)]\s|#{1,6}\s|>|\|)/.test(l);
  const out = [];
  let inFence = false;
  for (const raw of String(text).split('\n')) {
    const line = raw.trimEnd();
    if (/^\s*```/.test(line)) { inFence = !inFence; out.push(line); continue; }
    if (inFence || !out.length || out[out.length - 1].trim() === '' || isBlockStart(line)) {
      out.push(line);
    } else {
      out[out.length - 1] += ' ' + line.trim();
    }
  }
  return out.join('\n');
}

// Components V2 caps total text across the message at ~4000 chars; leave
// headroom for the metadata/files/buttons blocks.
const truncate = (s, max) =>
  s.length <= max ? s : s.slice(0, max - 1).trimEnd() + '…';

function fmtDate(iso) {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return String(iso);
  return d.toLocaleDateString('en-US', { year: 'numeric', month: 'long', day: 'numeric' });
}

const sections = parseSections(RELEASE_BODY);
const bannerUrl = detectBanner();
const changedFilesText =
  sections.files?.trim() || changedFilesList(previousTag(TAG), TAG);

const container = [];

const titleSection = {
  type: 9,
  components: [{ type: 10, content: '## Resource Update' }],
};
if (CFX_URL) {
  titleSection.accessory = { type: 2, style: 5, label: 'Cfx.re Portal', url: CFX_URL };
}
container.push(titleSection);

container.push({
  type: 10,
  content: [
    `**Resource Name:** \`${REPO_NAME}\``,
    `**Version:** \`${TAG}\``,
    `**Release Date:** \`${fmtDate(PUBLISHED_AT)}\``,
  ].join('\n'),
});

if (bannerUrl) {
  container.push({ type: 12, items: [{ media: { url: bannerUrl } }] });
}

const blocks = [];
if (sections.added)   blocks.push(`### 🟢 Added\n${unwrapSoftBreaks(sections.added)}`);
if (sections.changed) blocks.push(`### 🟡 Changed\n${unwrapSoftBreaks(sections.changed)}`);
if (sections.fixed)   blocks.push(`### 🔴 Fixed\n${unwrapSoftBreaks(sections.fixed)}`);
if (sections.removed) blocks.push(`### ⚫ Removed\n${unwrapSoftBreaks(sections.removed)}`);

if (blocks.length) {
  container.push({ type: 10, content: truncate(blocks.join('\n\n'), 2800) });
} else if (!sections.notes && !sections.files && RELEASE_BODY.trim()) {
  // Last-resort guard: a changelog entry that matched no heading at all still
  // gets posted whole rather than producing an empty announcement.
  container.push({
    type: 10,
    content: truncate(`### 📝 What's New\n${unwrapSoftBreaks(RELEASE_BODY).trim()}`, 2800),
  });
}

if (changedFilesText) {
  container.push({
    type: 10,
    content: `### 📁 Changed Files\n\`\`\`\n${truncate(changedFilesText, 900)}\n\`\`\``,
  });
}

if (sections.notes) {
  container.push({
    type: 10,
    content: truncate(`### 📝 Notes\n${unwrapSoftBreaks(sections.notes)}`, 800),
  });
}

const buttons = [];
if (STORE_URL) buttons.push({ type: 2, style: 5, label: 'Buy Now',              url: STORE_URL });
if (DOCS_URL)  buttons.push({ type: 2, style: 5, label: 'Install Instructions', url: DOCS_URL });
buttons.push(  { type: 2, style: 5, label: 'Download Now', url: RELEASE_URL });
if (buttons.length) {
  container.push({ type: 14 });
  container.push({ type: 1, components: buttons });
}

const payload = {
  flags: 1 << 15,
  components: [{ type: 17, accent_color: COLOR_INT, components: container }],
};

const rawPingIds = (env.DISCORD_PING_ROLE_IDS || '')
  .split(',').map((s) => s.trim()).filter(Boolean);

if (rawPingIds.length) {
  // Hard rule: never ping @everyone or @here. People complained, so we strip
  // those tokens here. We also fetch the channel's guild ID so a role ID that
  // happens to equal the guild ID (which IS the @everyone role) is dropped too.
  let guildId = null;
  if (!env.DRY_RUN) {
    try {
      const cr = await fetch(`https://discord.com/api/v10/channels/${CHANNEL_ID}`, {
        headers: { 'Authorization': `Bot ${TOKEN}` },
      });
      if (cr.ok) guildId = (await cr.json()).guild_id || null;
    } catch { /* fall back to plain role mentions */ }
  }

  const roleMentionIds = [];
  const tokens = [];

  for (const raw of rawPingIds) {
    const v = raw.toLowerCase().replace(/^@/, '');
    if (v === 'everyone' || v === 'here' || (guildId && raw === guildId)) {
      console.log(`Skipping ping token "${raw}" — @everyone/@here pings are disabled.`);
      continue;
    }
    tokens.push(`<@&${raw}>`);
    roleMentionIds.push(raw);
  }

  if (tokens.length) {
    // Components V2 forbids the legacy `content` field — the ping has to live
    // inside a Text Display component. Prepend one above the Container so the
    // mention renders just above the embed.
    payload.components.unshift({ type: 10, content: tokens.join(' ') });
    // `parse: []` explicitly forbids @everyone/@here even if a future bug puts
    // those strings into the content; `roles` whitelists exactly the IDs above.
    payload.allowed_mentions = { parse: [], roles: roleMentionIds };
  }
}

if (env.DRY_RUN) {
  console.log(`DRY_RUN — would post to channel ${CHANNEL_ID}. Payload:`);
  console.log(JSON.stringify(payload, null, 2));
  process.exit(0);
}

const res = await fetch(`https://discord.com/api/v10/channels/${CHANNEL_ID}/messages`, {
  method: 'POST',
  headers: {
    'Authorization': `Bot ${TOKEN}`,
    'Content-Type': 'application/json',
    'User-Agent': `${BRAND_NAME}-ReleaseAnnouncer (https://github.com/${REPO_FULL})`,
  },
  body: JSON.stringify(payload),
});

if (!res.ok) {
  console.error('Discord API error', res.status, await res.text());
  console.error('Channel:', CHANNEL_ID);
  console.error('Payload:', JSON.stringify(payload, null, 2));
  process.exit(1);
}

const msg = await res.json();
console.log(`Posted to channel ${CHANNEL_ID}: message ${msg.id}`);
