# Security hotfix workflow (S4)

Local implementation for qualification only. The existing [release procedure](DISTRIBUTION.md),
physical regression, personal acceptance, real Sparkle checks and key ownership remain in force.
A successful gate is CI evidence only. Only the maintainer may start or inspect runs.

## Trust and one-time setup for a later trial

- Review the full control tree C on protected main, including the workflow, actions pinned
  by SHA, scripts, rules and dependencies. Include the S3 checker and its control files.
  The workflow is intentionally absent from historical B. Never dispatch it from H.
- Protect an environment named security-hotfix, restricted to the protected main branch.
  Require the maintainer's explicit review for the exact run, attempt and C before access.
  Ensure the configured reviewer can approve a manual start under the actual self-review
  policy. Restrict changes to main, the environment, reviewers and secrets. Verify the
  actual workflow path and commit externally. A different workflow cannot be made
  trustworthy by a check in its own code. No repository-wide fallback secrets.
- The two environment secrets HOTFIX_PACKET_URL and HOTFIX_PACKET_SHA256 belong only
  to preflight. Use an approved private, direct, short-lived, read-only HTTPS object URL
  for one ZIP and the lowercase SHA-256 of the exact ZIP independently confirmed locally.
  Redirects are rejected. No general storage credential, keychain, personal data beyond
  the reviewed evidence, or signing key. Never send these values as workflow inputs.
  No storage service, repository setting, environment or secret is provisioned by S4.
  If a suitable protected transfer is unavailable, stop. The URL must remain valid until
  retrieval. Disable it after use. Replace both secrets for the next authorized packet.
- A public repository exposes branches, diffs, logs and workflow artifacts. Resolve
  disclosure timing first. Treat the proof, actor, published version, commit IDs, skip
  names, test logs and candidate DMG as potentially public. No private vulnerability
  details in public outputs. Keep the original packet and approval record privately.
- See GitHub's [manual dispatch](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow),
  [environment protection](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments),
  [workflow variables](https://docs.github.com/en/actions/reference/workflows-and-actions/variables),
  [job records](https://docs.github.com/en/rest/actions/workflow-jobs) and
  [artifact API](https://docs.github.com/en/rest/actions/artifacts).

## Inputs for each authorized run

Start with the exact [S3 evidence](HOTFIX-CHECK.md), including the approved patch,
review, previous release and upstream evidence as applicable. Add approval.json with
exactly these string fields in UTF-8 with a final LF. The values below are placeholders.

```json
{
  "control": "<full C>",
  "actor": "<authorized GitHub login>",
  "order": "<independently confirmed order.json SHA-256>",
  "inventory": "<SHA-256 of canonical all.txt>",
  "skips": "<SHA-256 of canonical allowed runtime skips>",
  "highestVersion": "<highest published version>",
  "highestBuild": "<highest published build>",
  "latest": "v<confirmed latest version>"
}
```

Derive the inventory from the independently compared physical and VM lists for H.
Use exact SwiftPM WupsyTests. identities, sorted bytewise, UTF-8 with one LF per
identity, no headings. Include the three desktop identities in all.txt. For skips use
only the exact approved CI runtime skips across both jobs, in the same representation.
An empty list is zero bytes. Review every skip reason separately. A difference in
either direction stops the gate. Do not copy lists from a failed run to obtain a pass.

ZIP only the required flat, regular files. Do not include an enclosing path, hidden
metadata, caches or tools. Maximum compressed and uncompressed size 384 MiB each,
at most 64 entries. The packet digest binds this approval to the evidence. The
workflow_dispatch input order_sha256 must separately match the approved order.
Verify publication history and non-delivery independently. Do not infer either from
Latest. The hotfix/<version> branch and base tag must be available in the repository.

## Execution

1. **preflight** runs on macOS 26 with Darwin and CryptoKit, from a full checkout of
   C. It maps S3 branch lookups to fetched remote-tracking refs, checks the dispatch,
   confirmed packet, authorization, rules, B, H, tree, previous signatures, upstream
   evidence and public Latest DMG digest. H is read as Git objects only. The small
   proof contains no packet URL. The checkout of H in other jobs depends on success.
2. **package**, **part1** and **part2** run on independent macOS 26 machines.
   Each checks the proof, C and the exact H checkout before using product inputs.
   Package uses the standard format, layout and DMG checks. One original DMG, its
   checksum and the standard nine-field provenance form the package. ref identifies
   the workflow branch, commit identifies H. GITHUB_SHA always means C, including
   the existing resource logger's commit field. The adapter logs H and its tree.
   Both test jobs register types, build the full optimized debug target and check
   the inventory before running. C supplies ci-inventory.py, the desktop list,
   test options, partition and XCTest validation. No product job has packet credentials.
3. **compat** starts on macOS 15 after preflight and package. It downloads the original
   archive by ID and verifies it against the API, upload output, H and exact attempt.
   It reuses ci-compat-env.sh, the mount operation of ci-compat-artifact.sh and
   ci-compat-app.sh. A private copy of C's app verifier receives the one S3-confirmed
   Sparkle digest so a legitimate version change can pass. The original image stays
   unchanged. The existing smoke test uses an isolated ad-hoc signed copy. A fallback
   termination is insufficient. No rebuild or XCTest on 15. The manual regular
   macos15-compat.yml still selects only regular ci.yml runs.
4. **gate** runs on Ubuntu with a fresh full C checkout. It requires the five successful
   dependencies and the GitHub job records of this attempt. It reads the four archives
   by their reported IDs, comparing run, workflow, C, attempt-specific name, size,
   raw archive SHA-256 and exact contents where applicable. It rechecks both XCTest
   logs, source metadata, inventory union, skip names, original DMG, and the 15 report
   bound to the same archive. It checks fetched refs, current Latest and changes since C.
   Only changes under Sources or Tests outside the listed rules and Markdown may
   pass this last comparison. Review such changes and record both commits. Any
   changed control inputs require a new review. The evidence JSON records the
   workflow ID, proof, jobs, test and archive evidence. The gate cannot attest its own
   completion. Check the completed run and gate artifact independently after it ends.

No partial retries. A new complete attempt must produce every dependency again.
If a run is cancelled, the gate is missing, any evidence is inconsistent, or the final
upload failed, stop. A fresh dispatch is preferable after a change. Runs use separate
artifact names per run, attempt and role. Seven days is the upload retention period.
Save evidence from every attempt according to [development artifacts](../DEVELOPMENT-ARTIFACTS.md).
Archive original logs including image and toolchain details, the package ZIP, evidence
JSON, artifact IDs, sizes, checksums and test selections in time. Record the gate job
and its own artifact separately. Verify the original DMG locally and repeat publication
and rule checks before release. This workflow has no publishing step.

## Offline verification

On a Mac with Git, Python 3, Ruby with YAML, Xcode and CryptoKit, run
`python3 -I -B scripts/test-ci-hotfix.py` from the trusted source. Capture stdout and
stderr in a new private log. The test reuses S3's temporary Git objects and disposable
signatures. External calls, product build commands, real XCTest execution, GitHub jobs,
DMG mounting and app launch are simulated. Workflow structure and shell syntax are
checked locally. GitHub expression evaluation and hosted runner behavior require the
separately approved S5 trial.

The run assumes protected C, trusted GitHub infrastructure and fresh runners. It cannot
protect against arbitrary code execution taking over an already authorized runner,
a compromised approval channel, or later ref changes. No third-party hosted trial
repository will pass the fixed production identity checks as-is. A separate reviewed
lab configuration with synthetic identities, feed and release responses is needed
for S5. Do not add a production bypass flag.
