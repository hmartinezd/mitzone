import { assertEquals } from 'https://deno.land/std@0.224.0/assert/assert_equals.ts';
import { pushPayload } from './payload.ts';

Deno.test('nearby push data contains only the route type and collapses equivalent delivery', () => {
  for (const type of ['encounter', 'connectionRequest']) {
    const payload = pushPayload('fixture-device', 'fixture-alert', type, 'private-entity');
    assertEquals(payload.message.data, { type });
    assertEquals(payload.message.android?.notification.tag, 'fixture-alert');
    assertEquals(payload.message.apns?.headers['apns-collapse-id'], 'fixture-alert');
    assertEquals(JSON.stringify(payload).includes('private-entity'), false);
  }
});

Deno.test('message push is generic, preserves routing, and collapses duplicate delivery', () => {
  const payload = pushPayload('fixture-device', 'fixture-alert', 'newMessage', 'fixture-chat');
  assertEquals(payload.message.data, { type: 'newMessage', entityId: 'fixture-chat' });
  assertEquals(payload.message.notification, { title: 'Mitzone', body: 'You have a new message.' });
  assertEquals(payload.message.android?.notification.tag, 'fixture-alert');
  assertEquals(payload.message.apns?.headers['apns-collapse-id'], 'fixture-alert');
});
