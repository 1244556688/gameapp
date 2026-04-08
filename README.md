# Sky Weather APK Workflow

This project packages the web app in `www/` into an Android APK with Capacitor.

## One-command publish

```bash
npm run publish:github -- "your commit message"
```

This does all of the following:

- Syncs web assets into Android
- Builds the Android release APK
- Commits source changes
- Pushes source to GitHub
- Uploads the latest APK to the GitHub Release tag `latest`

## Requirements

- `gh auth login -h github.com`
- Java 21 available at `/usr/lib/jvm/java-21-openjdk-amd64` or `JAVA_HOME`
- Android SDK already installed for this machine

## APK output

```bash
android/app/build/outputs/apk/release/app-release.apk
```
