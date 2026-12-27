# When does the count hold up?

**Synthetic replay · 13 December 2026 · [741e915](https://github.com/james8464/finn/tree/741e91592e38540dac5102edbfa743f6dfeb2e72)**

[Full test notes](https://github.com/james8464/finn/blob/741e91592e38540dac5102edbfa743f6dfeb2e72/docs/validation/app-test-2026-12-13.md) · [Test implementation](https://github.com/james8464/finn/blob/741e91592e38540dac5102edbfa743f6dfeb2e72/Finn/FinnTests/SyntheticCountingTests.swift)

## Look at one squat set

[Scrub through the two simulated recordings](https://james8464.github.io/finn/) or select a rep to see the first frame where Finn counts it. A gap in the pink line means both hips were missing. The line shows their mean height in the image. The [counter](Finn/Finn/Workout/LiveSet.swift) uses the original positions, timestamps and confidence scores.

| Replay | Frames with an ankle | Final reps | Reps with a posture reading |
| --- | ---: | ---: | ---: |
| Full view | 152 / 188 | 6 | 6 |
| Feet hidden | 2 / 188 | 6 | 0 |
| First frame repeated | 188 / 188 | 0 | 0 |

The [web replay](tools/replay/README.md#web-replay) uses saved Vision points from two generated clips. The December sweep below starts with synthetic joint coordinates and checks all six exercises separately.

## Six movements, 40 seeds per condition

Each moving set had six scheduled cycles. Each cell reports sets with the expected count divided by trials. A still control succeeds only with zero reps.

| Movement | Clear, up to 5° yaw | Noisy, up to 20° yaw | Still |
| --- | ---: | ---: | ---: |
| Squat | 40/40 | 40/40 | 40/40 |
| Push-up | 40/40 | 40/40 | 40/40 |
| Static lunge | 40/40 | 40/40 | 40/40 |
| Stiff-leg deadlift | 40/40 | 40/40 | 40/40 |
| Pull-up | 40/40 | 40/40 | 40/40 |
| Bar muscle-up | 40/40 | 40/40 | 40/40 |

Sets ran 12–21 seconds. The noisy generator added jitter and omitted individual joints with up to 5% probability. The test checks individual counts against the scheduled cycles, so an overcount cannot hide an undercount. Reproduce in a checkout of the linked revision with `FINN_COUNT_SWEEP=1 zsh tools/test_backend.sh --no-parallel`.

## What changes with a camera view?

The [Vision replay job](https://github.com/james8464/finn/actions/runs/49117999816/job/151092606216) used 16 variations of a single generated squat clip. Eleven variants, including a mirror image and hidden feet, returned six live and six final reps. The remaining five requested a retake. They showed standing still, hidden lower body, excessive distance, motion blur or a moving phone. The moving phone and hidden lower body each briefly showed one provisional rep before rejection. A separate paused-video simulator run returned three of six under load and six of six on rerun.

**What remains unknown** is how often real users get a correct count. The first experiment starts from poses. The second uses one generated motion. Neither estimates accuracy across people. For physical trials use the [device run sheet](docs/validation/physical-iphone-run.md), tally each set independently and break out side, front and three-quarter views per movement. Report the retake rate alongside exact counts among accepted sets. Save counts only and keep camera footage on the device.
