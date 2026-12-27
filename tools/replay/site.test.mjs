import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { skeleton, hipTrace, repFrames, frameAt } from "../../site/trace.mjs";

const { clear, covered, frozen } = JSON.parse(
  readFileSync(new URL("../../site/poses.json", import.meta.url)),
);

test("view changes preserve time and every exported joint stays in the 3:4 image", () => {
  for (const { frames } of [clear, covered, frozen]) {
    assert.deepEqual(
      frames.map((f) => f.ms),
      clear.frames.map((f) => f.ms),
    );
    for (const [i, { ms, points }] of frames.entries()) {
      assert.equal(frameAt(frames, ms), i);
      if (i) assert.equal(frameAt(frames, ms - 1), i - 1);
      assert.equal(points.length, 13);
      for (const [x, y] of points.filter(Boolean)) assert.ok(x >= 0 && x <= 750 && y >= 0 && y <= 1000);
    }
  }
  assert.equal(frameAt(clear.frames, -1), 0);
  assert.equal(frameAt(clear.frames, Infinity), clear.frames.length - 1);
});

test("jump buttons match the actual live counter transitions", () => {
  for (const { frames, finalCount } of [clear, covered]) {
    assert.equal(finalCount, 6);
    const jumps = repFrames(frames);
    assert.deepEqual(
      jumps.map((i) => frames[i].count),
      [1, 2, 3, 4, 5, 6],
    );
    assert.equal(frames.at(-1).count, finalCount);
  }
  assert.equal(clear.postureReadings, 6);
  assert.equal(covered.postureReadings, 0);
  assert.notEqual(covered.rubric, clear.rubric);
  const ankles = (scene) => scene.frames.filter(({ points }) => points[2] || points[5]).length;
  assert.equal(ankles(clear), 152);
  assert.equal(ankles(covered), 2);
});

test("frozen feed has no live or final reps and a flat trace", () => {
  assert.equal(frozen.finalCount, 0);
  assert.deepEqual(repFrames(frozen.frames), []);
  for (const frame of frozen.frames) assert.deepEqual(frame.points, clear.frames[0].points);
  const heights = hipTrace(frozen.frames)
    .split(/[ML]/)
    .slice(1)
    .map((point) => point.split(",")[1]);
  assert.equal(new Set(heights).size, 1);
});

test("missing points create gaps instead of connecting to the origin or across missing frames", () => {
  const lost = clear.frames.find((frame) => frame.points.every((p) => p === null));
  assert.equal(skeleton(lost.points), "");
  assert.equal(skeleton([[10, 450], [15, 500], null]), "M10,450L15,500");
  const frames = [[10, 450], null, [10, 500]].map((point, ms) => ({ ms, points: [point] }));
  assert.equal(hipTrace(frames), "M0,30M1000,60");
});
