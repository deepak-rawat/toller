# Toller

*Always by your side*

A macOS menu bar app for polishing English drafts. Review and refine each suggestion before replacing your text.

## Build and run

Requires macOS 13.3+, Swift 5.9+, and the macOS SDK. Run from the repository root:

```sh
./build.sh
open .build/Toller.app
```

## Choose a model

**Local (default):** On first launch, accept the Qwen2.5-1.5B download (1.12 GB) or skip it. In **Settings > Provider**, change the HTTPS `.gguf` URL, download later, or choose an existing model. Drafts stay on your Mac.

**Remote:** Configure an OpenAI-compatible endpoint, model, and API key in **Settings > Provider**. Edits send your text and prompt to that provider.

## Polish a draft

1. Right-click Toller in the menu bar and choose **Settings > General > Accessibility > Request permission**. Approve Toller in System Settings.
2. Focus a draft and press **Control-Option-R**.
3. Click **Polish**, review the suggestion, then choose **Replace** or **Copy**.

For unsupported or rich-text fields, paste the draft into Toller and copy the result back.

## Release

Push a tag matching the version in [Info.plist](Resources/Info.plist), e.g. `toller-v0.1.0`. GitHub Actions creates a draft release with an Apple Silicon DMG and SHA-256 checksum. Review and publish manually.
