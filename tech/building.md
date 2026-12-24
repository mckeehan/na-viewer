# Building and testing

```bash
./scripts/build-app.sh          # builds dist/NA Viewer.app
./scripts/build-jira-to-na.sh   # builds dist/jira-to-na
swift test
```

It is a Swift package with no dependencies, for macOS 14 and Swift 5.9 or later. `dist/` isn't in git.

## Signing

The app is signed with your Apple Development certificate if you have one, so that macOS remembers permissions such as calendar access between builds. Without one it is signed ad hoc, and macOS asks again after each build. `SIGN_IDENTITY` picks another certificate; `SIGN_IDENTITY=-` signs without one.

## Replacing a running copy

`build-app.sh` deletes and rebuilds `dist/NA Viewer.app`, so quit the app first if you run it from there. `build-jira-to-na.sh` replaces the file instead of overwriting it, because macOS stops a signed program whose file was changed in place.

## Screenshots

Those in `docs/images` show the files from `scripts/make-samples.sh`, with "Compare train times" started, and invented events and log entries. Keep real ones out of them.
