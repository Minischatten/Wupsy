# Local hotfix check (S3)

This tool checks an independently approved change before a build. It has no
release authority. The current [distribution procedure](DISTRIBUTION.md) and
[real Sparkle checks](../../CONTRIBUTING.md#recheck-after-every-sparkle-update)
still apply. S3 does not start workflows, sign releases or update refs.

## Trust boundary

Start in a clean, trusted control checkout outside the candidate. Verify the
control commit C and the runner, Python, Git and Apple tools independently
before invoking anything. The program and its imports are already running
when it compares their bytes with C. Never use H to supply the checker, its
environment, the Git configuration or evidence. Use a trusted local Git
directory with complete, stable objects, current main and hotfix branch refs
and verified tags. A linked worktree's .git pointer is not a Git directory.

The maintainer independently confirms the exact SHA-256 of order.json after
reviewing the patch, intermediate commits, vendor evidence and applicable rules.
Get this value from the personal approval record outside H. Computing it from
the file being checked would defeat this control. Check for revocation. Keep
the evidence directory private, outside all candidate trees and unchanged
throughout the check. Use copies from the release archive, never edit originals.

Obtain the two historical maxima independently from publication records,
tags and archived evidence across both release paths, including withdrawals.
Supply the current confirmed Latest tag separately. Resolve any uncertainty
about earlier delivery before use. Local refs and an offline checker cannot
establish completeness, freshness, non-delivery or who approved a digest.

```sh
python3 -I -B scripts/check-hotfix.py --git-dir "$GIT_DIRECTORY" \
  --evidence "$EVIDENCE" --approved "$CONFIRMED_SHA256" \
  --highest "$PUBLISHED_VERSION_MAX" "$PUBLISHED_BUILD_MAX" --latest "$LATEST_TAG"
```

Exit 0 prints a local-scope-only JSON result. Record the invocation inputs,
result, stderr and the evidence with the release report. A nonzero exit,
missing result or subsequent change invalidates use of the result. Check
again against the current history and exact candidate before signing and
publishing. The pre-build check expects the target tag to be absent.
Always refer to the full verified candidate SHA for later steps.

## Inputs in the evidence directory

Use UTF-8 JSON with LF at the end, unique keys, no unknown fields, and
lowercase hex (Git SHA-1 object names, SHA-256 file digests). Hash exact
bytes. Prepare the vendor and release evidence first, then the review and
patch, then the order. The approval digest is external.

- **order.json** has exactly format (wupsy-hotfix-1), repository
  (Minischatten/Wupsy), base, control (C), candidate, rules and scope.
  Base has version, build, tagObject (direct tag target), commit (B) and
  dmgSha256. Candidate has version, build and commit (H). Numbers are decimal
  strings, version has three components. Both numbers must exceed the
  respective historical maximum. The patch stays in the same major/minor
  line. A discrepancy between Latest, B and historical maxima stops S3.
- **rules** maps repository paths to blob IDs from C. Include PROJECT.md,
  CONTRIBUTING.md, SECURITY.md, docs/DEVELOPMENT-ARTIFACTS.md,
  docs/releases/DISTRIBUTION.md, docs/UPDATE-CHECKLISTE.md,
  docs/ARCHITECTURE.md, docs/METAL-PRESENTATION.md and all other applicable
  contracts. Review new and transitive references manually. The checker
  verifies the minimum set and every supplied entry.
- **scope** has kind, risk, patchSha256 and reviewSha256. Supported profiles
  are sparkle with A or B and product with local. Other suppliers have no
  qualified profile. They stop before any build.
- **approved.patch** is the reviewed, full binary-capable Git diff directly
  from B to H. Use full object names, ordinary a/ and b/ prefixes and no
  external diff or text conversion. The checker applies the patch to B in
  a private index and compares the complete tree ID with H.
- **review.json** is the machine-readable review bound by reviewSha256.
  The following field names are exhaustive. reason, change, effect,
  countercheck, callers, risks, boundaries and tests are nonempty single-line
  descriptions. Describe the affected versions, integration review, exclusions,
  tests and any extra obligations. S3 has no exception switch. commits is a
  nonempty array of objects with commit and purpose, oldest first, excluding
  B and ending at H. originSha256 binds herkunft.provenance. sources maps
  each approved existing Swift path under Sources/Wupsy to the SHA-256 of its
  exact final bytes, empty for pure A. supplier is empty for product changes.
  The reviewer must exclude critical changes, including security decisions,
  even where a file would otherwise be eligible. A hash cannot establish
  semantic safety. File stems starting with Sparkle, Update, LibraryBackup
  or LibraryRestore are rejected even with a matching source hash.
- **Previous release** uses Wupsy-<version>.dmg, its .dmg.sha256 sidecar,
  herkunft.provenance, abnahme.json, appcast.xml, hinweise-de.txt and
  hinweise-en.txt. The checker verifies the approved image hash, provenance,
  acceptance and both signatures with the trusted public settings. It never
  mounts or launches the image. Keep the existing public download comparison,
  embedded version check and acceptance evidence.
- **Sparkle only** requires Sparkle-for-Swift-Package-Manager.zip and a
  separately confirmed supplier.txt in the existing name=value format,
  one field per line. Fields are repository (sparkle-project/Sparkle), tag
  (numeric version), commit (upstream tag's resolved SHA), url (official
  release asset) and sha256 (ZIP). The review's supplier object has version,
  tagCommit, url, sha256, frameworkSha256 and evidenceSha256 (supplier.txt).
  Obtain upstream facts independently of the patch. Retain the original
  vendor records and source review. Offline consistency does not authenticate
  the publisher. Review the complete dependency graph, helper permissions,
  signatures, transitive changes and integration before confirming the order.

## Limits and checks

The linear history must introduce each changed file once, directly with its
approved final contents. Empty commits, merges, edits later reverted or
refined, added or removed files, mode changes and changes to tests, CI or
check logic are outside this first implementation. Changed files must be
regular files. Unchanged links in B stay intact. The approved Sparkle profile
accepts only exact metadata substitutions, unchanged signing tools and
license covered by the existing notice. The ZIP is read in memory, never
extracted or run. Framework names, links, contents and executable bits use
the verify-app.py digest representation. A changed package layout, license,
tool, unsupported patch or other unexpected change requires separate review.
Actual package signature, ABI and functional checks remain necessary.

Run the local synthetic suite from the trusted source directory with
`python3 -I -B scripts/test-check-hotfix.py`. It creates temporary objects
and refs in a UUID directory, uses a transient in-memory CryptoKit identity
and checks expected refusal codes. Capture both output streams. No Wupsy
build or existing release is required. The printed temporary directory is
removed through check_data.py after the run. If interrupted, retain the log
and investigate leftovers before any separately approved cleanup.
