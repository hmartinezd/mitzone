import { assertEquals } from "https://deno.land/std@0.224.0/assert/assert_equals.ts";
import { uploadPhoto } from "./upload.ts";

const pixels = new Uint8Array([1]);

Deno.test("objects exist before publishing metadata", async () => {
  const events: string[] = [];
  await uploadPhoto(
    {
      reserve: () => Promise.resolve("reserved"),
      put: (key) => {
        events.push(key);
        return Promise.resolve();
      },
      publish: (id) => {
        events.push(id);
        return Promise.resolve();
      },
      abandon: () => {
        throw Error("unexpected abandonment");
      },
    },
    pixels,
    pixels,
  );
  assertEquals(events, [
    "reserved/full.png",
    "reserved/thumbnail.png",
    "reserved",
  ]);
});

Deno.test("interrupted replacement leaves its former revision and durable cleanup reservation", async () => {
  let published = false;
  let abandoned = false;
  let failure: unknown;
  try {
    await uploadPhoto(
      {
        reserve: () => Promise.resolve("replacement"),
        put: (key) =>
          key.endsWith("thumbnail.png")
            ? Promise.reject(Error("storage unavailable"))
            : Promise.resolve(),
        publish: () => {
          published = true;
          return Promise.resolve();
        },
        abandon: () => {
          abandoned = true;
          return Promise.reject(Error("database unavailable"));
        },
      },
      pixels,
      pixels,
    );
  } catch (error) {
    failure = error;
  }
  assertEquals(
    failure instanceof Error ? failure.message : null,
    "storage unavailable",
  );
  assertEquals(published, false);
  assertEquals(abandoned, true);
});
