# Toller

*Always by your side*

A macOS menu bar app for polishing English drafts. Polish and replace with a shortcut, or review and refine suggestions from the menu bar.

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
2. Focus a draft and press **Control-Option-R**. Toller automatically polishes the text, replaces it in the original field, and returns focus to your editor.

To review before replacing, click Toller in the menu bar instead, then click **Polish**, review the suggestion, and choose **Replace** or **Copy**.

If polishing fails or the original field changes while polishing, Toller leaves the original text untouched and shows a message. Close the popover or click **Cancel** while polishing to cancel automatic replacement.

For unsupported or rich-text fields, paste the draft into Toller and copy the result back.

## Release

Push a tag matching the version in [Info.plist](Resources/Info.plist), e.g. `toller-v0.1.0`. GitHub Actions creates a draft release with an Apple Silicon DMG and SHA-256 checksum. Review and publish manually.
