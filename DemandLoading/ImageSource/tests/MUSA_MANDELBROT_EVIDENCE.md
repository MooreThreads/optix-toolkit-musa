# MUSA Mandelbrot verification

This is bounded evidence for the production `DeviceMandelbrotImageKernels.cu`
path.  The harness invokes the public `launchReadMandelbrotImage` declaration
and does not use OptiX, ray tracing, texture objects, or a CPU fallback.

Source commit: `ae3ed3a0d3aba042411f477a2f3fd18f7bd54f81`

Container image: `MUSA runtime container`

Allocated resource: physical GPU index 1, exposed as logical MUSA device 0 by
`MTHREADS_VISIBLE_DEVICES=1`; MTT S5000.

## Exact commands

```text
export MTHREADS_VISIBLE_DEVICES=1 OMP_NUM_THREADS=2
/usr/local/musa/bin/mcc --version
/usr/local/musa/bin/mcc_version
/usr/local/musa/bin/musaInfo
/usr/local/musa/bin/mcc -mtgpu -std=c++17 -O2 -I/usr/local/musa/include -I DemandLoading/ImageSource/include DemandLoading/ImageSource/tests/MandelbrotMusaHarness.mu DemandLoading/ImageSource/src/DeviceMandelbrotImageKernels.cu -o /workspace/.musa-test/mandelbrot_harness
/workspace/.musa-test/mandelbrot_harness
```

Detected compiler/runtime:

```text
mcc version 5.3.0
compiler commit e828e4b456ccca9b539e5bd0b74c25528e239236
MUSA device: MTT S5000, compute capability 3.1
harness: runtime=50200 (MUSA 5.2), driver=50300 (MUSA driver 5.3)
```

## Result

The independent CPU oracle uses the same published Mandelbrot parameters and
formula but has a separate implementation.  Every output component was
checked with `abs(actual - expected) <= 2.0e-4 + 2.0e-4 * abs(expected)`.
Each allocation has eight prefix and eight suffix `float4` guard pixels with
the exact sentinel value `12345.25`; the launcher output pointer starts after
the prefix.  Mip offsets are pixel offsets in the contracted output.

```text
MUSA device_count=1 device=0 name=MTT S5000 compute=3.1 runtime=50200 driver=50300 visible_devices=1 abs_tol=0.0002 rel_tol=0.0002
CASE tail_67x35 pixels=2345 offsets=0 max_abs_error=2.98023224e-07 mismatched_pixels=0 mismatched_components=0 prefix_guard=PASS suffix_guard=PASS
CASE single_dim_1x9 pixels=9 offsets=0 max_abs_error=2.38418579e-07 mismatched_pixels=0 mismatched_components=0 prefix_guard=PASS suffix_guard=PASS
CASE clipped_13x7_clip_9x5 pixels=91 offsets=0 max_abs_error=5.96046448e-08 mismatched_pixels=0 mismatched_components=0 prefix_guard=PASS suffix_guard=PASS
CASE mips_7x5 pixels=42 offsets=0,35,41 max_abs_error=0.00000000e+00 mismatched_pixels=0 mismatched_components=0 prefix_guard=PASS suffix_guard=PASS
CASE settings_11x9 pixels=99 offsets=0 max_abs_error=2.98023224e-07 mismatched_pixels=0 mismatched_components=0 prefix_guard=PASS suffix_guard=PASS
MUSA_MANDELBROT_RESULT PASS
```

The cases cover a tail-sized non-block-multiple image, a one-pixel dimension,
normal clipped output (including black clipped-border pixels), an exact
all-mip-level chain with verified offsets `0,35,41`, and different bounds,
iteration, palette, and continuous-color settings.  The guard checks prove
that no case writes outside its contracted output.

## Maintenance handoff

This handoff is deliberately limited to the accepted ImageSource kernel slice.
The accepted result is commit `e25c584cbd39a2d41397eb060462632108372d95`
(`Add executable MUSA Mandelbrot ImageSource slice`).  The evidence run records
source commit `ae3ed3a0d3aba042411f477a2f3fd18f7bd54f81`; retain both identities
when comparing a future refresh.  The evidence and this handoff are
`DemandLoading/ImageSource/tests/MUSA_MANDELBROT_EVIDENCE.md`.

