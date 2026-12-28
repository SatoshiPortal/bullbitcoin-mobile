import assert from 'node:assert/strict';
import { generateKeyPairSync, verify } from 'node:crypto';
import { test } from 'node:test';

import { createTokenSigner, run } from '../ci/app_store_connect.mjs';

const { privateKey, publicKey } = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
const pem = privateKey.export({ type: 'pkcs8', format: 'pem' });
const env = {
  APP_STORE_CONNECT_API_KEY_ID: 'KEY_ID_SENTINEL',
  APP_STORE_CONNECT_ISSUER_ID: 'ISSUER_SENTINEL',
  APP_STORE_CONNECT_API_PRIVATE_KEY: pem,
  ASC_VERSION: '6.13.0',
  BUILD_NUMBER: '42',
};

test('JWTs use ES256 with a 64-byte IEEE-P1363 signature and a short lifetime', () => {
  const now = 1_800_000_000;
  for (const value of [pem, pem.replace(/\n/g, '\r\n')]) {
    const sign = createTokenSigner({ ...env, APP_STORE_CONNECT_API_PRIVATE_KEY: value });
    const [header, payload, signature] = sign(now).split('.');
    const decode = part => JSON.parse(Buffer.from(part, 'base64url'));
    assert.deepEqual(decode(header), { alg: 'ES256', kid: env.APP_STORE_CONNECT_API_KEY_ID, typ: 'JWT' });
    const claims = decode(payload);
    assert.equal(claims.iss, env.APP_STORE_CONNECT_ISSUER_ID);
    assert.equal(claims.aud, 'appstoreconnect-v1');
    assert.equal(claims.iat, now);
    assert.ok(claims.exp > now && claims.exp - now <= 15 * 60);
    const bytes = Buffer.from(signature, 'base64url');
    assert.equal(bytes.length, 64);
    assert.ok(verify('sha256', Buffer.from(`${header}.${payload}`),
      { key: publicKey, dsaEncoding: 'ieee-p1363' }, bytes));
  }
});

test('JWT signing rejects PEMs with escaped line breaks', () => {
  for (const newline of ['\\n', '\\r\\n']) {
    const value = pem.replace(/\n/g, newline);
    assert.throws(() => createTokenSigner({ ...env, APP_STORE_CONNECT_API_PRIVATE_KEY: value }),
      /Could not load the App Store Connect P-256 private key/);
  }
});

const bundleId = 'com.bullbitcoin.app';
const api = 'https://api.appstoreconnect.apple.com';
const uploads = '/v1/apps/app-id/buildUploads';
const localizations = '/v1/apps/app-id/betaAppLocalizations';
const json = (data, next) => Response.json({ data, links: { next } });
const apps = () => json([{ id: 'app-id', attributes: { bundleId } }]);
const build = (version, processingState) => ({ attributes: { version, processingState } });
const upload = state => ({
  attributes: { cfBundleShortVersionString: '6.13.0', cfBundleVersion: '42', platform: 'IOS', state: { state } },
});

function harness(overrides = {}, environment = env) {
  const urls = [];
  const messages = [];
  const tokens = [];
  const delays = [];
  let time = 0;
  const defaults = {
    '/v1/apps': apps,
    '/v1/builds': () => json([]),
    [uploads]: () => json([]),
    [localizations]: () => json([{ attributes: { locale: 'en-US' } }]),
  };
  return {
    urls, messages, tokens, delays,
    run: mode => run(mode, environment, {
      now: () => time,
      sleep: async ms => { delays.push(ms); time += ms; },
      pollDuration: 65_000,
      log: message => messages.push(message),
      fetch: async (url, options) => {
        urls.push(url);
        tokens.push(options.headers.Authorization.slice('Bearer '.length));
        assert.equal(url.origin, api);
        assert.equal(options.method, 'GET');
        assert.equal(options.redirect, 'error');
        return (overrides[url.pathname] ?? defaults[url.pathname])(url);
      },
    }),
  };
}

