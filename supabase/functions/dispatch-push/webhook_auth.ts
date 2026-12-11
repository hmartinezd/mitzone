export function isAuthorizedWebhook(request: Request, expected: string | undefined): boolean {
  if (!expected) return false;
  const supplied = request.headers.get('x-mitzone-webhook-secret');
  return supplied !== null && supplied === expected;
}

export async function isSignedWebhook(
  request: Request,
  expected: string | undefined,
  source: string,
  id: string,
): Promise<boolean> {
  const timestamp = request.headers.get('x-mitzone-webhook-timestamp');
  const signature = request.headers.get('x-mitzone-webhook-signature');
  if (!expected || !timestamp || !/^\d{10}$/.test(timestamp) ||
      Math.abs(Date.now() / 1000 - Number(timestamp)) > 300 ||
      !signature || !/^[0-9a-f]{64}$/.test(signature)) return false;
  const bytes = Uint8Array.from(signature.match(/../g)!, pair => parseInt(pair, 16));
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    'raw', encoder.encode(expected), { name: 'HMAC', hash: 'SHA-256' }, false, ['verify'],
  );
  return crypto.subtle.verify('HMAC', key, bytes, encoder.encode(`${timestamp}:${source}:${id}`));
}