### Supported launcher path

The exercised public path is:

```text
DemandLoading/ImageSource/include/OptiXToolkit/ImageSource/DeviceMandelbrotImageKernels.h
  imageSource::launchReadMandelbrotImage(const MandelbrotParams&, CUstream)
DemandLoading/ImageSource/include/OptiXToolkit/ImageSource/DeviceMandelbrotParams.h
DemandLoading/ImageSource/src/DeviceMandelbrotImageKernels.cu
```

`DeviceMandelbrotImage::readTile`, `readMipLevel`, and `readMipTail` populate
this parameter structure and call the same launcher in the production source;
the accepted canary intentionally bypasses those wrappers and calls the public
entry point directly.

The canary supplies a `MandelbrotParams` value and a device `float4*`
`output_buffer`; it calls the launcher with `stream == nullptr`, then
synchronizes before checking the output.  `all_mip_levels == false` writes one
`width × height` output and black-fills coordinates outside `clip_width ×
clip_height`.  `all_mip_levels == true` writes the halved chain through 1×1;
the `mips_7x5` allocation records pixel offsets `0,35,41`.  These are the
parameter combinations evidenced below, not a claim for untested values.

### Accepted five-case parameter matrix

The rows are copied from the `Case tests[]` table in
`MandelbrotMusaHarness.mu`.  Bounds are `(xmin, ymin) → (xmax, ymax)`.

| Case | `width × height` | `clip_width × clip_height` | `all_mip_levels` | Bounds | `max_iterations` | `continuous_iterations` | `num_colors` | Output pixels / offsets |
| --- | ---: | ---: | :---: | --- | ---: | :---: | ---: | ---: |
| `tail_67x35` | `67 × 35` | `67 × 35` | `false` | `(-2.0, -1.25) → (0.8, 1.5)` | `41` | `false` | `5` | `2345 / 0` |
| `single_dim_1x9` | `1 × 9` | `1 × 9` | `false` | `(-1.8, -1.1) → (0.3, 1.4)` | `29` | `false` | `5` | `9 / 0` |
| `clipped_13x7_clip_9x5` | `13 × 7` | `9 × 5` | `false` | `(-1.2, -0.8) → (0.6, 0.75)` | `33` | `false` | `5` | `91 / 0` |
| `mips_7x5` | `7 × 5` | `7 × 5` | `true` | `(-2.0, -1.5) → (1.2, 1.0)` | `47` | `false` | `5` | `42 / 0,35,41` |
| `settings_11x9` | `11 × 9` | `11 × 9` | `false` | `(-0.91, -0.35) → (-0.12, 0.18)` | `23` | `true` | `6` | `99 / 0` |

For every row the harness uses the same six-entry palette (RGBA):
`[(1.0,1.0,1.0,0.0), (0.0,0.0,1.0,0.0), (0.0,0.5,0.0,0.0),
(1.0,0.0,0.0,0.0), (1.0,1.0,0.0,0.0), (0.25,0.75,1.0,0.0)]`.
The first four rows use entries 0–4 (`num_colors == 5`); `settings_11x9`
uses entries 0–5 (`num_colors == 6`).  Each row is checked against the
independent host CPU oracle at `abs(actual - expected) <= 2.0e-4 +
2.0e-4 * abs(expected)`, with eight prefix and eight suffix `float4` sentinels
(`12345.25`) around the device output.

### Reproduction identities and exact canary commands

The accepted environment is container image
`MUSA runtime container`, with
`/usr/local/musa/bin/mcc` 5.3.0 (compiler commit
`e828e4b456ccca9b539e5bd0b74c25528e239236`), MUSA runtime 5.2 (`50200`), and
MUSA driver 5.3 (`50300`).  The device was physical GPU index 1, exposed as
logical device 0 by `MTHREADS_VISIBLE_DEVICES=1`: MTT S5000, compute capability
3.1.  The accepted run used `OMP_NUM_THREADS=2`.

