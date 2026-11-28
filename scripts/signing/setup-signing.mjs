#!/usr/bin/env node
// Creates everything release.yml needs (bundle ID, distribution certificate, App Store
// provisioning profile) through the App Store Connect API and stores it as GitHub secrets.
// Runs on Windows with Node 18+ and no npm dependencies. Nothing secret is written inside
// the repo: key material goes to --out-dir (default %USERPROFILE%\.grandblade-signing).

import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';

const API = 'https://api.appstoreconnect.apple.com';

const HELP = `Usage: node scripts/signing/setup-signing.mjs [options]

Required:
  --key-file <path>    AuthKey_XXXX.p8 downloaded from App Store Connect
  --key-id <id>        Key ID of that API key
  --issuer-id <id>     Issuer ID (App Store Connect > Integrations)
  --team-id <id>       Apple Developer Team ID (Membership details)

Optional:
  --bundle-id <id>     default com.grandblademedia.grandblade
  --app-name <name>    default "Grand Blade"
  --out-dir <dir>      default ~/.grandblade-signing (keep it outside the repo)
  --repo <owner/name>  default: detected with gh
  --skip-secrets       do everything except set the GitHub secrets
  --dry-run            print the plan and API calls; make no network calls at all
  --self-test          offline check of JWT signing, openssl and p12 creation
  --help               show this text
`;

// ---------------------------------------------------------------- args

function parseArgs(argv) {
  const out = { flags: new Set(), opts: {} };
  const valued = new Set(['key-file', 'key-id', 'issuer-id', 'team-id', 'bundle-id', 'app-name', 'out-dir', 'repo']);
  const bool = new Set(['skip-secrets', 'dry-run', 'self-test', 'help']);
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (!a.startsWith('--')) throw new Error(`Unexpected argument: ${a}`);
    const name = a.slice(2);
    if (bool.has(name)) out.flags.add(name);
    else if (valued.has(name)) {
      if (i + 1 >= argv.length) throw new Error(`--${name} needs a value`);
      out.opts[name] = argv[++i];
    } else throw new Error(`Unknown option: ${a}`);
  }
  return out;
}

// ---------------------------------------------------------------- crypto helpers

const b64url = (buf) => Buffer.from(buf).toString('base64url');

function makeJwt({ keyPem, keyId, issuerId, now = Math.floor(Date.now() / 1000) }) {
  const header = { alg: 'ES256', kid: keyId, typ: 'JWT' };
  const payload = { iss: issuerId, iat: now, exp: now + 1200, aud: 'appstoreconnect-v1' };
  const data = `${b64url(JSON.stringify(header))}.${b64url(JSON.stringify(payload))}`;
  const sig = crypto.sign('sha256', Buffer.from(data), { key: keyPem, dsaEncoding: 'ieee-p1363' });
  return `${data}.${b64url(sig)}`;
}

function run(cmd, args, opts = {}) {
  return spawnSync(cmd, args, { encoding: 'utf8', windowsHide: true, ...opts });
}

function findOpenssl() {
  const candidates = [
    'openssl',
    'C:\\Program Files\\Git\\usr\\bin\\openssl.exe',
    'C:\\Program Files\\Git\\mingw64\\bin\\openssl.exe',
  ];
  for (const c of candidates) {
    if (c !== 'openssl' && !fs.existsSync(c)) continue;
    const r = run(c, ['version']);
    if (r.status === 0) return { path: c, version: r.stdout.trim() };
  }
  return null;
}

function openssl(bin, args, what) {
  const r = run(bin, args);
  if (r.status !== 0) {
    throw new Error(`openssl failed (${what}): ${(r.stderr || r.stdout || r.error?.message || '').trim()}`);
  }
  return r;
}

// Builds a PKCS#12 that macOS `security import` accepts (legacy algorithms).
function makeLegacyP12(bin, { key, cert, out, password }) {
  const base = ['pkcs12', '-export', '-inkey', key, '-in', cert, '-out', out, '-passout', `pass:${password}`,
    '-certpbe', 'PBE-SHA1-3DES', '-keypbe', 'PBE-SHA1-3DES', '-macalg', 'sha1'];
  let r = run(bin, base);
  if (r.status !== 0) r = run(bin, [...base, '-legacy']);
  if (r.status !== 0) throw new Error(`openssl pkcs12 failed: ${(r.stderr || '').trim()}`);
}

