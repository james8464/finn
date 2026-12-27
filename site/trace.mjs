// Indices follow BodyJoint.allCases in WorkoutModels.swift.
const bones = [
  [0, 1],
  [1, 2],
  [3, 4],
  [4, 5],
  [0, 3],
  [0, 6],
  [3, 9],
  [6, 9],
  [6, 7],
  [7, 8],
  [9, 10],
  [10, 11],
];

export function skeleton(points) {
  return bones
    .filter(([a, b]) => points[a] && points[b])
    .map(([a, b]) => "M" + points[a] + "L" + points[b])
    .join("");
}

// Leave gaps when both hips disappear. The trace only illustrates the motion.
// The counter uses the original unrounded points and their confidence scores.
export function hipTrace(frames) {
  let start = true;
  return frames
    .map(({ points, ms }) => {
      const hips = [points[0], points[3]].filter(Boolean);
      if (!hips.length) {
        start = true;
        return "";
      }
      const y = hips.reduce((sum, [, height]) => sum + height, 0) / hips.length;
      const x = ms / frames.at(-1).ms;
      const command = start ? "M" : "L";
      start = false;
      return command + Math.round(x * 1000) + "," + Math.round((y - 400) * 0.6);
    })
    .join("");
}

export function repFrames(frames) {
  return frames.flatMap(({ count }, i) => (count > (frames[i - 1]?.count ?? 0) ? [i] : []));
}

export function frameAt(frames, time) {
  return Math.max(
    0,
    frames.findLastIndex((frame) => frame.ms <= time),
  );
}
