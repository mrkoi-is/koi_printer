# koi_printer_editor

![CI](https://github.com/mrkoi-is/koi_printer/actions/workflows/ci.yml/badge.svg)
![Coverage](https://img.shields.io/badge/coverage-90.27%25-brightgreen.svg)

The UI editor component for the `koi_printer` ecosystem, providing a canvas, inspector, and state management for designing print templates.

The current release is `0.2.0`, targeting Flutter `3.47.2` / Dart `3.13.2`
and managed by the Pub Workspace at the repository root.

## Migration from 0.1.x to 0.2.0

Update all four Koi Printer ecosystem packages to `0.2.0`, then run
`flutter pub get` once from the workspace root. Existing editor documents,
schemas, and remote-proofing APIs remain compatible with 0.1.x.
