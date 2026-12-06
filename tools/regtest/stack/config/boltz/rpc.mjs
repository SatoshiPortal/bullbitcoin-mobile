import { pathToFileURL } from 'node:url';

export const chainHosts = { BTC: 'bitcoin', LIQUID: 'elements' };
const chainPorts = { BTC: 18443, LIQUID: 18884 };

export async function rpc(chain, method, params = [], wallet = '') {
  const host = chainHosts[chain];
  const port = chainPorts[chain];
  const user = process.env[`${chain}_RPC_USER`];
  const password = process.env[`${chain}_RPC_PASSWORD`];
  if (!host || !port || !user || !password) {
    throw new Error(`Missing ${chain} RPC settings`);
  }

  const path = wallet ? `/wallet/${encodeURIComponent(wallet)}` : '/';
  const response = await fetch(`http://${host}:${port}${path}`, {
    method: 'POST',
    headers: {
      Authorization: `Basic ${Buffer.from(`${user}:${password}`).toString('base64')}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ jsonrpc: '1.0', id: 'bull-boltz', method, params }),
    signal: AbortSignal.timeout(5000),
  });
  if (response.status === 401) throw new Error(`${chain} RPC authentication failed`);
  const { error, result } = await response.json();
  if (error) throw new Error(`${chain} ${method}: ${error.message}`);
  return result;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [chain, wallet, method, params = '[]'] = process.argv.slice(2);
  try {
    console.log(JSON.stringify(await rpc(chain, method, JSON.parse(params), wallet)));
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
