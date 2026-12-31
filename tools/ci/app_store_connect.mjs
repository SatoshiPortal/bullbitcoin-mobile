import { createPrivateKey, sign } from 'node:crypto';
import { setTimeout as sleep } from 'node:timers/promises';
import { pathToFileURL } from 'node:url';

const origin = 'https://api.appstoreconnect.apple.com';
const bundleId = 'com.bullbitcoin.app';
const minute = 60_000;
const unconfirmed = 'IPA uploaded and accepted by App Store Connect; processing still in progress or unconfirmed — check App Store Connect before re-running with a new build number.';

// Only errors constructed here, with fixed operation names and numeric HTTP
// status codes, can reach CI annotations. Never report response bodies or URLs.
class CheckError extends Error {
  constructor(message, status) {
    super(message);
    this.status = status;
  }
}

class TransientCheckError extends CheckError {}

export function createTokenSigner(env) {
  const keyId = env.APP_STORE_CONNECT_API_KEY_ID?.trim();
  const issuerId = env.APP_STORE_CONNECT_ISSUER_ID?.trim();
  if (!keyId || !issuerId) throw new CheckError('App Store Connect API identifiers are missing.');

  let key;
  try {
    // The pinned upload action passes its PKCS#8 PEM input straight to Node
    // crypto (and writes that same input to .p8), without unescaping it.
    const pem = env.APP_STORE_CONNECT_API_PRIVATE_KEY.trim();
    key = createPrivateKey(pem);
    if (key.asymmetricKeyType !== 'ec' || key.asymmetricKeyDetails.namedCurve !== 'prime256v1') {
      throw new Error('Expected a P-256 key');
    }
  } catch {
    throw new CheckError('Could not load the App Store Connect P-256 private key.');
  }

  const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url');
  const header = encode({ alg: 'ES256', kid: keyId, typ: 'JWT' });
  return (now = Math.floor(Date.now() / 1000)) => {
    const payload = encode({ iss: issuerId, aud: 'appstoreconnect-v1', iat: now, exp: now + 600 });
    const input = `${header}.${payload}`;
    const signature = sign('sha256', Buffer.from(input), { key, dsaEncoding: 'ieee-p1363' });
    return `${input}.${signature.toString('base64url')}`;
  };
}

function createClient(request, token, remaining) {
  return async function* list(endpoint, filters, label = endpoint) {
    let url = new URL(endpoint, origin);
    url.search = new URLSearchParams(filters);
    const visited = new Set();
    while (url) {
      if (visited.has(url.href)) throw new CheckError(`GET ${label} returned invalid pagination.`);
      visited.add(url.href);
      const timeout = Math.min(15_000, Math.floor(remaining()));
      if (timeout <= 0) throw new TransientCheckError(`GET ${label} exceeded the time limit.`);

      const authorization = `Bearer ${token()}`;
      let response;
      try {
        response = await request(url, {
          method: 'GET',
          redirect: 'error',
          headers: { Authorization: authorization },
          signal: AbortSignal.timeout(timeout),
        });
      } catch {
        throw new TransientCheckError(`GET ${label} could not be completed.`);
      }
      if (response.status !== 200) {
        const status = response.status;
        const transient = status === 408 || status === 429 || (status >= 500 && status < 600);
        const Failure = transient ? TransientCheckError : CheckError;
        throw new Failure(`GET ${label} returned HTTP ${status}.`, status);
      }

      let page;
      try {
        page = await response.json();
      } catch {
        throw new CheckError(`GET ${label} returned an unreadable response.`);
      }
      if (!Array.isArray(page?.data)) throw new CheckError(`GET ${label} returned an invalid response.`);
      yield* page.data;

      const next = page.links?.next;
      if (next == null) return;
      try {
        url = new URL(next, url);
        if (url.origin !== origin || url.pathname !== endpoint || url.username || url.password) {
          throw new Error('Unexpected pagination target');
        }
      } catch {
        throw new CheckError(`GET ${label} returned invalid pagination.`);
      }
    }
  };
}

async function findApp(list) {
  let id;
  for await (const app of list('/v1/apps', { 'filter[bundleId]': bundleId })) {
    if (app?.attributes?.bundleId !== bundleId) continue;
    if (id || typeof app.id !== 'string' || !/^[a-zA-Z0-9_-]+$/.test(app.id)) {
      throw new CheckError('GET /v1/apps did not identify exactly one matching application.');
    }
    id = app.id;
  }
  if (!id) throw new CheckError('GET /v1/apps did not identify exactly one matching application.');
  return id;
}

