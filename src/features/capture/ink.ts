export type Stroke = { color: "red" | "yellow"; points: [number, number][] };

// Use normalized coordinates so the same strokes align with portrait and landscape originals.
export function overlay(strokes: Stroke[], width: number, height: number) {
  if (!Array.isArray(strokes) || strokes.length > 100) throw new Error("Too many strokes");
  let count = 0;
  const lines = strokes.map(stroke => {
    if (!Array.isArray(stroke.points) || stroke.points.length < 2) throw new Error("Invalid line");
    const pairs = stroke.points.map(point => {
      if (++count > 12000 || !Array.isArray(point) || point.length !== 2 ||
          !point.every(n => Number.isFinite(n) && n >= 0 && n <= 1)) throw new Error("Invalid coordinate");
      return point[0] * width + "," + point[1] * height;
    });
    return `<polyline fill="none" stroke="${stroke.color === "yellow" ? "#ffdf00" : "#ef2837"}" stroke-width="${width / 110}" stroke-linecap="round" stroke-linejoin="round" points="${pairs.join(" ")}"/>`;
  });
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}">${lines.join("")}</svg>`;
}
