-- The Auth user deletion already cascades to requests, connections and their
-- shared chats. These cross-references can point to rows scheduled for deletion
-- by a different cascade. Check them at transaction commit, after both paths
-- have finished. Keep NO ACTION so deleting an encounter in isolation cannot
-- silently erase a connection or its conversation.
alter table public.connection_requests
  alter constraint connection_requests_encounter_id_fkey
  deferrable initially deferred;

alter table public.connections
  alter constraint connections_encounter_id_fkey
  deferrable initially deferred;

alter table public.conversations
  alter constraint conversations_user_a_id_fkey
  deferrable initially deferred,
  alter constraint conversations_user_b_id_fkey
  deferrable initially deferred;

alter table public.messages
  alter constraint messages_sender_user_id_fkey
  deferrable initially deferred;
