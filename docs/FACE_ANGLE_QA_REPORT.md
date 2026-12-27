# Face-angle QA report (9-angle reference image)

**What this is:** a smoke test of face detection, pose estimation, the width / hairline / chin fit measurements and the static-photo 3D render, using one AI-generated 3×3 reference image (the same face at nine angles).
**What this is not:** calibrated ground truth, a live-camera test, or a physical-device test. The labelled angles are not exact, so nothing here was used to change the depth formula or any tuning constant. **No code was changed in this step.** Nothing was committed, pushed, uploaded or deployed; no production data was touched.

## 1. Inputs and how they were processed
- Source: `qa_photos/face_angle_reference.png` (1254×1254; the file was not on disk, so the image pasted in the chat was saved there).
- Nine tiles were cropped automatically from the detected grid lines (`docs/face_angle_qa/analyze_angles.py`); grid borders and the caption strip at the bottom of every tile (bottom 15%) are excluded. Crops: `docs/face_angle_qa/crops/*.png` (about 408×347 px each).
- Detector: the app's own `mobile/assets/models/face_landmarker.task` through MediaPipe 1.5.0 (Python, IMAGE mode, blendshapes + facial transformation matrix). The width / hairline / chin maths is a copy of `FaceFit.kt` (`landmarkInCanonical`, `factors`) with the same constants; `zk` scales the landmark-depth term (**zk = 1 is the app's current formula**).
- Outputs: `landmarks.json` (all 478 normalised landmarks per pose), `measurements.json` (per-pose measurements, matrices, blendshapes, key landmarks), `depth_sweep.json`, `renders/` (27 emulator screenshots), `contact_sheet.png`.
- Tracking confidence: **not available** (the Face Landmarker task does not return one).

## 2. Detection and pose (all nine detected, 478 landmarks each, 0 landmarks outside the frame)
| Pose | Label yaw/pitch/roll | Detected | Landmarks | Est. yaw | Est. pitch | Est. roll | Distance cm | Face bbox px (w×h) | Out-of-frame landmarks |
|---|---|---|---|---|---|---|---|---|---|
| front | 0/0/0 | yes | 478 | 0.3 | 1.6 | 0.9 | 27.9 | 158×189 | 0 |
| left45 | -45/0/0 | yes | 478 | -30.5 | 7.0 | 5.0 | 28.6 | 146×181 | 0 |
| right45 | +45/0/0 | yes | 478 | 29.2 | 8.2 | -6.4 | 28.5 | 151×179 | 0 |
| left90 | -90/0/0 | yes | 478 | -60.1 | 5.2 | 2.1 | 30.6 | 129×166 | 0 |
| right90 | +90/0/0 | yes | 478 | 57.4 | 4.4 | -9.5 | 30.5 | 129×160 | 0 |
| up30 | 0/+30/0 | yes | 478 | 0.1 | 39.2 | -0.1 | 27.7 | 165×159 | 0 |
| down30 | 0/-30/0 | yes | 478 | -0.4 | -19.1 | -0.1 | 27.9 | 157×172 | 0 |
| tiltleft20 | 0/0/-20 | yes | 478 | -2.5 | 0.4 | 20.6 | 29.0 | 167×180 | 0 |
| tiltright20 | 0/0/+20 | yes | 478 | 4.5 | 0.8 | -20.2 | 28.9 | 167×182 | 0 |

Estimated angles are derived from the pose matrix (sign: left = negative yaw; up = positive pitch). Compared with the labels: yaw is **under-estimated** (labelled ±45 → about ±30; ±90 → about ±58), pitch up is over-estimated (30 → 39) and pitch down under-estimated (-30 → -19); roll is accurate (±20). Whether the image or the estimator is off cannot be decided from an AI image. Profiles are detected, but about half the face is occluded, so their measurements are unreliable.

