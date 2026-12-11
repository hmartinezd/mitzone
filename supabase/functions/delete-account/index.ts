import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return new Response("Method not allowed", { status: 405 });
  }
  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return new Response("Unauthorized", { status: 401 });
  }
  const client = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    { global: { headers: { Authorization: authorization } } },
  );
  const { data: { user }, error } = await client.auth.getUser();
  if (error || !user) return new Response("Unauthorized", { status: 401 });
  const admin = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );
  // Block media downloads and publication before the Auth cascade. The
  // cascade enqueues ready revisions; reservations are also queued here.
  const { error: mediaError } = await admin.rpc(
    "begin_moment_photo_account_deletion",
    {
      p_owner: user.id,
    },
  );
  if (mediaError) {
    return new Response("Unable to prepare account deletion", { status: 503 });
  }
  const result = await admin.auth.admin.deleteUser(user.id);
  return result.error
    ? new Response("Unable to delete account", { status: 500 })
    : new Response(JSON.stringify({ deleted: true }), {
      headers: { "Content-Type": "application/json" },
    });
});
