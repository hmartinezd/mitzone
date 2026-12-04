import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { nearbyCoordinates, nearbyProviderTimeoutMs } from "../_shared/nearby_request.ts";

import { makePhoto, servePhoto } from "../_shared/place_photo.ts";

const radiusMeters = 2500;
const maxResults = 10;
const includedTypes = [
  "restaurant", "cafe", "bar", "park", "museum", "library",
  "shopping_mall", "stadium", "sports_complex", "tourist_attraction",
  "performing_arts_theater",
];
const fieldMask = "places.id,places.displayName,places.primaryType,places.types,places.shortFormattedAddress,places.location,places.photos";

const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type" };

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const auth = req.headers.get("Authorization");
    if (!auth?.startsWith("Bearer ")) return json({ error: "Unauthorized" }, 401);
    const supabase = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, { global: { headers: { Authorization: auth } } });
    const { data: { user } } = await supabase.auth.getUser();
    if (!user) return json({ error: "Unauthorized" }, 401);
    const body = await req.json();
    const apiKey = Deno.env.get("GOOGLE_PLACES_API_KEY");
    if (!apiKey) return json({ error: "Discovery provider unavailable" }, 502);
    if (body?.action === "photo") {
      return await servePhoto(body, user.id, apiKey, cors);
    }
    const coordinates = nearbyCoordinates(body);
    if (!coordinates) return json({ error: "Invalid location" }, 400);
    const { latitude, longitude } = coordinates;
    const radius = Math.min(Math.max(Number(body.radiusMeters) || radiusMeters, 100), radiusMeters);
    const count = Math.min(Math.max(Number(body.maxResults) || maxResults, 1), maxResults);
    const google = await fetch("https://places.googleapis.com/v1/places:searchNearby", { method: "POST", signal: AbortSignal.timeout(nearbyProviderTimeoutMs), headers: { "Content-Type": "application/json", "X-Goog-Api-Key": apiKey, "X-Goog-FieldMask": fieldMask }, body: JSON.stringify({ includedTypes, maxResultCount: count, rankPreference: "DISTANCE", locationRestriction: { circle: { center: { latitude, longitude }, radius } } }) });
    if (!google.ok) {
      await logGoogleSearchError(google);
      return json({ error: "Discovery provider unavailable" }, 502);
    }
    const payload = await google.json();
    const candidates = (Array.isArray(payload.places) ? payload.places : []).slice(0, count);
    const items = candidates.flatMap((place: any) => normalize(place, latitude, longitude));
    await Promise.all(items.map(async (item) => {
      item.photo = await makePhoto(item.photo, item.id.slice("google:".length), user.id, apiKey);
    }));
    if (items.length > 0 && items.every((item) => !item.photo)) {
      console.info(JSON.stringify({
        event: "nearby_discovery_no_photo",
        googleStatus: google.status,
        placesReturned: candidates.length,
        placesWithGooglePhotos: candidates.filter((place: any) =>
          Array.isArray(place?.photos) && place.photos.length > 0
        ).length,
        placesWithGooglePhotoNames: candidates.filter((place: any) =>
          Array.isArray(place?.photos) &&
          place.photos.some((photo: any) => typeof photo?.name === "string" && photo.name.length > 0)
        ).length,
        placesNormalized: items.length,
      }));
    }
    return json({ items });
  } catch (_) { return json({ error: "Discovery unavailable" }, 500); }
});

const googleErrorStatuses = new Set([
  "INVALID_ARGUMENT", "UNAUTHENTICATED", "PERMISSION_DENIED", "NOT_FOUND",
  "FAILED_PRECONDITION", "RESOURCE_EXHAUSTED", "INTERNAL", "UNAVAILABLE",
  "DEADLINE_EXCEEDED", "UNKNOWN",
]);
const googleErrorReasons = new Set([
  "API_KEY_INVALID", "API_KEY_EXPIRED", "API_KEY_NOT_FOUND",
  "API_KEY_SERVICE_BLOCKED", "API_KEY_IP_ADDRESS_BLOCKED",
  "API_KEY_HTTP_REFERRER_BLOCKED", "API_KEY_ANDROID_APP_BLOCKED",
  "API_KEY_IOS_APP_BLOCKED", "SERVICE_DISABLED", "BILLING_DISABLED",
  "CONSUMER_INVALID", "CONSUMER_SUSPENDED", "CONSUMER_NOT_FOUND",
  "RATE_LIMIT_EXCEEDED", "QUOTA_EXCEEDED",
]);

async function logGoogleSearchError(response: Response) {
  const payload = await response.json().catch(() => null);
  const error = payload?.error;
  const details = Array.isArray(error?.details) ? error.details : [];
  const reason = details.find((detail: any) =>
    detail?.["@type"] === "type.googleapis.com/google.rpc.ErrorInfo" &&
    googleErrorReasons.has(detail.reason)
  )?.reason;
  console.warn(JSON.stringify({
    event: "nearby_discovery_google_error",
    upstreamHttpStatus: response.status,
    upstreamStatus: googleErrorStatuses.has(error?.status) ? error.status : "UNRECOGNIZED",
    upstreamReason: reason ?? "UNRECOGNIZED",
  }));
}

function normalize(place: any, lat: number, lon: number) {
  if (typeof place.id !== "string" || typeof place.displayName?.text !== "string" || !Number.isFinite(place.location?.latitude) || !Number.isFinite(place.location?.longitude)) return [];
  const raw = [place.primaryType, ...(place.types ?? [])].filter((x) => typeof x === "string");
  const categories = [...new Set(raw.flatMap((type: string) => tags[type] ?? []))];
  return [{ id: `google:${place.id}`, title: place.displayName.text, photo: Array.isArray(place.photos) ? place.photos[0] : null, categories, context: typeof place.shortFormattedAddress === "string" ? place.shortFormattedAddress : null, distanceKm: haversine(lat, lon, place.location.latitude, place.location.longitude) }];
}
const tags: Record<string, string[]> = { restaurant: ["food"], cafe: ["food", "social"], bar: ["nightlife", "social"], park: ["outdoors"], museum: ["art"], library: ["education"], shopping_mall: ["shopping"], stadium: ["sports"], sports_complex: ["sports"], tourist_attraction: ["culture"], performing_arts_theater: ["music", "art"] };
function haversine(a: number, b: number, c: number, d: number) { const r = Math.PI / 180, x = (c - a) * r, y = (d - b) * r; const z = Math.sin(x / 2) ** 2 + Math.cos(a * r) * Math.cos(c * r) * Math.sin(y / 2) ** 2; return 6371 * 2 * Math.atan2(Math.sqrt(z), Math.sqrt(1 - z)); }
function json(body: unknown, status = 200) { return new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "private, no-store" } }); }
