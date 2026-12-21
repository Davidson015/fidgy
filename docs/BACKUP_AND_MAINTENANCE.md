# Backup and maintenance conventions

## Authoritative locations

- Current code: the `fidgy-2.0` branch in `Davidson015/fidgy`, with active Flutter code in `apps/research-demonstrator/`.
- Historical prototype: the preserved `master` branch and `legacy/android-prototype/` on the reconciled branch.
- Documents and private evidence: David's owner-only Fidgy Google Drive project, organised into current documents, development backups, design, historical workspace, private evidence and project control.
- Design: the separate Fidgy 2.0 research-demonstrator Figma file. Preserve the original Fidgy prototype as the historical reference.

The current backup creates a dated snapshot. It does not establish continuous or scheduled synchronisation. The Drive control register contains the observed destination links and verification results.

## Working practice

1. Branch from `fidgy-2.0` for each code change. Commit and push meaningful changes; uncommitted local edits are not protected by a remote repository alone.
2. Update tests and documentation when behaviour changes. Distinguish proposed functionality from implemented and verified behaviour.
3. Save named Figma versions and link the design revision to the relevant code commit. Do not edit the historical prototype to make it appear to be the current implementation.
4. Keep one editable current document per subject. Store dated PDF/ZIP exports as snapshots instead of creating competing working copies.
5. Retain contribution and third-party notice records. Technical control does not replace the actual contributor permission terms.
6. Store credentials, signing keys and recovery codes in a suitable secure vault, separately from public Git and document packs.
7. Add an independent offline backup and periodically restore a sample into an empty folder. Synchronisation alone does not protect against all deletions or account loss.

## Restoring the workspace archive

Download the manifest, all numbered workspace ZIP parts and `restore_workspace.py` from the private Drive historical folder. Run the included helper with the download folder and an empty restore destination. It verifies volume, chunk and final file hashes before accepting a restored file. Symlink targets are recorded but are not recreated automatically.

Git histories are separate `.bundle` files. Clone a bundle into a fresh folder, then overlay the matching working snapshot if the historical HEAD predates the saved demonstrator changes. Reinstall excluded toolchains and dependency caches. Check the snapshot manifest for every excluded path.
