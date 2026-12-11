import { assertEquals } from "https://deno.land/std@0.224.0/assert/assert_equals.ts";
import { cell, eligible, type Experience, freshFix } from "./eligibility.ts";

const now = Date.parse("2026-12-09T20:00:00Z");
const observation = {
  latitude: 40.71,
  longitude: -74.00,
  accuracy: 22,
  mocked: false,
  observed_at: new Date(now).toISOString(),
};

Deno.test("foreground fix rejects stale, inaccurate, mock and invalid coordinates", () => {
  assertEquals(freshFix(observation, now), {
    latitude: 40.71,
    longitude: -74.00,
  });
  for (
    const patch of [
      { observed_at: new Date(now - 46_000).toISOString() },
      { observed_at: new Date(now + 6_000).toISOString() },
      { accuracy: 100 },
      { mocked: true },
      { latitude: 91 },
    ]
  ) assertEquals(freshFix({ ...observation, ...patch }, now), null);
});

Deno.test("a place needs canonical venue proximity; an event also needs an active time window", () => {
  const venue = { latitude: 40.71, longitude: -74.00 };
  const place: Experience = {
    id: "place",
    kind: "place",
    title: "Venue",
    venue,
  };
  const event: Experience = {
    ...place,
    kind: "event",
    startsAt: now - 1000,
    endsAt: now + 1000,
  };
  assertEquals(cell({ latitude: -1.125, longitude: 1.125 }), "cell:-112:112");
  assertEquals(eligible(place, observation, now), true);
  assertEquals(
    eligible(place, { ...observation, latitude: 40.72 }, now),
    false,
  );
  assertEquals(eligible(event, observation, now), true);
  assertEquals(eligible(event, observation, now + 1001), false);
  assertEquals(eligible(event, observation, now - 1001), false);
  assertEquals(
    eligible({ ...event, endsAt: undefined }, observation, now),
    false,
  );
});
