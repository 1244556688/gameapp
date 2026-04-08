#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ANDROID_DIR="$ROOT_DIR/android"
APK_PATH="$ANDROID_DIR/app/build/outputs/apk/release/app-release.apk"
REPO_SLUG="${GITHUB_REPO:-1244556688/gameapp}"
RELEASE_TAG="${GITHUB_RELEASE_TAG:-latest}"
JAVA_HOME_DEFAULT="/usr/lib/jvm/java-21-openjdk-amd64"
COMMIT_MESSAGE="${1:-chore: publish app update}"
RELEASE_TITLE="${RELEASE_TITLE:-Sky Weather}"
RELEASE_NOTES="${RELEASE_NOTES:-Automated release from local publish script.}"

cd "$ROOT_DIR"

if ! command -v gh >/dev/null 2>&1; then
    echo "gh CLI is required."
    exit 1
fi

if ! command -v npm >/dev/null 2>&1; then
    echo "npm is required."
    exit 1
fi

if ! command -v git >/dev/null 2>&1; then
    echo "git is required."
    exit 1
fi

if ! command -v java >/dev/null 2>&1 && [[ ! -d "$JAVA_HOME_DEFAULT" ]]; then
    echo "Java 21 not found. Install JDK or set JAVA_HOME."
    exit 1
fi

if ! gh auth status >/dev/null 2>&1; then
    echo "GitHub CLI is not authenticated. Run: gh auth login -h github.com"
    exit 1
fi

echo "Syncing Android project..."
npx cap sync android

echo "Building release APK..."
export JAVA_HOME="${JAVA_HOME:-$JAVA_HOME_DEFAULT}"
export GRADLE_USER_HOME="${GRADLE_USER_HOME:-$ROOT_DIR/.gradle-home}"
"$ANDROID_DIR/gradlew" -p "$ANDROID_DIR" assembleRelease

if [[ ! -f "$APK_PATH" ]]; then
    echo "APK not found at $APK_PATH"
    exit 1
fi

echo "Staging source changes..."
git add .

if ! git diff --cached --quiet; then
    git commit -m "$COMMIT_MESSAGE"
else
    echo "No source changes to commit."
fi

echo "Pushing source to GitHub..."
git push origin main

echo "Publishing APK to GitHub Releases..."
if gh release view "$RELEASE_TAG" -R "$REPO_SLUG" >/dev/null 2>&1; then
    gh release upload "$RELEASE_TAG" "$APK_PATH" -R "$REPO_SLUG" --clobber
    gh release edit "$RELEASE_TAG" -R "$REPO_SLUG" --title "$RELEASE_TITLE" --notes "$RELEASE_NOTES"
else
    gh release create "$RELEASE_TAG" "$APK_PATH" -R "$REPO_SLUG" -t "$RELEASE_TITLE" -n "$RELEASE_NOTES"
fi

echo "Done."
echo "Source: https://github.com/$REPO_SLUG"
echo "Release: https://github.com/$REPO_SLUG/releases/tag/$RELEASE_TAG"
