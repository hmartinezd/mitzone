import { assertEquals } from "https://deno.land/std@0.224.0/assert/assert_equals.ts";
import { readAuthorizedPhoto } from "./download.ts";

for (const variant of ["thumbnail", "full"]) {
  Deno.test(`${variant} denies an initial unauthorized read without touching storage`, async () => {
    const result = await readAuthorizedPhoto(
      () => Promise.resolve(null),
      () => {
        throw Error("unauthorized request reached storage");
      },
    );
    assertEquals(result, null);
  });

  Deno.test(`${variant} denies access revoked during the fetch`, async () => {
    let allowed = true;
    const result = await readAuthorizedPhoto(
      () => Promise.resolve(allowed ? "revision" : null),
      () => {
        allowed = false;
        return Promise.resolve(variant);
      },
    );
    assertEquals(result, null);
  });

  Deno.test(`${variant} serves bytes only for the currently authorized revision`, async () => {
    let revision = "old";
    assertEquals(
      await readAuthorizedPhoto(
        () => Promise.resolve(revision),
        () => {
          revision = "new";
          return Promise.resolve(variant);
        },
      ),
      null,
    );
    assertEquals(
      await readAuthorizedPhoto(
        () => Promise.resolve(revision),
        (current) => Promise.resolve(`${current}-${variant}`),
      ),
      `new-${variant}`,
    );
  });
}
