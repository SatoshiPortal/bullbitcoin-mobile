import { readFile, writeFile } from 'node:fs/promises';
import { setTimeout } from 'node:timers/promises';
import { execFileSync } from 'node:child_process';
import { get } from 'node:https';
import { chainHosts, rpc } from './rpc.mjs';

process.on('SIGTERM', () => process.exit(0));
process.umask(0o077);

async function waitFor(name, check) {
  for (let attempt = 1; ; attempt++) {
    try {
      await check();
      return;
    } catch (error) {
      if (attempt === 60) throw new Error(`${name}: ${error.message}`);
      if (attempt === 1 || attempt % 10 === 0) {
        console.error(`Waiting for ${name}: ${error.message}`);
      }
      await setTimeout(2000);
    }
  }
}

async function prepareChain(chain, expectedNetwork) {
  const { chain: network } = await rpc(chain, 'getblockchaininfo');
  if (network !== expectedNetwork) throw new Error(`Refusing non-regtest chain: ${network}`);

  const loaded = await rpc(chain, 'listwallets');
  if (!loaded.includes('boltz')) {
    const { wallets } = await rpc(chain, 'listwalletdir');
    if (wallets.some(({ name }) => name === 'boltz')) {
      await rpc(chain, 'loadwallet', { filename: 'boltz', load_on_startup: true });
    } else {
      await rpc(chain, 'createwallet', { wallet_name: 'boltz', load_on_startup: true });
    }
  }

  const notifications = await rpc(chain, 'getzmqnotifications');
  const missing = ['pubrawtx', 'pubrawblock'].filter(
    (type) => !notifications.some((notification) => notification.type === type),
  );
  if (missing.length) {
    throw new Error(`${chainHosts[chain]} must publish ${missing.join(' and ')} over ZMQ`);
  }
}

async function waitForLndRpc() {
  const [ca, macaroon] = await Promise.all([
    readFile('/data/lnd/tls.cert'),
    readFile('/data/lnd/data/chain/bitcoin/regtest/admin.macaroon'),
  ]);
  // LND creates these files before GetInfo is available. Boltz can permanently skip LND if it connects during that gap.
  await new Promise((resolve, reject) => {
    const request = get('https://boltz-lnd:8080/v1/getinfo', {
      ca,
      headers: { 'Grpc-Metadata-macaroon': macaroon.toString('hex') },
      signal: AbortSignal.timeout(5000),
    }, (response) => {
      response.resume();
      if (response.statusCode === 200) resolve();
      else reject(new Error(`GetInfo returned HTTP ${response.statusCode}`));
    });
    request.on('error', reject);
  });
}

await Promise.all([
  waitFor('Bitcoin Core', () => prepareChain('BTC', 'regtest')),
  waitFor('Elements', () => prepareChain('LIQUID', 'liquidregtest')),
  waitFor('Postgres', () => execFileSync('pg_isready', [
    '-h', 'boltz-postgres', '-d', 'boltz', '-U', 'boltz', '-t', '3',
  ], { stdio: 'ignore' })),
  waitFor('LND RPC', waitForLndRpc),
]);

const template = await readFile('/etc/regtest-boltz/boltz.conf', 'utf8');
const config = template.replace(/"@(BTC|LIQUID)_RPC_(USER|PASSWORD)@"/g,
  (_, chain, key) => {
    const value = process.env[`${chain}_RPC_${key}`];
    if (!value) throw new Error(`Missing ${chain}_RPC_${key}`);
    return JSON.stringify(value);
  });
await writeFile('/boltz-data/boltz.conf', config, { mode: 0o600 });
process.execve(process.execPath, [
  process.execPath, '--trace-deprecation', '/boltz-backend/bin/boltzd',
  '--datadir', '/boltz-data', '--configpath', '/boltz-data/boltz.conf',
], process.env);
