# Contributing

Thanks for helping with Scrunny.

## Setup

```sh
./scripts/create-signing-identity.sh
SKIP_INSTALL=1 ./build.sh
open build/Scrunny.app
```

You need Xcode or the Command Line Tools with the macOS 15 SDK or newer. `SKIP_INSTALL=1` leaves `/Applications` alone. Every build wipes `build/`, except the reusable objects in `build/incremental`, so quit the app first. Add `SCRUNNY_DEV=1` while iterating: it builds only this Mac's architecture and recompiles only what changed. Releases never use it.

There is no Xcode project and no package manager. `build.sh` compiles `Sources/*.swift` with `swiftc` for arm64 and x86_64.
Screen recording and the video editor are not in this repository: they live in a private engine that official releases link in. A build from this source is the community edition, with screenshots only; `Community/Engine.swift` holds the inert stand-ins.

## Checks

`./scripts/check.sh` typechecks the app and the demo build for macOS 13 and runs `Tools/RecordingCheck.swift`, the checks for the pure recording logic (zoom planner, pause map, time map, cursor and keystrokes). It needs no signing identity. Run it before opening a pull request: the Release workflow only runs it when a version is tagged.

## Demos

The animations in `.github/assets/features/` and `.github/assets/library.png` come from `scripts/render-demos.sh`. It builds a separate binary with `-D DEMO`, renders the real views offscreen with sample data in a temporary library and encodes them with `img2webp`. `build.sh` and `make-dmg.sh` leave the demo code out.

## Releasing

1. Bump `CFBundleShortVersionString` and `CFBundleVersion` in `Info.plist` and merge that to `main`.
2. Tag that commit `vX.Y.Z` and push the tag.
3. The Release workflow checks that the tag matches `Info.plist`, runs `scripts/check.sh`, builds the universal DMG with `scripts/make-dmg.sh` and opens a **draft** release with `Scrunny-X.Y.Z.dmg` and `Scrunny.dmg`.
4. Edit the notes and publish the draft. Installed copies only see a release once it is published.

If the release was built on a Mac and is already published when the tag arrives, the workflow skips the build and passes.

The workflow signs with the same **Scrunny Local** certificate as every earlier release, read from the `SIGNING_P12_BASE64` and `SIGNING_P12_PASSWORD` repository secrets. It stops if the imported certificate is a different one, because installed copies refuse an update signed by anything else.

## Before opening a PR

Run `./scripts/check.sh`. It covers the pure recording logic only, so also build, run the flow you touched and say in the PR what you checked and on which macOS version and chip.

Reports from macOS 13, macOS 14 and Intel Macs are welcome. None of them has been tested.

## Pull requests

- One change per PR. Open an issue first for anything large.
- Branch names: `feat/...`, `fix/...`, `refactor/...`, `chore/...`, `docs/...`.
- Commits follow [Conventional Commits](https://www.conventionalcommits.org): `fix(library): keep selection after move`.
- No third-party dependencies. The only network request is the update check in `Sources/Updates.swift`; do not add others.
- Code and commits in English. The interface is in Portuguese until localization lands.
- When behavior changes, update `README.md` and `README.pt-BR.md`.

## Security

Never open a public issue for a vulnerability. See [SECURITY.md](SECURITY.md).
