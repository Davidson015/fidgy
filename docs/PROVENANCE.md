# Reconciled source provenance

Reconciliation date: 21 December 2026. Product evidence date: 13 October 2026. Application document baseline: 16 October 2026.

The active Flutter app is copied byte-for-byte from the 144-file final source manifest for 0.2.4+9. It is not rebuilt or modified by this backup. The separate `source-manifest.json` records each active file's SHA-256 identity relative to `apps/research-demonstrator/`.

The Flutter repository's existing local HEAD is `235d03422f2d7ccb4ec18b906e0042aab8336e4d`. The current demonstrator includes later working-tree changes beyond that historical commit. Those changes are included in the reconciled branch; merely backing up the old commit would omit them.

The original Android history is retained through the original repository parent commit `08c712b39543a4e5796c0b20ecf022a8771b3086`. The Android working source is under `legacy/android-prototype/`; machine-specific IDE files and generated caches are excluded from this branch.

Complete Git-history bundles for both local repositories and the filtered working files are separately preserved in the private Drive backup. Their successful bundle verification does not itself verify a new app build.

Retained test results: 56 source tests, nine browser checks, eight physical-Samsung synthetic checks and 50 independent event/geometry recomputations. Automated physical-device input remains synthetic. Founder fit feedback relates to 0.2.3+8, with its geometry unchanged in the final guard build. No clinical or paying-customer validation is inferred.
