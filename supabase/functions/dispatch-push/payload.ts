export function pushPayload(token: string, id: string, type: string, entityId: string) {
  const nearby = type === 'connectionRequest' || type === 'encounter';
  const body = type === 'encounter' ? 'A new shared moment is available in Nearby.'
    : type === 'connectionRequest' ? 'You have a new connection request.'
    : type === 'connectionAccepted' ? 'Your connection request was accepted.' : 'You have a new message.';
  return {
    message: {
      token,
      notification: { title: 'Mitzone', body },
      data: nearby ? { type } : { type, entityId },
      ...(nearby || type === 'newMessage' ? {
        android: { notification: { tag: id } },
        apns: { headers: { 'apns-collapse-id': id } },
      } : {}),
    },
  };
}
