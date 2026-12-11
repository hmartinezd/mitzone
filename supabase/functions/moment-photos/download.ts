// Resolve authorization again after Storage returns. That also prevents
// returning an old revision when a replacement wins the race.
export async function readAuthorizedPhoto<T>(
  resolve: () => Promise<string | null>,
  download: (revision: string) => Promise<T | null>,
): Promise<T | null> {
  const revision = await resolve();
  if (!revision) return null;
  const photo = await download(revision);
  if (!photo || await resolve() !== revision) return null;
  return photo;
}