function p12Opens(bin, p12, password) {
  const base = ['pkcs12', '-in', p12, '-nokeys', '-passin', `pass:${password}`];
  let r = run(bin, base);
  if (r.status !== 0) r = run(bin, [...base, '-legacy']);
  return r.status === 0;
}

function randomPassword(len = 24) {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
  let s = '';
  for (let i = 0; i < len; i++) s += chars[crypto.randomInt(chars.length)];
  return s;
}

// ---------------------------------------------------------------- self test

function selfTest() {
  let failed = 0;
  const check = (name, fn) => {
    try {
      const detail = fn();
      console.log(`PASS  ${name}${detail ? ` (${detail})` : ''}`);
    } catch (e) {
      failed++;
      console.log(`FAIL  ${name}: ${e.message}`);
    }
  };

  check('JWT ES256 sign + verify', () => {
    const { privateKey, publicKey } = crypto.generateKeyPairSync('ec', { namedCurve: 'P-256' });
    const pem = privateKey.export({ type: 'pkcs8', format: 'pem' });
    const jwt = makeJwt({ keyPem: pem, keyId: 'TESTKEY123', issuerId: '00000000-0000-0000-0000-000000000000' });
    const [h, p, s] = jwt.split('.');
    const header = JSON.parse(Buffer.from(h, 'base64url').toString());
    const payload = JSON.parse(Buffer.from(p, 'base64url').toString());
    if (header.alg !== 'ES256' || header.kid !== 'TESTKEY123' || header.typ !== 'JWT') throw new Error('bad header');
    if (payload.aud !== 'appstoreconnect-v1' || payload.exp - payload.iat !== 1200) throw new Error('bad payload');
    const sig = Buffer.from(s, 'base64url');
    if (sig.length !== 64) throw new Error(`signature is ${sig.length} bytes, expected 64`);
    const ok = crypto.verify('sha256', Buffer.from(`${h}.${p}`), { key: publicKey, dsaEncoding: 'ieee-p1363' }, sig);
    if (!ok) throw new Error('signature did not verify');
  });

  const ossl = findOpenssl();
  check('find openssl', () => {
    if (!ossl) throw new Error('openssl not found (PATH or Git for Windows)');
    return `${ossl.path}: ${ossl.version}`;
  });

  if (ossl) {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'gb-selftest-'));
    try {
      const f = (n) => path.join(dir, n);
      const pw = randomPassword();
      check('RSA key + CSR', () => {
        openssl(ossl.path, ['genrsa', '-out', f('key.pem'), '2048'], 'genrsa');
        openssl(ossl.path, ['req', '-new', '-key', f('key.pem'), '-out', f('req.csr'), '-subj', '/CN=Grand Blade Distribution'], 'req');
        if (!fs.readFileSync(f('req.csr'), 'utf8').includes('BEGIN CERTIFICATE REQUEST')) throw new Error('CSR malformed');
      });
      check('self-signed cert', () => {
        openssl(ossl.path, ['x509', '-req', '-in', f('req.csr'), '-signkey', f('key.pem'), '-days', '1', '-out', f('cert.pem')], 'x509');
      });
      check('legacy-algorithm p12 opens', () => {
        makeLegacyP12(ossl.path, { key: f('key.pem'), cert: f('cert.pem'), out: f('t.p12'), password: pw });
        if (!p12Opens(ossl.path, f('t.p12'), pw)) throw new Error('p12 would not open with its password');
      });
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  }

  const gh = run('gh', ['--version']);
  if (gh.status === 0) console.log(`PASS  gh on PATH (${gh.stdout.split('\n')[0]})`);
  else console.log('WARN  gh not on PATH: secrets cannot be set automatically (use --skip-secrets)');

  console.log(failed ? `\n${failed} check(s) FAILED` : '\nAll checks PASSED');
  return failed ? 1 : 0;
}

// ---------------------------------------------------------------- App Store Connect API

function makeClient({ keyPem, keyId, issuerId }) {
  return async function api(method, route, body) {
    const jwt = makeJwt({ keyPem, keyId, issuerId });
    const res = await fetch(`${API}${route}`, {
      method,
      headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' },
      body: body ? JSON.stringify(body) : undefined,
    });
    const text = await res.text();
    let json = null;
    try { json = text ? JSON.parse(text) : null; } catch { /* not JSON */ }
    if (!res.ok) {
      const errs = (json?.errors || []).map((e) => `${e.status} ${e.code}: ${e.title}${e.detail ? ` - ${e.detail}` : ''}`);
      const err = new Error(`${method} ${route} failed (HTTP ${res.status})\n  ${errs.join('\n  ') || text.slice(0, 500)}`);
      err.status = res.status;
      err.apiText = errs.join(' ') || text;
      throw err;
    }
    return json;
  };
}