function buildFilters(id, version) {
  return {
    'filter[app]': id,
    'filter[preReleaseVersion.version]': version,
    'filter[preReleaseVersion.platform]': 'IOS',
  };
}

function buildParts(number) {
  if (typeof number !== 'string' || !/^\d+(?:\.\d+){0,2}$/.test(number)) {
    throw new CheckError('GET /v1/builds returned an invalid build number.');
  }
  return number.split('.').map(BigInt);
}

function compareBuilds(a, b) {
  for (let i = 0; i < 3; i++) {
    const difference = (a[i] ?? 0n) - (b[i] ?? 0n);
    if (difference !== 0n) return difference;
  }
  return 0n;
}

async function preflight(list, log, id, version, number) {
  // Apple TN2420: iOS build numbers increase within a release train; unlike
  // macOS they can be reused on a different train.
  const target = buildParts(number);
  for await (const build of list('/v1/builds', buildFilters(id, version))) {
    if (compareBuilds(buildParts(build?.attributes?.version), target) >= 0n) {
      throw new CheckError('Build number must be higher than existing builds in the same iOS release train.');
    }
  }

  const uploadsLabel = '/v1/apps/{id}/buildUploads';
  try {
    for await (const upload of list(`/v1/apps/${id}/buildUploads`, {
      'filter[cfBundleShortVersionString]': version,
      'filter[cfBundleVersion]': number,
      'filter[platform]': 'IOS',
    }, uploadsLabel)) {
      // Apple allows retry after an upload failure. A completed upload may
      // not be indexed by /builds yet.
      if (upload?.attributes?.state?.state !== 'FAILED') {
        throw new CheckError('This iOS build number already has an upload on the release train.');
      }
    }
  } catch (error) {
    if (!(error instanceof CheckError) || ![403, 404].includes(error.status)) throw error;
    log(`::warning::Preflight: ${error.message} Could not rule out an upload that is not listed in builds yet.`);
  }

  // Preserve the pinned upload action's Test Information check without
  // enabling its post-upload processing or metadata writes.
  const locales = list(`/v1/apps/${id}/betaAppLocalizations`, { limit: 1 }, '/v1/apps/{id}/betaAppLocalizations');
  const { value } = await locales.next();
  if (typeof value?.attributes?.locale !== 'string' || !value.attributes.locale.trim()) {
    throw new CheckError('TestFlight Test Information is missing a locale in App Store Connect.');
  }
}

async function poll(list, id, version, number, remaining, wait, log) {
  const filters = { ...buildFilters(id, version), 'filter[version]': number };
  while (remaining() > 0) {
    try {
      for await (const build of list('/v1/builds', filters)) {
        const state = build?.attributes?.processingState;
        if (state === 'VALID') {
          log('App Store Connect processing is VALID.');
          return 0;
        }
        if (state === 'INVALID' || state === 'FAILED') {
          log(`::error::App Store Connect rejected the uploaded IPA: processing is ${state}.`);
          return 1;
        }
      }
    } catch (error) {
      if (!(error instanceof TransientCheckError)) throw error;
    }
    const delay = Math.min(30_000, remaining());
    if (delay > 0) await wait(delay);
  }
  log(`::warning::${unconfirmed}`);
  return 0;
}

export async function run(mode, env, {
  fetch: request = fetch,
  now = () => performance.now(),
  sleep: wait = sleep,
  pollDuration = 10 * minute,
  log = console.log,
} = {}) {
  try {
    if (mode !== 'preflight' && mode !== 'poll') throw new CheckError('Expected preflight or poll.');
    const start = now();
    const remaining = () => start + (mode === 'poll' ? pollDuration : 2 * minute) - now();
    const version = env.ASC_VERSION;
    const number = env.BUILD_NUMBER;
    if (!version || !/^[1-9]\d*$/.test(number ?? '')) {
      throw new CheckError('Release version or build number is missing or invalid.');
    }
    const list = createClient(request, createTokenSigner(env), remaining);
    const id = await findApp(list);
    if (mode === 'poll') return await poll(list, id, version, number, remaining, wait, log);
    await preflight(list, log, id, version, number);
    log('App Store Connect preflight passed.');
    return 0;
  } catch (error) {
    const detail = error instanceof CheckError ? error.message : 'App Store Connect check could not be completed.';
    if (mode === 'poll') {
      log(`::warning::${unconfirmed} ${detail}`);
      return 0;
    }
    log(`::error::Preflight: ${detail}`);
    return 1;
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  process.exitCode = await run(process.argv[2], process.env);
}