Run this exact sequence from the repository root; the final executable runs
all five rows above with its independent CPU oracle and guard canary:

```text
export MTHREADS_VISIBLE_DEVICES=1 OMP_NUM_THREADS=2
/usr/local/musa/bin/mcc --version
/usr/local/musa/bin/mcc_version
/usr/local/musa/bin/musaInfo
/usr/local/musa/bin/mcc -mtgpu -std=c++17 -O2 -I/usr/local/musa/include -I DemandLoading/ImageSource/include DemandLoading/ImageSource/tests/MandelbrotMusaHarness.mu DemandLoading/ImageSource/src/DeviceMandelbrotImageKernels.cu -o /workspace/.musa-test/mandelbrot_harness
/workspace/.musa-test/mandelbrot_harness
```

The accepted output is the five `CASE ...` records and
`MUSA_MANDELBROT_RESULT PASS` already recorded above; this handoff does not
claim a new MUSA run.

### Explicit exclusions

This canary directly compiles and calls the ImageSource launcher.  It does not
use or validate OptiX APIs, an OptiX pipeline, ray tracing, RT cores, texture
objects, or a CPU production fallback.  It is not a CUDA build, a
`DeviceMandelbrotImage`/factory integration test, a performance test, or a
full OptiX Toolkit/full-toolkit validation.  No conclusion about those paths
is covered by the accepted PASS.

### Known risks and boundaries

- Evidence exists only for the five rows and the pinned MUSA image/toolchain,
  MTT S5000 (compute 3.1), and one visible logical device.
- The harness uses the null stream and an explicit device synchronize; stream
  ordering, concurrent launches, and other devices/architectures are not
  evidenced.
- The guard canary checks the tested allocations only.  Callers still must
  provide a valid device `float4*` with enough space for the selected output
  and mip chain.
- `num_colors`, dimensions, clipping, and continuous-color settings outside
  the matrix require a new oracle result before being treated as supported.
- Any MUSA compiler/runtime/driver or upstream source drift invalidates the
  pinned evidence until the refresh gates below pass.

### Periodic upstream/MUSA refresh procedure and gates

1. Record the new upstream source commit and the exact MUSA container image,
   MCC/compiler commit, runtime, driver, visible-device mapping, device name,
   and compute capability.  Compare the launcher and parameter headers with
   the accepted identities above; a production-code change is a separate
   review scope, not a documentation-only refresh.
2. In that pinned environment, run the exact five commands above (changing no
   harness case or tolerance).  Preserve the complete stdout/stderr and the
   command identities in the evidence file.
3. **PASS gate:** compilation and execution exit successfully; all five case
   names appear once; every case has `mismatched_pixels=0`,
   `mismatched_components=0`, `prefix_guard=PASS`, and `suffix_guard=PASS`;
   offsets remain `0`, `0`, `0`, `0,35,41`, `0`; and the final line is exactly
   `MUSA_MANDELBROT_RESULT PASS`.
4. **NO_GO gate (demonstrated failure):** any non-zero command exit,
   missing/duplicate case, changed case identity/offset, tolerance violation,
   guard failure, or final `FAIL` is a demonstrated failure; report `NO_GO`
   and do not label the refresh accepted.
5. **INCONCLUSIVE gate:** if the pinned image, MCC tools, MUSA device, or
   required versions cannot be established, do not substitute another runtime
   or device and do not claim GO.  Resume only after the environment is
   available and the PASS gate is met; then update both source identities and
   the retained result rather than overwriting the prior evidence.

For this documentation-only descendant, run these deterministic checks from
the repository root:

```text
git diff --check e25c584cbd39a2d41397eb060462632108372d95 HEAD
git diff --name-only e25c584cbd39a2d41397eb060462632108372d95 HEAD
```

The second command must list only this Markdown file.  These checks do not
replace the accepted MUSA result or broaden its scope.