async function ensureBundleId(api, { bundleId, appName }) {
  const list = await api('GET', `/v1/bundleIds?filter[identifier]=${encodeURIComponent(bundleId)}&limit=200`);
  const exact = (list.data || []).find((b) => b.attributes.identifier === bundleId);
  if (exact) {
    console.log(`Bundle ID exists: ${bundleId}`);
    return exact.id;
  }
  const created = await api('POST', '/v1/bundleIds', {
    data: { type: 'bundleIds', attributes: { identifier: bundleId, name: appName, platform: 'IOS' } },
  });
  console.log(`Created bundle ID: ${bundleId}`);
  return created.data.id;
}

async function ensureCertificate(api, { outDir, bin }) {
  const p12 = path.join(outDir, 'dist.p12');
  const idFile = path.join(outDir, 'dist-cert-id.txt');
  const pwFile = path.join(outDir, 'dist-password.txt');
  if (fs.existsSync(p12) && fs.existsSync(idFile) && fs.existsSync(pwFile)) {
    const id = fs.readFileSync(idFile, 'utf8').trim();
    try {
      await api('GET', `/v1/certificates/${id}`);
      console.log(`Reusing distribution certificate ${id} from ${outDir}`);
      return { id, p12, password: fs.readFileSync(pwFile, 'utf8').trim() };
    } catch (e) {
      if (e.status !== 404) throw e;
      console.log('Saved certificate no longer exists at Apple; making a new one.');
    }
  }
  if (!bin) throw new Error('openssl not found. Install Git for Windows (it bundles openssl) and retry.');

  const f = (n) => path.join(outDir, n);
  openssl(bin, ['genrsa', '-out', f('dist-key.pem'), '2048'], 'genrsa');
  openssl(bin, ['req', '-new', '-key', f('dist-key.pem'), '-out', f('dist.csr'), '-subj', '/CN=Grand Blade Distribution'], 'req');
  const csr = fs.readFileSync(f('dist.csr'), 'utf8');

  let created;
  try {
    created = await api('POST', '/v1/certificates', {
      data: { type: 'certificates', attributes: { certificateType: 'DISTRIBUTION', csrContent: csr } },
    });
  } catch (e) {
    if (/maximum|limit|too many|already have/i.test(e.apiText || '')) {
      throw new Error(`${e.message}\n\nYour team already has the maximum number of distribution certificates.\n` +
        'Revoke an old one you no longer use at https://developer.apple.com/account/resources/certificates/list\n' +
        'then run this script again. Nothing was revoked automatically.');
    }
    throw e;
  }
  const certId = created.data.id;
  fs.writeFileSync(f('dist.cer'), Buffer.from(created.data.attributes.certificateContent, 'base64'));
  openssl(bin, ['x509', '-inform', 'der', '-in', f('dist.cer'), '-out', f('dist-cert.pem')], 'x509 der->pem');
  const password = randomPassword();
  makeLegacyP12(bin, { key: f('dist-key.pem'), cert: f('dist-cert.pem'), out: p12, password });
  fs.writeFileSync(pwFile, password);
  fs.writeFileSync(idFile, certId);
  console.log(`Created distribution certificate ${certId}`);
  return { id: certId, p12, password };
}

function stamp() {
  const d = new Date();
  const p = (n) => String(n).padStart(2, '0');
  return `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}`;
}

async function createProfile(api, { bundleIdRes, certId, outDir }) {
  const name = `Grand Blade App Store ${stamp()}`;
  const res = await api('POST', '/v1/profiles', {
    data: {
      type: 'profiles',
      attributes: { name, profileType: 'IOS_APP_STORE' },
      relationships: {
        bundleId: { data: { type: 'bundleIds', id: bundleIdRes } },
        certificates: { data: [{ type: 'certificates', id: certId }] },
      },
    },
  });
  const file = path.join(outDir, 'profile.mobileprovision');
  fs.writeFileSync(file, Buffer.from(res.data.attributes.profileContent, 'base64'));
  console.log(`Created provisioning profile "${name}"`);
  return { file, name };
}

function setSecret(repo, name, value) {
  const r = run('gh', ['secret', 'set', name, '--repo', repo], { input: value });
  if (r.status !== 0) throw new Error(`gh secret set ${name} failed: ${(r.stderr || r.error?.message || '').trim()}`);
  console.log(`  set ${name}`);
}

