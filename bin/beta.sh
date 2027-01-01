#!/usr/bin/env bash
#
# Prepares a beta release tag (vX.Y.Z-beta.N) that the release workflow and
# FluxCD accept. Run it yourself:
#   ./beta.sh 0.1.1          # next beta number is computed from existing tags
#   ./beta.sh 0.1.1 2        # force beta number 2
#   ./beta.sh 0.1.1 --push   # also push the tag after confirmation
#
# The tag is created on HEAD, which must already be pushed: the workflow builds
# the commit the tag points to.
#
# WARNING: .github/workflows/release.yml tags every v*.*.* release as `latest`,
# pre-releases included. The cluster's OCIRepository uses `ref: latest`, so a
# pushed beta tag is what the cluster will reconcile. Read the summary before
# confirming.

set -euo pipefail

REMOTE="origin"

usage() {
	echo "Usage: $0 <X.Y.Z> [N | --push]" >&2
	echo "       $0 <X.Y.Z> <N> --push" >&2
	exit 2
}

[ "$#" -ge 1 ] || usage

VERSION="$1"
shift

BETA_NUM=""
PUSH=false
while [ "$#" -gt 0 ]; do
	case "$1" in
	--push) PUSH=true ;;
	'' | *[!0-9]*) usage ;;
	*) BETA_NUM="$1" ;;
	esac
	shift
done

# SemVer core only: the beta suffix is added below.
if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
	echo "Invalid version '$VERSION': expected X.Y.Z (no v prefix, no suffix)." >&2
	exit 1
fi

REPO_ROOT="$(git rev-parse --show-toplevel)"
cd "$REPO_ROOT"

# Refuse to tag anything but a clean, fully pushed HEAD.
if ! git diff --quiet || ! git diff --cached --quiet; then
	echo "Tracked files have uncommitted changes. Commit or stash them first." >&2
	exit 1
fi

BRANCH="$(git rev-parse --abbrev-ref HEAD)"
if [ "$BRANCH" = "HEAD" ]; then
	echo "Detached HEAD. Check out the branch you want to release." >&2
	exit 1
fi

if ! UPSTREAM="$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null)"; then
	echo "Branch '$BRANCH' has no upstream. Push it first (git push -u $REMOTE $BRANCH)." >&2
	exit 1
fi
if [ "$(git rev-parse HEAD)" != "$(git rev-parse '@{u}')" ]; then
	echo "HEAD is not the same commit as $UPSTREAM. Push the branch first." >&2
	exit 1
fi

# Next beta number: highest existing N for this version, plus one.
if [ -z "$BETA_NUM" ]; then
	last="$(git tag --list "v${VERSION}-beta.*" |
		sed -E "s/^v${VERSION//./\\.}-beta\.//" |
		grep -E '^[0-9]+$' | sort -n | tail -1 || true)"
	BETA_NUM=$((${last:-0} + 1))
fi

TAG="v${VERSION}-beta.${BETA_NUM}"

# Check the tag against the release workflow trigger (v*.*.*) and against OCI
# tag rules (what ghcr.io and FluxCD accept): [A-Za-z0-9_][A-Za-z0-9._-]{0,127}.
if ! [[ "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+-beta\.[0-9]+$ ]]; then
	echo "Tag '$TAG' does not match vX.Y.Z-beta.N." >&2
	exit 1
fi
if ! [[ "$TAG" =~ ^[A-Za-z0-9_][A-Za-z0-9._-]{0,127}$ ]]; then
	echo "Tag '$TAG' is not a valid OCI tag." >&2
	exit 1
fi

if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
	echo "Tag $TAG already exists locally." >&2
	exit 1
fi
if git ls-remote --exit-code --tags "$REMOTE" "refs/tags/$TAG" >/dev/null 2>&1; then
	echo "Tag $TAG already exists on $REMOTE." >&2
	exit 1
fi

COMMIT="$(git rev-parse --short HEAD)"
echo "Tag:     $TAG"
echo "Commit:  $COMMIT ($(git log -1 --format=%s HEAD))"
echo "Branch:  $BRANCH (pushed to $UPSTREAM)"
echo
echo "The release workflow will push this tag's artifact to ghcr.io and move"
echo "the 'latest' tag to it. The cluster reconciles 'latest', so it will deploy"
echo "this beta once Flux refreshes the source."
echo

read -r -p "Create tag $TAG on $COMMIT? [y/N] " answer
case "$answer" in
[yY] | [yY][eE][sS]) ;;
*)
	echo "Aborted. No tag created."
	exit 1
	;;
esac

# Annotated tag: the workflow reads the tag's commit; the message is the
# annotation. Signing follows the repository config (tag.gpgSign).
git tag -a "$TAG" -m "$TAG: beta pre-release for FluxCD validation"
echo "Created $TAG -> $(git rev-parse --short "$TAG^{commit}")"

if [ "$PUSH" = true ]; then
	echo
	read -r -p "Push $TAG to $REMOTE now? This starts the release workflow. Type the tag to confirm: " typed
	if [ "$typed" != "$TAG" ]; then
		echo "Not pushed. Push later with: git push $REMOTE $TAG"
		exit 0
	fi
	git push "$REMOTE" "$TAG"
	echo "Pushed. Watch the workflow with: gh run watch"
else
	echo "Not pushed. To push: git push $REMOTE $TAG"
fi
