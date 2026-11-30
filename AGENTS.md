# BlurCheck development rules

BlurCheck's primary purpose is reverse inference of image effects and parameters.
Difference visualization is only an aid to localization and evaluation.

## Algorithm correctness first

- Never represent RGB/MAE differences or a heatmap as Gaussian radius estimation.
- Every detector must document its mathematical/model assumptions, estimate parameters
  from actual input, simulate its candidates, evaluate multiple residuals, and abstain
  with Unknown (or no supported candidates mapped to Unknown by ReverseEngine).
- Fixed search grids are allowed as candidate seeds only. Evaluate them against the
  actual input and optimize/select based on real residuals; never return an arbitrary
  or hard-coded radius/color/alpha/block size as a successful inference.
- Keep independent Ground Truth generation and tests for content, strength, regions,
  noise/compression, degeneracy and out-of-model inputs. Never use Mock or random
  results in the production pipeline.
- Distinguish implementation from validation. Tests written but not executed are not
  passing tests. Unimplemented algorithms must be explicitly marked TODO; no success
  labels, fabricated parameters, fixed confidence, or UI placeholders pretending to work.
- Matching scores, model errors, near-optimal parameter ranges, and statistically
  calibrated probabilities/intervals are different quantities. Never substitute one
  for another. No suitable held-out calibration dataset means "uncalibrated".
- Similar reconstruction does not prove the original algorithm/order was uniquely
  recovered. Preserve ambiguity and Unknown rather than overstate identification.
- Prioritize correctness, regression evidence and reproducible evaluation over UI
  expansion. Retain all existing test source files; do not delete failures to get a green build.

## Validation execution policy

The user explicitly instructed that XCTest must no longer be run. Do not invoke
XCTest locally, in CI or during release preparation unless the user later explicitly
changes this instruction. Preserve all test sources and Ground Truth fixtures.
CI performs Release compilation and IPA packaging only; build success is not proof
of algorithm correctness. Report tests as not run, never as passing.

See docs/ALGORITHM_EVIDENCE.md for the current evidence matrix and explicit TODOs.
