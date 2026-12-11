import { nearbyCoordinates } from "../_shared/nearby_request.ts";

export type Coordinates = { latitude: number; longitude: number };
export type Experience = {
  id: string;
  title: string;
  kind: "place" | "event";
  venue: Coordinates;
  startsAt?: number;
  endsAt?: number;
};

export const canonicalId = /^[A-Za-z0-9_-]{1,256}$/;
export const uuid = /^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;

export function freshFix(body: Record<string, unknown>, now: number) {
  const coordinates = nearbyCoordinates(body);
  const observed = typeof body.observed_at === "string"
    ? Date.parse(body.observed_at)
    : NaN;
  if (
    !coordinates || !Number.isFinite(observed) || observed > now + 5000 ||
    now - observed > 45000 || body.mocked !== false ||
    typeof body.accuracy !== "number" || !Number.isFinite(body.accuracy) ||
    body.accuracy <= 0 || body.accuracy > 65
  ) return null;
  return coordinates;
}

export function cell({ latitude, longitude }: Coordinates): string {
  const round = (value: number) => {
    const scaled = value * 100;
    const lower = Math.floor(scaled);
    // Match PostgreSQL round(double precision), including half-to-even.
    return scaled - lower === 0.5
      ? lower + Math.abs(lower % 2)
      : Math.round(scaled);
  };
  return `cell:${round(latitude)}:${round(longitude)}`;
}

export function eligible(
  experience: Experience,
  fix: Coordinates,
  now: number,
): boolean {
  if (
    experience.kind === "event" &&
    !(Number.isFinite(experience.startsAt) &&
      Number.isFinite(experience.endsAt) &&
      experience.startsAt! <= now && now <= experience.endsAt!)
  ) return false;
  const radians = Math.PI / 180;
  const dLat = (experience.venue.latitude - fix.latitude) * radians;
  const dLon = (experience.venue.longitude - fix.longitude) * radians;
  const a = Math.sin(dLat / 2) ** 2 + Math.cos(fix.latitude * radians) *
      Math.cos(experience.venue.latitude * radians) * Math.sin(dLon / 2) ** 2;
  return 2 * 6_371_000 * Math.asin(Math.sqrt(Math.min(1, a))) <= 120;
}
