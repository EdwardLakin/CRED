// A queued group can be reordered only before any member is committed.
export function orderPhotos<T extends {note: string; attachmentKind: string; attachmentOrder: number}>(
  photos: T[], description: string, offset: number,
): T[] {
  return photos.map((photo, index) => ({
    ...photo,
    attachmentOrder: offset + index + 1,
    attachmentKind: offset + index === 0 ? "primary" : "supporting",
    note: offset + index === 0 ? description : "",
  }));
}
