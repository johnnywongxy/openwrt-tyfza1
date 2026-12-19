#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Publish a flattened tree as the master branch of a generated source repository.
#
# Usage: publish.sh <flattened-tree> <publish-directory> <repository-url>
#
# The first run creates master as one commit that holds the whole tree. Later
# runs put the new tree in a commit on top of the published master, so history
# is a list of upstream states and nothing is force-pushed. Callers set the git
# author and committer through GIT_AUTHOR_* and GIT_COMMITTER_*.
set -eu
export PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
umask 022
WORK=$(realpath "${1:?Usage: publish.sh flattened-tree publish-directory repository-url}")
PUB=$(realpath -m "${2:?Usage: publish.sh flattened-tree publish-directory repository-url}")
URL=${3:?Usage: publish.sh flattened-tree publish-directory repository-url}
[ -n "${GIT_AUTHOR_NAME:-}" ] && [ -n "${GIT_COMMITTER_NAME:-}" ] || {
    echo "Set GIT_AUTHOR_NAME and GIT_COMMITTER_NAME" >&2
    exit 1
}

if [ ! -d "$PUB/.git" ]; then
    mkdir -p "$PUB"
    git init -q -b master "$PUB"
    git -C "$PUB" remote add origin "$URL"
else
    git -C "$PUB" fetch -q --depth=1 origin master
    git -C "$PUB" checkout -q -B master FETCH_HEAD
    git -C "$PUB" rm -rq --ignore-unmatch .
fi
# Take the files of the generated commit itself rather than copying the
# directory: OpenWrt's .gitignore also matches files OpenWrt tracks, and a
# tree that has been built holds its outputs next to the sources.
git -C "$WORK" archive --format=tar HEAD | tar -x -C "$PUB"
git -C "$PUB" add -A --force
if git -C "$PUB" diff --cached --quiet; then
    echo "No changes: $(git -C "$PUB" log --format='%h %s' -1 | cut -c1-90)"
    exit 0
fi
git -C "$WORK" log -1 --format=%B > "$PUB/.git/TYFZA1_COMMIT_MESSAGE"
git -C "$PUB" commit -q -F "$PUB/.git/TYFZA1_COMMIT_MESSAGE"
rm -f "$PUB/.git/TYFZA1_COMMIT_MESSAGE"
echo "Committed $(git -C "$PUB" log --format='%h %s' -1 | cut -c1-100)"
git -C "$PUB" show --stat --format= HEAD | tail -n 1