## 3. Fit measurements (canonical face frame, cm)
| Pose | App gate (yaw<=22, pitch<=25) | width factor raw zk=1 (app) | zk=0.5 | zk=0 | hairline sy raw (zk=1) | beard sy raw (zk=1) | chin y cm (zk=1) | jaw half-width cm 3D | mouth width cm 3D | nose-chin cm |
|---|---|---|---|---|---|---|---|---|---|---|
| front | adapts | 1.287 | 1.147 | 1.008 | 1.063 | 1.098 | -9.86 | 7.46 | 5.77 | 9.97 |
| left45 | skipped | 1.200 | 0.956 | 0.713 | 1.152 | 0.999 | -8.75 | 7.18 | 6.16 | 8.68 |
| right45 | skipped | 1.253 | 1.012 | 0.770 | 1.145 | 0.977 | -8.51 | 7.29 | 6.56 | 8.85 |
| left90 | skipped | 0.954 | 0.562 | 0.169 | 1.042 | 1.020 | -8.99 | 5.81 | 5.31 | 8.38 |
| right90 | skipped | 1.001 | 0.594 | 0.188 | 0.936 | 1.003 | -8.79 | 6.36 | 6.41 | 8.14 |
| up30 | skipped | 1.306 | 1.179 | 1.052 | 1.926 | 0.836 | -6.92 | 6.26 | 5.29 | 8.20 |
| down30 | adapts | 1.210 | 1.103 | 0.996 | 0.787 | 1.406 | -13.31 | 7.33 | 5.98 | 11.66 |
| tiltleft20 | adapts | 1.285 | 1.146 | 1.007 | 1.078 | 1.050 | -9.32 | 7.56 | 5.86 | 9.33 |
| tiltright20 | adapts | 1.293 | 1.149 | 1.004 | 1.097 | 1.045 | -9.26 | 7.52 | 5.80 | 9.38 |

