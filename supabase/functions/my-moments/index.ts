import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  nearbyCoordinates,
  nearbyProviderTimeoutMs,
} from "../_shared/nearby_request.ts";
import {
  canonicalId,
  cell,
  type Coordinates,
  eligible,
  type Experience,
  freshFix,
  uuid,
} from "./eligibility.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
};
const respond = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: cors });

async function providerJson(url: string, init?: RequestInit) {
  const response = await fetch(url, {
    ...init,
    signal: AbortSignal.timeout(nearbyProviderTimeoutMs),
  });
  if (!response.ok) throw new Error("Provider unavailable");
  return await response.json();
}

const googleFields = "id,displayName,location,businessStatus";
const googleHeaders = (fields: string) => ({
  "Content-Type": "application/json",
  "X-Goog-Api-Key": Deno.env.get("GOOGLE_PLACES_API_KEY") ?? "",
  "X-Goog-FieldMask": fields,
});

function googlePlace(raw: any): Experience | null {
  const venue = nearbyCoordinates(raw.location);
  if (
    !venue || typeof raw.id !== "string" || !canonicalId.test(raw.id) ||
    typeof raw.displayName?.text !== "string" ||
    raw.businessStatus !== "OPERATIONAL"
  ) return null;
  return { id: raw.id, title: raw.displayName.text, kind: "place", venue };
}

function ticketmasterEvent(raw: any): Experience | null {
  const location = raw._embedded?.venues?.[0]?.location;
  const venue = nearbyCoordinates({
    latitude: typeof location?.latitude === "string"
      ? parseFloat(location.latitude)
      : null,
    longitude: typeof location?.longitude === "string"
      ? parseFloat(location.longitude)
      : null,
  });
  if (
    !venue || typeof raw.id !== "string" || !canonicalId.test(raw.id) ||
    typeof raw.name !== "string" ||
    !["onsale", "offsale"].includes(raw.dates?.status?.code)
  ) return null;
  const startsAt = Date.parse(raw.dates?.start?.dateTime);
  const endsAt = Date.parse(raw.dates?.end?.dateTime);
  return {
    id: raw.id,
    title: raw.name,
    kind: "event",
    venue,
    startsAt,
    endsAt,
  };
}

function ticketmasterQuery() {
  return new URLSearchParams({
    apikey: Deno.env.get("TICKETMASTER_API_KEY") ?? "",
  });
}

async function nearbyPlaces(fix: Coordinates): Promise<Experience[]> {
  const data = await providerJson(
    "https://places.googleapis.com/v1/places:searchNearby",
    {
      method: "POST",
      headers: googleHeaders(
        googleFields.split(",").map((key) => `places.${key}`).join(","),
      ),
      body: JSON.stringify({
        maxResultCount: 12,
        rankPreference: "DISTANCE",
        locationRestriction: { circle: { center: fix, radius: 120 } },
      }),
    },
  );
  return (data.places ?? []).map(googlePlace).filter(Boolean);
}

async function nearbyEvents(fix: Coordinates): Promise<Experience[]> {
  const query = ticketmasterQuery();
  query.set("latlong", `${fix.latitude},${fix.longitude}`);
  query.set("radius", "0.15");
  query.set("unit", "km");
  query.set("size", "20");
  query.set(
    "startDateTime",
    new Date(Date.now() - 86_400_000).toISOString().replace(/\.\d{3}Z$/, "Z"),
  );
  const data = await providerJson(
    `https://app.ticketmaster.com/discovery/v2/events.json?${query}`,
  );
  return (data._embedded?.events ?? []).map(ticketmasterEvent).filter(Boolean);
}

async function placeDetails(id: string): Promise<Experience | null> {
  const data = await providerJson(
    `https://places.googleapis.com/v1/places/${id}`,
    {
      headers: googleHeaders(googleFields),
    },
  );
  return googlePlace(data);
}