test('preflight checks exactly one app, the iOS release train, pending uploads and Test Information', async () => {
  const h = harness();
  assert.equal(await h.run('preflight'), 0);
  assert.deepEqual(h.urls.map(url => url.pathname), ['/v1/apps', '/v1/builds', uploads, localizations]);
  assert.equal(h.urls[0].searchParams.get('filter[bundleId]'), bundleId);
  assert.equal(h.urls[1].searchParams.get('filter[app]'), 'app-id');
  assert.equal(h.urls[1].searchParams.get('filter[preReleaseVersion.platform]'), 'IOS');
  assert.equal(h.urls[1].searchParams.get('filter[preReleaseVersion.version]'), '6.13.0');
  assert.equal(h.urls[2].searchParams.get('filter[cfBundleShortVersionString]'), '6.13.0');
  assert.equal(h.urls[2].searchParams.get('filter[cfBundleVersion]'), '42');
  assert.equal(h.urls[2].searchParams.get('filter[platform]'), 'IOS');
  const noLocale = harness({ [localizations]: () => json([]) });
  assert.equal(await noLocale.run('preflight'), 1);
  assert.match(noLocale.messages[0], /Test Information/);
});

test('preflight fails immediately and does not leak credentials or raw error bodies', async () => {
  const raw = 'Raw Apple error detail\n::error::injected';
  for (const endpoint of ['/v1/apps', '/v1/builds']) {
    for (const status of [401, 403]) {
      const h = harness({ [endpoint]: () => Response.json({
        errors: [{ code: 'NOT_AUTHORIZED', detail: raw }], key: pem, token: h.tokens.at(-1),
      }, { status }) });
      assert.equal(await h.run('preflight'), 1);
      assert.equal(h.urls.length, endpoint === '/v1/apps' ? 1 : 2);
      assert.deepEqual(h.messages, [`::error::Preflight: GET ${endpoint} returned HTTP ${status}.`]);
    }
  }
  const invalid = harness({}, { ...env, APP_STORE_CONNECT_API_PRIVATE_KEY: raw });
  assert.equal(await invalid.run('preflight'), 1);
  assert.deepEqual(invalid.messages, ['::error::Preflight: Could not load the App Store Connect P-256 private key.']);
  assert.equal(invalid.urls.length, 0);
});

test('preflight ignores apps with a bundle ID that only shares the requested prefix', async () => {
  const h = harness({ '/v1/apps': () => json([
    { id: 'beta-app-id', attributes: { bundleId: `${bundleId}.beta` } },
    { id: 'app-id', attributes: { bundleId } },
  ]) });
  assert.equal(await h.run('preflight'), 0);
  assert.equal(h.urls[1].searchParams.get('filter[app]'), 'app-id');
});

test('preflight rejects zero or multiple exact matches and malformed exact-match IDs', async () => {
  for (const handler of [
    () => json([]),
    () => json([{ id: 'beta-app-id', attributes: { bundleId: `${bundleId}.beta` } }]),
    () => json([{ id: 'invalid/id', attributes: { bundleId } }]),
    () => json([{ id: 42, attributes: { bundleId } }]),
    url => json([{ id: 'app-id', attributes: { bundleId } }],
      url.searchParams.has('cursor') ? undefined : `${api}/v1/apps?cursor=next`),
  ]) {
    const h = harness({ '/v1/apps': handler });
    assert.equal(await h.run('preflight'), 1);
    assert.ok(h.urls.every(url => url.pathname === '/v1/apps'));
  }
});

test('preflight rejects duplicate and lower build numbers in the same train, including on later pages', async () => {
  for (const number of ['42', '42.0.0', '42.1', '100']) {
    const h = harness({ '/v1/builds': url => url.searchParams.has('cursor')
      ? json([build(number, 'VALID')])
      : json([build('9.9', 'VALID')], `${api}/v1/builds?cursor=next`) });
    assert.equal(await h.run('preflight'), 1);
    assert.equal(h.urls.length, 3);
    assert.match(h.messages[0], /same iOS release train/);
  }
  const h = harness({ '/v1/builds': () => json([build('9.9', 'VALID')]) });
  assert.equal(await h.run('preflight'), 0);
});

test('preflight rejects an active upload, even before it appears in builds', async () => {
  for (const state of ['AWAITING_UPLOAD', 'PROCESSING', 'COMPLETE']) {
    const h = harness({ [uploads]: () => json([upload(state)]) });
    assert.equal(await h.run('preflight'), 1);
    assert.match(h.messages[0], /already has an upload/);
  }
  const h = harness({ [uploads]: () => json([upload('FAILED')]) });
  assert.equal(await h.run('preflight'), 0);
});

