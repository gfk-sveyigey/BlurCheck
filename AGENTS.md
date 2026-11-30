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

## Joint inference

Composite inference must simulate the full ordered model, compare against both
whole/local single-effect baselines, penalize complexity, and check per-layer
ablation. User-chosen reconstruction steps alone are not automatic inference.
Current bounded search supports up to three layers, multiple ordered effects per
layer, whole/rectangular layer footprints and group opacity. A layer is never
restricted to one effect. Preserve every inner effect in fitting and reconstruction. Do not claim arbitrary masks, unlimited layers or global optimality. Gradient
models currently cover linear/radial two-endpoint premultiplied color/opacity
interpolation, with linear/ease/smooth/bounded-power position transfer curves.
Gradient blur uses the same curve transfer on a linear/radial radius field and
fixed Gaussian scale-space variance interpolation; free control points, nonmonotone
curves and exact variable-kernel compatibility remain TODO. Never describe this approximation as uniquely recovered
processing. Its detector must improve over an evaluated uniform-blur baseline.
Spatial consistency blocks may share information through initialization; never
present them as independent held-out confidence calibration.

## Product flow

The primary flow is import → reverse analysis → reconstruction verification.
Comparison is an auxiliary modal reachable at every stage, never a mandatory
step or a launcher of a separate analysis session. Preserve the current scope,
results and recipe when opening it. Swipe comparison is manipulated on the image,
without a separate slider. Difference/localization displays remain subordinate
to effect inference.

## Interface language and editing

App-owned user-facing labels should be Simplified Chinese. Keep machine enum
values/serialized identifiers stable; use localized display titles instead.
The selection UI supports rectangles only. A single direct gesture edits them:
empty-space drag creates, region drag moves, corner drag resizes. Do not add a
separate adjustment mode or restore polygon UI. Existing core geometry support
and regression test sources need not be deleted to remove a UI feature.

## Small-difference policy

The user must control whether small differences are suppressed. Keep the unified
session toggle for both full-image and manual-scope pipelines. Inclusion disables
amplitude/area prefilters but must not fabricate classifications or remove
identifiability/evidence/resource constraints. Do not mark equal decoded pixels
as changed due to floating-point drift. Record the policy in cached results and
engine/calibration signatures; changing it invalidates prior analysis results.

## Manual analysis scope

A manual selection is a logical region of unknown processing, not an assertion
that all of its pixels have one known effect. Default to keeping it whole. Only
subdivide it when the user enables automatic subdivision for that selection.
Subdivision uses difference features for localization, never as effect inference.
Preserve polygon clipping and avoid merging across separate manual selections.

## Validation execution policy

The user explicitly instructed that XCTest must no longer be run. Do not invoke
XCTest locally, in CI or during release preparation unless the user later explicitly
changes this instruction. Preserve all test sources and Ground Truth fixtures.
CI performs Release compilation and IPA packaging only; build success is not proof
of algorithm correctness. Report tests as not run, never as passing.

See docs/ALGORITHM_EVIDENCE.md for the current evidence matrix and explicit TODOs.
