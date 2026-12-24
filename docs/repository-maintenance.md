# Repository and CI maintenance

## Repository roles

- RongleXie/xingyu-theater-public is the current build authority while the private Actions budget is exhausted.
- RongleXie/xingyu-theater remains the private development and release coordination repository.
- A private branch is not a release until it is merged to the selected release branch and its own CI run succeeds.

## Public snapshot boundary

The public workflow runs app/tool/check_public_snapshot.py. The check rejects Trellis metadata, agent metadata, artifacts, reports, caches, credentials and private key files. Local .trellis, .codex, .agents, .artifacts and analysis files stay untracked and are never copied into the public mirror.

## Release evidence

Every Android and Windows artifact must contain a release manifest with the source commit, Actions run, dependency lock digest, source tree digest and a SHA-256 entry for every packaged file. verify_release_pair.py must verify that the two platform manifests refer to the same commit, run and source tree before a release is accepted.

## Recovery after a private Actions reset

1. Check the private repository budget and confirm runners can start jobs.
2. Compare the private PR #1 with public main and inspect the merge base.
3. Merge only the already verified changes into private main.
4. Run the full private workflow with live=false, then with live=true when online checks are needed.
5. Record run IDs, conclusions, artifact IDs and any remaining failures in the release log.
6. Keep public main as the fallback build authority until the private run passes the same checks.

## Current review state

As of 2026-12-24, public main at 9efb4d3 passed run 51444574970. Private main at 920ab3c failed run 51093616441 before useful step evidence was available. The private Actions allowance reported by the account page is exhausted until 2027-01-01.
