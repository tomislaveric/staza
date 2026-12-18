/**
 * Dev sign-in: on a developer's own computer, sign in as a local account without a passkey or
 * email code. Only offered when dev tools are on, and only to requests that reach the server
 * directly from this computer (not through a proxy, not for a public host name), so it never
 * works on a shared stage even when dev tools are on there.
 */
export interface LocalRequestFacts {
  /** The socket's peer address, not a forwarded one. */
  remoteAddress: string | undefined;
  /** The Host header. */
  host: string | undefined;
  headers: Record<string, string | string[] | undefined>;
}

const loopbackAddresses = new Set(["127.0.0.1", "::1", "::ffff:127.0.0.1"]);
const localHostNames = new Set(["localhost", "127.0.0.1", "[::1]"]);
const proxyHeaders = ["x-forwarded-for", "x-forwarded-host", "forwarded", "x-real-ip"];

export const isLocalDevRequest = ({ remoteAddress, host, headers }: LocalRequestFacts): boolean => {
  if (!remoteAddress || !loopbackAddresses.has(remoteAddress)) return false;
  if (proxyHeaders.some((name) => headers[name] !== undefined)) return false;
  const hostName = host?.toLowerCase().replace(/:\d+$/, "");
  return hostName !== undefined && localHostNames.has(hostName);
};