test('preflight warns when the optional upload listing is forbidden or unavailable', async () => {
  for (const status of [403, 404]) {
    const h = harness({ [uploads]: () => new Response('SECRET_BODY', { status }) });
    assert.equal(await h.run('preflight'), 0);
    assert.match(h.messages[0], /^::warning::Preflight: GET \/v1\/apps\/\{id\}\/buildUploads returned HTTP (403|404)\./);
    assert.equal(h.urls.at(-1).pathname, localizations);
    assert.ok(!h.messages.join().includes('SECRET_BODY'));
  }
  for (const status of [401, 429, 500]) {
    const h = harness({ [uploads]: () => new Response(null, { status }) });
    assert.equal(await h.run('preflight'), 1);
  }
});

test('preflight never follows pagination to another host or endpoint', async () => {
  for (const next of ['https://other.example/v1/builds?sentinel', `${api}/v1/other?sentinel`]) {
    const h = harness({ '/v1/builds': () => json([], next) });
    assert.equal(await h.run('preflight'), 1);
    assert.equal(h.urls.length, 2);
    assert.deepEqual(h.messages, ['::error::Preflight: GET /v1/builds returned invalid pagination.']);
  }
});

test('poll waits for indexing and processing, using a fresh JWT on each exact-build request', async () => {
  const states = [undefined, 'PROCESSING', 'VALID'];
  const h = harness({ '/v1/builds': () => {
    const state = states.shift();
    return json(state ? [build('42', state)] : []);
  } });
  assert.equal(await h.run('poll'), 0);
  assert.match(h.messages[0], /processing is VALID/);
  assert.equal(h.urls.length, 4);
  assert.equal(new Set(h.tokens).size, 4);
  for (const url of h.urls.slice(1)) {
    assert.equal(url.pathname, '/v1/builds');
    assert.equal(url.searchParams.get('filter[version]'), '42');
    assert.equal(url.searchParams.get('filter[preReleaseVersion.version]'), '6.13.0');
    assert.equal(url.searchParams.get('filter[preReleaseVersion.platform]'), 'IOS');
  }
});

test('poll fails on INVALID or FAILED without retrying', async () => {
  for (const state of ['INVALID', 'FAILED']) {
    const h = harness({ '/v1/builds': () => json([build('42', state)]) });
    assert.equal(await h.run('poll'), 1);
    assert.match(h.messages[0], new RegExp(`^::error::.*${state}`));
    assert.equal(h.urls.length, 2);
  }
});

test('poll retries transient network and HTTP failures before a VALID build', async () => {
  for (const handler of [
    () => { throw new Error('Network timeout'); },
    () => new Response(null, { status: 429 }),
    () => new Response(null, { status: 502 }),
  ]) {
    let attempts = 0;
    const h = harness({ '/v1/builds': () => ++attempts === 1 ? handler() : json([build('42', 'VALID')]) });
    assert.equal(await h.run('poll'), 0);
    assert.deepEqual(h.messages, ['App Store Connect processing is VALID.']);
    assert.deepEqual(h.delays, [30_000]);
    assert.equal(attempts, 2);
  }
});

test('poll exits successfully with a sanitized warning on timeout, network failure or HTTP failure', async () => {
  for (const [handler, count] of [
    [() => json([]), 4],
    [() => json([build('42', 'PROCESSING')]), 4],
    [() => { throw new Error('SECRET_BODY'); }, 4],
    [() => new Response('SECRET_BODY', { status: 503 }), 4],
    [() => new Response('SECRET_BODY', { status: 429 }), 4],
    [() => new Response('SECRET_BODY', { status: 401 }), 2],
    [() => new Response('SECRET_BODY', { status: 200 }), 2],
  ]) {
    const h = harness({ '/v1/builds': handler });
    assert.equal(await h.run('poll'), 0);
    assert.equal(h.urls.length, count);
    assert.deepEqual(h.delays, count === 4 ? [30_000, 30_000, 5_000] : []);
    assert.match(h.messages[0], /^::warning::IPA uploaded and accepted by App Store Connect; processing still in progress or unconfirmed/);
    assert.ok(!h.messages.join().includes('SECRET_BODY'));
    for (const token of h.tokens) assert.ok(!h.messages.join().includes(token));
  }
});