// ---------------------------------------------------------------- main

async function main() {
  const { flags, opts } = parseArgs(process.argv.slice(2));
  if (flags.has('help')) { console.log(HELP); return 0; }
  if (flags.has('self-test')) return selfTest();

  const missing = ['key-file', 'key-id', 'issuer-id', 'team-id'].filter((k) => !opts[k]);
  if (missing.length) {
    console.error(`Missing required option(s): ${missing.map((m) => '--' + m).join(', ')}\n\n${HELP}`);
    return 2;
  }
  const bundleId = opts['bundle-id'] || 'com.grandblademedia.grandblade';
  const appName = opts['app-name'] || 'Grand Blade';
  const outDir = opts['out-dir'] || path.join(os.homedir(), '.grandblade-signing');
  const dry = flags.has('dry-run');
  const skipSecrets = flags.has('skip-secrets');

  let repo = opts.repo;
  if (!repo && !skipSecrets) {
    const r = run('gh', ['repo', 'view', '--json', 'nameWithOwner', '-q', '.nameWithOwner']);
    repo = r.status === 0 ? r.stdout.trim() : '';
    if (!repo && !dry) throw new Error('Could not detect the repo with gh. Pass --repo owner/name or use --skip-secrets.');
  }

  const secretNames = ['ASC_KEY_ID', 'ASC_ISSUER_ID', 'ASC_KEY_P8_BASE64', 'DIST_CERT_P12_BASE64', 'DIST_CERT_PASSWORD', 'PROFILE_BASE64', 'APPLE_TEAM_ID'];

  if (dry) {
    console.log('DRY RUN: no network calls, nothing written.\n');
    console.log(`Key file : ${opts['key-file']}\nOut dir  : ${outDir}\nBundle ID: ${bundleId} (${appName})\nRepo     : ${repo || '(none, --skip-secrets)'}\n`);
    console.log('Plan:');
    console.log(`  1. GET  /v1/bundleIds?filter[identifier]=${bundleId}  (POST /v1/bundleIds if no exact match)`);
    console.log('  2. Reuse dist.p12 if GET /v1/certificates/<id> still works, otherwise:');
    console.log('       openssl genrsa + req (CSR), POST /v1/certificates (DISTRIBUTION), build legacy dist.p12');
    console.log('  3. POST /v1/profiles (IOS_APP_STORE) and save profile.mobileprovision');
    console.log(skipSecrets ? '  4. (skipped) set GitHub secrets' : `  4. gh secret set on ${repo}: ${secretNames.join(', ')}`);
    return 0;
  }

  const keyPem = fs.readFileSync(opts['key-file'], 'utf8');
  fs.mkdirSync(outDir, { recursive: true });
  const bin = findOpenssl()?.path;
  const api = makeClient({ keyPem, keyId: opts['key-id'], issuerId: opts['issuer-id'] });

  const bundleRes = await ensureBundleId(api, { bundleId, appName });
  const cert = await ensureCertificate(api, { outDir, bin });
  const profile = await createProfile(api, { bundleIdRes: bundleRes, certId: cert.id, outDir });

  if (!skipSecrets) {
    console.log(`Setting GitHub secrets on ${repo}:`);
    const values = {
      ASC_KEY_ID: opts['key-id'],
      ASC_ISSUER_ID: opts['issuer-id'],
      ASC_KEY_P8_BASE64: fs.readFileSync(opts['key-file']).toString('base64'),
      DIST_CERT_P12_BASE64: fs.readFileSync(cert.p12).toString('base64'),
      DIST_CERT_PASSWORD: cert.password,
      PROFILE_BASE64: fs.readFileSync(profile.file).toString('base64'),
      APPLE_TEAM_ID: opts['team-id'],
    };
    for (const n of secretNames) setSecret(repo, n, values[n]);
  }

  console.log('\nSummary');
  console.log(`  Bundle ID : ${bundleId}`);
  console.log(`  Certificate: ${cert.id}`);
  console.log(`  Profile   : ${profile.name}`);
  console.log(`  Files in  : ${outDir} (keep private, never commit)`);
  console.log(skipSecrets ? '  Secrets   : skipped' : `  Secrets   : 7 set on ${repo}`);
  console.log('\nNext: in App Store Connect create the app record (My Apps > + > New App) choosing this bundle ID,');
  console.log('then run the release workflow:  gh workflow run release.yml');
  return 0;
}

main().then((code) => process.exit(code), (e) => {
  console.error(`\nERROR: ${e.message}`);
  process.exit(1);
});
