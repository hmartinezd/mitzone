alter table public.encounter_alerts add column push_claimed_at timestamptz;
alter table public.notifications add column push_claimed_at timestamptz;

-- Only the webhook's service role can claim pushes. Claiming is independent
-- of foreground delivery and read state, and happens after FCM authentication.
create function public.claim_nearby_push(p_source text,p_id uuid)
returns table(recipient_user_id uuid,type text)
language plpgsql security definer set search_path=public,pg_temp as $$
begin
  if p_source='encounter_alerts' then
    return query update encounter_alerts a set push_claimed_at=now()
      from encounters e where a.id=p_id and e.id=a.encounter_id
        and a.read_at is null and a.push_claimed_at is null
        and a.foreground_claimed_at is null
        and a.recipient_user_id in (e.user_a,e.user_b)
        and e.overlap_end<=now() and e.overlap_end+interval '7 days'>now()
        and not exists(select 1 from blocks b
          where (b.blocker_user_id=e.user_a and b.blocked_user_id=e.user_b)
             or (b.blocker_user_id=e.user_b and b.blocked_user_id=e.user_a))
      returning a.recipient_user_id,'encounter'::text;
  elsif p_source='notifications' then
    return query update notifications n set push_claimed_at=now()
      from connection_requests r where n.id=p_id and n.type='connectionRequest'
        and n.entity_id=r.id::text and r.recipient_user_id=n.recipient_user_id
        and n.read_at is null and n.push_claimed_at is null
        and n.foreground_claimed_at is null
        and r.status='pending' and r.invalidated_at is null
        and (r.encounter_id is null or exists(select 1 from encounters e
          where e.id=r.encounter_id and e.overlap_end<=now()
            and e.overlap_end+interval '7 days'>now()
            and ((e.user_a=r.sender_user_id and e.user_b=r.recipient_user_id)
              or (e.user_b=r.sender_user_id and e.user_a=r.recipient_user_id))))
        and not exists(select 1 from blocks b
          where (b.blocker_user_id=r.sender_user_id and b.blocked_user_id=r.recipient_user_id)
             or (b.blocker_user_id=r.recipient_user_id and b.blocked_user_id=r.sender_user_id))
      returning n.recipient_user_id,n.type;
  end if;
end;
$$;
revoke all on function public.claim_nearby_push(text,uuid) from public,anon,authenticated;
grant execute on function public.claim_nearby_push(text,uuid) to service_role;
