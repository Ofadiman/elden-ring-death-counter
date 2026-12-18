---
name: release
description: Publish a new GitHub release of the Elden Ring death counter by pushing a version tag, which makes the release workflow build the zip and create the release. Use this whenever the user wants to release, publish, ship or tag a new version, cut v1.x.y, or asks how releases of this repo are made, even if they only say "make a release" or "bump the version".
disable-model-invocation: true
---

# Release

Releases are built by GitHub Actions, not by hand. `.github/workflows/release.yaml` runs when a tag starting with `v` is pushed. It zips `DeathCounter.ps1`, `Start.cmd` and `README.md` into `elden-ring-death-counter-<tag>.zip` and creates a GitHub release for the tag, with notes generated from the commits since the previous release. Your job is to push the right tag and confirm that the release came out.

Pushing a tag publishes a release that anyone can download, and a published tag is awkward to take back. So settle the version with the user, and get their go-ahead before pushing, unless they already gave both in their request.

## Steps

1. **Check that the release will contain what the user expects.** The workflow builds from the tagged commit, as it is on GitHub.
   - `git status --short`: uncommitted changes are not part of the release. Tell the user and ask whether to commit them first; don't commit without being asked.
   - `git fetch origin` then `git status -sb`: the local branch should match `origin/main`. If commits are not pushed yet, they need pushing first, or the tag points to a commit GitHub does not have.

2. **Choose the version.** Find the latest one with `git tag --list 'v*' --sort=-v:refname | head -1`; with no tags yet, the first release is `v1.0.0`. Versions follow `vMAJOR.MINOR.PATCH`:
   - PATCH for fixes, such as a corrected offset or a message,
   - MINOR for new behaviour that keeps working the same way for the user,
   - MAJOR for changes the user has to act on, such as renamed files or a different way of starting the counter.

   Look at `git log --oneline <latest-tag>..HEAD` to suggest a version, and say why.

3. **Tag and push** the tag, using the remote `origin` (its SSH host alias `ofadiman.github.com` holds the right key):

   ```sh
   git tag v1.2.3
   git push origin v1.2.3
   ```

   Use a lightweight tag as above; the release notes come from the workflow, so an annotated tag message adds nothing.

4. **Watch the workflow and check the release.**

   ```sh
   gh run list --workflow release.yaml --limit 1
   gh run watch <run-id> --exit-status
   gh release view v1.2.3
   ```

   The release should list one asset, `elden-ring-death-counter-v1.2.3.zip`. Give the user the release URL.

## If the workflow fails

Read the log with `gh run view <run-id> --log-failed` and fix the cause in a normal commit. Then move the tag to the fixed commit, which is fine here because the release was never created:

```sh
git push origin :refs/tags/v1.2.3
git tag --force v1.2.3 <fixed-commit>
git push origin v1.2.3
```

If the release was created but is wrong, don't move the tag under it silently: tell the user, and suggest releasing the fix as the next PATCH version.
