import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { isAuthorizedWebhook, isSignedWebhook } from './webhook_auth.ts';
import { pushPayload } from './payload.ts';
const SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';
const TOKEN_URL = 'https://oauth2.googleapis.com/token';
let cached: { token: string; until: number } | undefined;
const b64 = (b: Uint8Array) => { let s=''; for (const x of b) s += String.fromCharCode(x); return btoa(s).replaceAll('+','-').replaceAll('/','_').replaceAll('=',''); };
async function getAccessToken(): Promise<string> {
  if (cached && cached.until > Date.now() + 60000) return cached.token;
  const email=Deno.env.get('FCM_CLIENT_EMAIL'), configured=Deno.env.get('FCM_PRIVATE_KEY');
  if (!email || !configured) throw new Error('FCM service account is not configured');
  const pem=configured.replaceAll('\\n','\n'), der=pem.replace(/-----[^-]+-----|\s/g,'');
  const key=await crypto.subtle.importKey('pkcs8', Uint8Array.from(atob(der), c=>c.charCodeAt(0)), {name:'RSASSA-PKCS1-v1_5',hash:'SHA-256'}, false, ['sign']);
  const now=Math.floor(Date.now()/1000), enc=new TextEncoder();
  const head=b64(enc.encode(JSON.stringify({alg:'RS256',typ:'JWT'}))), claim=b64(enc.encode(JSON.stringify({iss:email,scope:SCOPE,aud:TOKEN_URL,iat:now,exp:now+3600})));
  const unsigned=`${head}.${claim}`, sig=await crypto.subtle.sign('RSASSA-PKCS1-v1_5',key,enc.encode(unsigned));
  const response=await fetch(TOKEN_URL,{method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded'},body:new URLSearchParams({grant_type:'urn:ietf:params:oauth:grant-type:jwt-bearer',assertion:`${unsigned}.${b64(new Uint8Array(sig))}`})});
  if(!response.ok) throw new Error(`FCM OAuth token request failed (${response.status})`);
  const result=await response.json(); if(typeof result.access_token!=='string') throw new Error('FCM OAuth response missing access token');
  cached={token:result.access_token,until:Date.now()+Number(result.expires_in??3600)*1000}; return cached.token;
}

// Webhook records are untrusted hints. Only the row ID is used.
Deno.serve(async (req) => {
  const body = await req.json().catch(() => null);
  const source = body?.table;
  const id = body?.record?.id;
  const secret = Deno.env.get('PUSH_WEBHOOK_SECRET');
  if (!isAuthorizedWebhook(req, secret) &&
      (typeof source !== 'string' || typeof id !== 'string' ||
       !await isSignedWebhook(req, secret, source, id))) {
    return new Response('unauthorized', { status: 401 });
  }
  if (body?.type !== 'INSERT' || body?.schema !== 'public' ||
      !['notifications', 'encounter_alerts'].includes(source)) {
    return new Response('ignored', { status: 202 });
  }
  if (typeof id !== 'string' || !/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id)) {
    return new Response('invalid notification ID', { status: 400 });
  }

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  let recipient: string;
  let type: string;
  let entityId = '';
  if (source === 'notifications') {
    const { data: notification, error } = await admin.from('notifications')
      .select('recipient_user_id,actor_user_id,type,entity_id').eq('id', id).maybeSingle();
    if (error) return new Response('notification lookup failed', { status: 503 });
    if (!notification || !['connectionRequest', 'connectionAccepted', 'newMessage'].includes(notification.type)) {
      return new Response('ignored', { status: 202 });
    }
    ({ recipient_user_id: recipient, type, entity_id: entityId } = notification);
    if (type !== 'connectionRequest' && notification.actor_user_id) {
      const actor = notification.actor_user_id;
      const { data: blocked, error: blockError } = await admin.from('blocks').select('blocker_user_id')
        .or(`and(blocker_user_id.eq.${actor},blocked_user_id.eq.${recipient}),and(blocker_user_id.eq.${recipient},blocked_user_id.eq.${actor})`)
        .limit(1);
      if (blockError) return new Response('authorization check unavailable', { status: 503 });
      if (blocked?.length) return new Response('ignored', { status: 202 });
    }
  } else {
    recipient = '';
    type = 'encounter';
  }

  const projectId = Deno.env.get('FCM_PROJECT_ID');
  if (!projectId) return new Response('FCM not configured', { status: 503 });
  let accessToken: string;
  try {
    accessToken = await getAccessToken();
  } catch {
    return new Response('FCM authentication unavailable', { status: 503 });
  }

  const nearby = type === 'connectionRequest' || type === 'encounter';
  if (nearby) {
    const { data: claim, error } = await admin.rpc('claim_nearby_push', {
      p_source: source,
      p_id: id,
    }).maybeSingle<{ recipient_user_id: string; type: string }>();
    if (error) return new Response('push claim unavailable', { status: 503 });
    if (!claim) return new Response('ignored', { status: 202 });
    recipient = claim.recipient_user_id;
    type = claim.type;
  }
  if (type === 'newMessage') {
    const { data: claimed, error } = await admin.rpc('claim_message_push', { p_id: id });
    if (error) return new Response('message push claim unavailable', { status: 503 });
    if (!claimed) return new Response('ignored', { status: 202 });
  }
  const { data: tokens, error: tokenError } = await admin.from('device_tokens')
    .select('id,token').eq('user_id', recipient);
  if (tokenError) return new Response('device lookup failed', { status: 503 });

  let failures = 0;
  for (const token of tokens ?? []) {
    try {
      const response = await fetch(`https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`, {
        method: 'POST',
        headers: { Authorization: `Bearer ${accessToken}`, 'Content-Type': 'application/json' },
        body: JSON.stringify(pushPayload(token.token, id, type, entityId ?? '')),
      });
      if (response.status === 404 || response.status === 410 ||
          (response.status === 400 && (await response.text()).includes('UNREGISTERED'))) {
        await admin.from('device_tokens').delete().eq('id', token.id);
      } else if (!response.ok) {
        failures++;
      }
    } catch {
      failures++;
    }
  }
  return new Response(failures ? 'delivery incomplete' : 'ok', { status: failures ? 503 : 200 });
});
