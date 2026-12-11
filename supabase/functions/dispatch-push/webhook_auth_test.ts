import { assertEquals } from 'https://deno.land/std@0.224.0/assert/assert_equals.ts';
import { isAuthorizedWebhook } from './webhook_auth.ts';

Deno.test('rejects missing or incorrect webhook secret', () => {
  assertEquals(isAuthorizedWebhook(new Request('https://example.test'), undefined), false);
  assertEquals(isAuthorizedWebhook(new Request('https://example.test', { headers: { 'x-mitzone-webhook-secret': 'wrong' } }), 'expected'), false);
});

Deno.test('accepts the dedicated webhook secret', () => {
  assertEquals(isAuthorizedWebhook(new Request('https://example.test', { headers: { 'x-mitzone-webhook-secret': 'expected' } }), 'expected'), true);
});

Deno.test('queue signature is time-bound and scoped to one event', async () => {
  const { isSignedWebhook } = await import('./webhook_auth.ts');
  const encoder = new TextEncoder();
  const now = Math.floor(Date.now() / 1000);
  const key = await crypto.subtle.importKey(
    'raw', encoder.encode('fixture'), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'],
  );
  async function request(timestamp: number) {
    const bytes = await crypto.subtle.sign('HMAC', key, encoder.encode(`${timestamp}:notifications:fixture-id`));
    return new Request('https://example.test', { headers: {
      'x-mitzone-webhook-timestamp': String(timestamp),
      'x-mitzone-webhook-signature': Array.from(new Uint8Array(bytes), x => x.toString(16).padStart(2, '0')).join(''),
    } });
  }
  assertEquals(await isSignedWebhook(await request(now), 'fixture', 'notifications', 'fixture-id'), true);
  assertEquals(await isSignedWebhook(await request(now), 'fixture', 'notifications', 'other-id'), false);
  assertEquals(await isSignedWebhook(await request(now - 301), 'fixture', 'notifications', 'fixture-id'), false);
});