async function eventDetails(id: string): Promise<Experience | null> {
  const data = await providerJson(
    `https://app.ticketmaster.com/discovery/v2/events/${id}.json?${ticketmasterQuery()}`,
  );
  return ticketmasterEvent(data);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: cors });
  if (req.method !== "POST") {
    return respond({ error: "Method unavailable" }, 405);
  }
  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return respond({ error: "Sign in required" }, 401);
  }
  const url = Deno.env.get("SUPABASE_URL")!;
  const client = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: authorization } },
  });
  const { data: { user } } = await client.auth.getUser();
  if (!user) return respond({ error: "Sign in required" }, 401);

  try {
    const body = await req.json();
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return respond({ error: "Invalid request" }, 400);
    }

    if (body.action === "label") {
      if (typeof body.id !== "string" || !uuid.test(body.id)) {
        return respond({ error: "Invalid Moment" }, 400);
      }
      const { data, error } = await client.from("moments").select(
        "google_place_id",
      )
        .eq("id", body.id).maybeSingle();
      if (
        error || !data?.google_place_id ||
        !canonicalId.test(data.google_place_id)
      ) {
        return respond({ error: "Place unavailable" }, 404);
      }
      const details = await providerJson(
        `https://places.googleapis.com/v1/places/${data.google_place_id}`,
        {
          headers: googleHeaders("displayName"),
        },
      );
      return respond({ title: details.displayName?.text ?? null });
    }

    if (!["candidates", "save"].includes(body.action)) {
      return respond({ error: "Invalid request" }, 400);
    }
    if (typeof body.lease !== "string" || !uuid.test(body.lease)) {
      return respond({ error: "Activate or Resume presence first" }, 409);
    }
    const fix = freshFix(body, Date.now());
    if (!fix) {
      return respond({
        error: "A fresh, accurate foreground location is required",
      }, 422);
    }
    const { data: lease, error: leaseError } = await client.from(
      "presence_evidence",
    )
      .select("id").eq("id", body.lease).eq("source", "geolocation")
      .eq("consent_scope", "foreground-explicit").eq("context_id", cell(fix))
      .gt("expires_at", new Date().toISOString())
      .gte("observed_end", new Date(Date.now() - 90000).toISOString())
      .maybeSingle();
    if (leaseError || !lease) {
      return respond({ error: "Presence is unavailable" }, 409);
    }

    if (body.action === "candidates") {
      const results = await Promise.allSettled([
        nearbyPlaces(fix),
        nearbyEvents(fix),
      ]);
      if (results.every((result) => result.status === "rejected")) {
        return respond(
          { error: "Nearby places and events are unavailable" },
          503,
        );
      }
      return respond({
        candidates: results.flatMap((result) =>
          result.status === "fulfilled" ? result.value : []
        )
          .filter((experience) => eligible(experience, fix, Date.now()))
          .map(({ id, title, kind }) => ({ id, title, kind })),
        partial: results.some((result) => result.status === "rejected"),
      });
    }

    if (
      typeof body.id !== "string" || !canonicalId.test(body.id) ||
      !["place", "event"].includes(body.kind)
    ) {
      return respond({ error: "Invalid experience" }, 400);
    }
    const title = body.personal_title;
    const description = body.personal_description;
    if (
      (title != null &&
        (typeof title !== "string" || [...title.trim()].length > 100)) ||
      (description != null &&
        (typeof description !== "string" ||
          [...description.trim()].length > 1000))
    ) {
      return respond(
        { error: "Personal notes exceed the allowed length" },
        400,
      );
    }
    const canonical = body.kind === "place"
      ? await placeDetails(body.id)
      : await eventDetails(body.id);
    if (
      !canonical || canonical.id !== body.id || !freshFix(body, Date.now()) ||
      !eligible(canonical, fix, Date.now())
    ) {
      return respond({
        error: "Presence could not be confirmed near this experience",
      }, 422);
    }
    const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    const { data, error } = await admin.rpc("save_confirmed_moment", {
      p_owner: user.id,
      p_lease: body.lease,
      p_cell: cell(fix),
      p_kind: canonical.kind,
      p_canonical_id: canonical.id,
      p_personal_title: title?.trim() || null,
      p_personal_description: description?.trim() || null,
    });
    if (error || !data) {
      return respond({
        error: "Moment could not be saved. Check Active Presence.",
      }, 409);
    }
    return respond({ id: data });
  } catch {
    return respond({ error: "My Moments is temporarily unavailable" }, 503);
  }
});