"App gate" is the existing `ShapeAdapter` rule (updates only while |yaw| ≤ 22° and |pitch| ≤ 25°, using the estimated angles above; the app's own yaw/pitch come from its tracker and may differ slightly).

## 4. Findings
### F1. Width factor hits the +10% limit on every pose the app accepts — reproduced, cause not settled
- Raw width factor with the current formula: 1.287 (front), 1.210 (down), 1.285 / 1.293 (tilts) — all four clamp to +10%, exactly the saturation seen earlier on the HUD, so the width adaptation currently acts as a constant +10% widening rather than adapting to the face.
- The depth term causes it: without it (zk = 0) the frontal factor is 1.008. With the current formula the nose-to-cheek depth gap on the front pose is 0.29 image-widths while the face is 0.39 wide, i.e. about 11 cm for a face about 15 cm wide, more than a real nose-to-cheek depth.
- **But this image cannot pick the right scaling.** A self-consistency sweep (same face, 478 landmarks, all poses; `depth_sweep.json`) is almost flat: mean landmark spread across the seven non-profile poses is 2.42 cm (zk 0), 2.01 (zk 0.5), 1.96 (zk 0.7–0.8), 2.01 (zk 1.0) and 2.30 (zk 1.5). The mean width factor is 0.97 / 1.10 / 1.17–1.20 / 1.26 at the same settings, so even a reduced depth term leaves this face above +10%, and the face may genuinely be wider than the canonical mesh.
- **Not changed.** A decision needs measured, scaled ground truth (real faces of known width on a physical device, or photos with a reference object).

### F2. Hairline and chin factors swing with head pitch
Hairline factor: 1.06 front vs 1.93 (up) and 0.79 (down); beard (chin) factor: 1.10 front vs 0.84 (up) and 1.41 (down). The chin landmark moves from -9.9 to -13.3 cm (down) and -6.9 cm (up). The app clamps these to ±10%, so the visible effect is hair/beard size jumping between -10% and +10% when the head nods. The existing gate hides up30 (estimated pitch 39° > 25°) and the 45° yaws, but **down30 (estimated -19°) slips through the 25° pitch gate**. A tighter pitch gate (roughly 12–15°) would exclude it, but that rests on one AI image with uncertain angles, so it is a recommendation to validate on a device, not a change.

### F3. Yaw handling
At about 30° (estimated) yaw the width factor (1.20 / 1.25) and hairline (1.15) remain plausible but are skipped by the gate (22°), which is the intended behaviour. Measurements are not pose-invariant: cheek half-width in 3D ranges 9.2–10.0 cm across the seven non-profile poses (about 4–8%), jaw half-width 7.2–7.6 cm (steady), nose-to-chin 8.2–11.7 cm (pitch-dependent). No landmark-normalisation or coordinate-conversion error was found: all landmarks lie inside the frame, x/y scale with the image's own aspect ratio, and results are consistent between left and right poses (mirror pairs agree within about 0.05 on the factors).

### F4. Rendered result on the static photos (emulator, still-photo screen)
Hair = Curly Top, beard = second beard option (Short Boxed Beard); see `contact_sheet.png` (columns: before / hair / hair + beard).
- **Front, tilt left/right (±20° roll), ±30° estimated yaw:** hair and beard draw on the face, follow the head tilt and the face outline, and the eyes, nose and cheeks stay clear. The hair front is ragged (hard cut edge), and the beard looks speckled / semi-transparent rather than solid.
- **Profiles (estimated ±58°):** hair and beard still draw. Hair speckles show through at the ear, and the hair front does not follow the real hairline; the beard stays near the jaw.
- **Looking up:** **defect.** Black fringe bars hang across the forehead and eyes (a rigid model cannot fold the fringe back); the beard is partly visible below the chin.
- **Looking down:** hair covers the forehead; the beard renders as a **solid dark chin band**, unlike the speckled look in other poses (unexplained; the chin factor there is at its +10% limit).

### F5. Items checked, no defect found
Face detection, landmark count and frame bounds on all nine crops, roll estimation (±20.6° / -20.2° for ±20° labels), left/right symmetry, and jaw half-width consistency for yaw ≤ 30° / tilted faces.

## 5. Limitations
- AI-generated image: not calibrated, labels are not exact angles, a single identity, a plain background, no real camera noise.
- Static photos exercise detection, pose-from-matrix, fit maths and the 3D renderer only. **Live-camera tracking (smoothing, prediction, latency, motion) was not tested.** **No physical device was used** and nothing is claimed about device performance or alignment.
- The emulator renders on the Mac GPU. Screenshots show placement only.

## 6. Tests run (actual results, this step, terminal)
| Check | Result |
|---|---|
| `python analyze_angles.py` | 9/9 faces detected, outputs written |
| `flutter analyze` | 2 known baseline issues only |
| `flutter test` | 1041 passed, 17 skipped, 1 failed (known `widget_test.dart` baseline) |
| Kotlin unit tests (`:app:testDebugUnitTest`, JDK 17) | pass |
| Backend `pytest` | 487 passed |

## 7. Recommended next steps (not done)
1. Validate F1 on a phone with real faces of measured width before touching the depth term; consider logging the raw (unclamped) factors so saturation is visible in the HUD.
2. Re-test the pitch gate (F2) on a device across nods, then decide on a tighter threshold.
3. Look at the rigid-fringe problem when looking up (F4) and the beard's solid-vs-speckled appearance on a real GPU.

---

## Follow-up: the three rendering defects (causes, fixes, before/after)

Evidence: the 27 emulator screenshots in `face_angle_qa/renders/`, the offline renderer `face_angle_qa/sim_render.py` (it reproduces all three defects from the real GLBs and the real MediaPipe pose matrices), and the model data. Depth, width and pose constants were **not** changed. Everything is local and uncommitted; nothing was deployed. Physical-device validation is still pending (still photos on an emulator only).

### 1. Black fringe bars across the eyes when looking up
- **Cause (confirmed in the sim):** the bar is almost entirely hair *cards* (fringe/sideburn strands). The skull and lower-face occluders only hide hair that is *behind* them; these cards hang 2–3 cm *in front of* the forehead and cheeks, so seen from below they project over the brows, eyes and down the cheeks. Removing the lower-face occluder changed nothing, and with no occluders the cards cover the whole face. The estimated pitch of 39° (the label is 30°) makes it worse.
- **Fix:** `FitProfileCodec` adds a depth-only eye-and-cheek slab to every hairstyle (model-space centre (0, −0.01, 0.09) m, radii (0.085, 0.05, 0.05) m, off with `"eyeClearOccluder": false`). Variants tried in the sim: a thin eye band left sideburn streaks on the cheeks; this size removed them and cost ≈3% of hair pixels on frontal / 45° poses.
- **Measured (sim, up30):** eye+brow area covered by hair 51% → 0%. Emulator: the bar and cheek streaks are gone (two stray dots remain).
- **Remaining:** at up30 almost no hair is drawn afterwards, because the pitch is over-estimated (39°) so the hair lands off the head. The cause is the pitch estimate, not the occluder; it needs real camera photos.

### 2. Hair speckles near the ears in profile
- **Cause (confirmed in the sim):** the ear sticks out of the skull occluder, so the semi-transparent cap and card hair behind/at the ear is drawn over the ear.
- **Fix:** two small depth-only ear volumes at the authoring head's ears (`±0.076, −0.012, −0.004` m, radii 0.016/0.0364/0.0208 m; off with `"earOccluders": false`).
- **Measured (sim):** hair over the ear region 22% / 19% (left/right 90°) → 1% / 1%. Emulator: the ear is clear in both profiles; a few specks remain at the ear's rear edge (left) and front edge (right).

### 3. Solid dark beard band when looking down
- **Cause (partly confirmed):** the beard asset is dense and dark by design (it looks the same on the frontal photo), so the "band" is not an artefact. What *does* go wrong is the fit: the 9-angle data shows the chin factor is 1.10 facing the camera but **1.41 at an estimated −19° pitch** (0.84 looking up). The vertical landmark depth is unreliable once the head tips, and the 25° pitch gate let this biased measurement in, stretching the beard 10% past the chin (the sim shows the beard spilling below the chin at ×1.1 and staying on the face at ×1.0). The shell is not hidden by the occluder (it lies ≥ 6% outside it) and jawOpen ≈ 0, so neither is the cause.
- **Fix:** the shape-measuring pitch gate in `ShapeAdapter` is tightened 25° → 12° (`MAX_ADAPT_PITCH_DEG`). Yaw gate, the depth formula and all fit constants are unchanged.
- **Emulator (down30, beard only):** the beard now sits on the jaw/chin instead of running past it. The dense dark look is unchanged because it is the asset's own look.
- **Remaining:** translucency/sorting of BLEND-mode cards was not tested; a Complete Look (hair + beard) screenshot at down30 was captured before the beard finished loading, so it is not a valid comparison.

### Regression tests
- `FitProfileCodecTest`: ear occluders (two, symmetric, at the head's ears, switch off, not added twice, not on beards); eye/cheek slab (covers eyes to cheeks, stops below the hairline, switch off, not twice).
- `FaceFitTest`: a head tipped −19° is not measured by `ShapeAdapter`.
- `face_angle_qa/defect_metrics.py`: before/after numbers above (up30 eye+brow 51% → 0%, ears 22%/19% → 1%/1%, frontal hair 30,747 → 29,819 px).

### Before / after
`face_angle_qa/before_after_defects.png`: top row before, bottom row after (up30, left90, right90, down30 with hair+beard; the last bottom panel is the unreliable early capture noted above — use `renders_after/down30_beard.png`). All `renders_after/*.png` are emulator screenshots of the still-photo screen.

### Checks
Kotlin unit tests pass; backend pytest 487 passed, ruff clean; `flutter analyze` 2 known baseline issues; `flutter test` 1041 passed, 17 skipped, 1 failed (known `widget_test.dart` baseline).
