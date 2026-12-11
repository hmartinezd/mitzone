import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { isSignedWebhook } from "../dispatch-push/webhook_auth.ts";
import { objectKeys, uploadPhoto } from "./upload.ts";
import { readAuthorizedPhoto } from "./download.ts";

const bucketName = "moment-photos";
const headers = {
  "Cache-Control": "private, no-store",
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, apikey, x-client-info, content-type",
};
const uuid = /^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const validId = (value: unknown): value is string =>
  typeof value === "string" && uuid.test(value);
const reply = (body: unknown, status = 200) =>
  Response.json(body, { status, headers });
const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
const boundedFetch: typeof fetch = (input, init) =>
  fetch(input, {
    ...init,
    signal: init?.signal
      ? AbortSignal.any([init.signal, AbortSignal.timeout(15000)])
      : AbortSignal.timeout(15000),
  });
const admin = createClient(
  supabaseUrl,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  {
    global: { fetch: boundedFetch },
  },
);
const bucket = admin.storage.from(bucketName);

async function rpc(name: string, params?: Record<string, unknown>) {
  const { data, error } = await admin.rpc(name, params);
  if (error) throw new Error("Photo operation unavailable");
  return data;
}

async function cleanup() {
  const jobs = await rpc("claim_moment_photo_cleanup") as {
    revision: string;
    attempts: number;
  }[];
  if (!jobs.length) return reply({ claimed: 0, finished: 0 });
  // A failed or partial remove leaves any existing objects queued for retry.
  await bucket.remove(jobs.flatMap(({ revision }) => [...objectKeys(revision)]))
    .catch(() => {});
  const results = await Promise.allSettled(
    jobs.map((job) =>
      rpc("finish_moment_photo_cleanup", {
        p_revision: job.revision,
        p_attempt: job.attempts,
      })
    ),
  );
  return reply({
    claimed: jobs.length,
    finished: results.filter((result) =>
      result.status === "fulfilled" && result.value === true
    ).length,
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers });
  if (req.method !== "POST") return reply({ error: "Method unavailable" }, 405);
  try {
    // Only timestamped, scope-specific signatures from the Staging Cron
    // job may invoke cleanup. Other webhook signatures cannot be replayed here.
    if (new URL(req.url).searchParams.get("job") === "cleanup") {
      if (
        !await isSignedWebhook(
          req,
          Deno.env.get("PUSH_WEBHOOK_SECRET"),
          "moment-photos",
          "cleanup",
        )
      ) {
        return reply({ error: "Unauthorized" }, 401);
      }
      return await cleanup();
    }

    const authorization = req.headers.get("Authorization");
    if (!authorization?.startsWith("Bearer ")) {
      return reply({ error: "Sign in required" }, 401);
    }
    const authenticated = createClient(
      supabaseUrl,
      Deno.env.get("SUPABASE_ANON_KEY")!,
      {
        global: {
          headers: { Authorization: authorization },
          fetch: boundedFetch,
        },
      },
    );
    const { data: { user } } = await authenticated.auth.getUser();
    if (!user) return reply({ error: "Sign in required" }, 401);
    if (Number(req.headers.get("content-length")) > 1_120_000) {
      return reply({ error: "Image too large" }, 413);
    }
    const raw = await req.text();
    if (raw.length > 1_120_000) return reply({ error: "Image too large" }, 413);
    const body = JSON.parse(raw);
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return reply({ error: "Invalid request" }, 400);
    }

    if (body.action === "read") {
      if (!validId(body.photo) || typeof body.thumbnail !== "boolean") {
        return reply({ error: "Invalid photo" }, 400);
      }
      const visitor = body.visitor;
      if (
        visitor != null &&
        (!visitor || typeof visitor !== "object" || Array.isArray(visitor) ||
          (visitor.peer == null) === (visitor.username == null) ||
          (visitor.peer != null && !validId(visitor.peer)) ||
          (visitor.username != null &&
            (typeof visitor.username !== "string" ||
              !/^[a-z0-9_]{3,24}$/.test(visitor.username))))
      ) {
        return reply({ error: "Photo unavailable" }, 404);
      }
      const data = await readAuthorizedPhoto(async () => {
        if (visitor == null) {
          const result = await rpc("resolve_moment_photo", {
            p_owner: user.id,
            p_photo: body.photo,
          });
          return validId(result) ? result : null;
        }
        const result = await authenticated.rpc(
          "resolve_visitor_experience_photo",
          {
            p_photo: body.photo,
            p_peer: visitor.peer ?? null,
            p_username: visitor.username ?? null,
          },
        );
        return !result.error && validId(result.data) ? result.data : null;
      }, async (revision) => {
        const result = await bucket.download(
          objectKeys(revision)[body.thumbnail ? 1 : 0],
        );
        return result.error ? null : result.data;
      });
      if (!data) return reply({ error: "Photo unavailable" }, 404);
      // functions_client decodes binary responses for this content type.
      return new Response(data, {
        headers: { ...headers, "Content-Type": "application/octet-stream" },
      });
    }

    if (!validId(body.moment)) return reply({ error: "Invalid Moment" }, 400);
    if (["add", "replace"].includes(body.action)) {
      if (body.action === "replace" && !validId(body.photo)) {
        return reply({ error: "Invalid photo" }, 400);
      }
      if (
        typeof body.png !== "string" || body.png.length > 1048576 ||
        typeof body.thumbnail !== "string" || body.thumbnail.length > 65536
      ) {
        return reply({ error: "Photo is too large or missing" }, 413);
      }
      const full = Uint8Array.from(atob(body.png), (ch) => ch.charCodeAt(0));
      const thumbnail = Uint8Array.from(
        atob(body.thumbnail),
        (ch) => ch.charCodeAt(0),
      );
      await uploadPhoto(
        {
          reserve: () =>
            rpc("reserve_moment_photo", {
              p_owner: user.id,
              p_moment: body.moment,
              p_photo: body.action === "replace" ? body.photo : null,
              p_png: body.png,
              p_thumbnail: body.thumbnail,
            }),
          put: async (key, bytes) => {
            const { error } = await bucket.upload(key, bytes, {
              contentType: "image/png",
              cacheControl: "0",
              upsert: false,
            });
            if (error) throw new Error("Storage upload failed");
          },
          publish: (revision) =>
            rpc("finish_moment_photo", {
              p_owner: user.id,
              p_revision: revision,
            }),
          abandon: (revision) =>
            rpc("abandon_moment_photo", {
              p_owner: user.id,
              p_revision: revision,
            }),
        },
        full,
        thumbnail,
      );
      return reply({ saved: true });
    }

    if (
      !validId(body.photo) || !["move", "cover", "remove"].includes(body.action)
    ) {
      return reply({ error: "Invalid photo operation" }, 400);
    }
    await rpc("change_moment_photos", {
      p_owner: user.id,
      p_moment: body.moment,
      p_action: body.action,
      p_photo: body.photo,
      p_direction: body.action === "move" ? body.direction : null,
    });
    return reply({ saved: true });
  } catch {
    return reply({ error: "Photo operation unavailable" }, 409);
  }
});
