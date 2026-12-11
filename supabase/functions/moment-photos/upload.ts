export const objectKeys = (revision: string) =>
  [
    `${revision}/full.png`,
    `${revision}/thumbnail.png`,
  ] as const;

type UploadStorage = {
  reserve(): Promise<string>;
  put(key: string, contents: Uint8Array): Promise<void>;
  publish(revision: string): Promise<void>;
  abandon(revision: string): Promise<void>;
};

export async function uploadPhoto(
  storage: UploadStorage,
  full: Uint8Array,
  thumbnail: Uint8Array,
) {
  const revision = await storage.reserve();
  const [imageKey, thumbnailKey] = objectKeys(revision);
  try {
    await storage.put(imageKey, full);
    await storage.put(thumbnailKey, thumbnail);
    await storage.publish(revision);
  } catch (error) {
    // If this call also fails, the durable reservation still expires.
    // An ambiguous publish is safe: the database only abandons pending rows.
    await storage.abandon(revision).catch(() => {});
    throw error;
  }
}
