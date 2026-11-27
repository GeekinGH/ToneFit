# ToneFit

> Automatically detect and generate spec-matched silent tones for iOS call recording, replacing AirBeep's fixed-tone files.

**Current stage: spike (v0.4)** — verifying that iOS can encode Opus/AAC silent tones entirely on-device with system APIs. No tone replacement is performed in this build; it only runs diagnostics and displays results.

## Privacy

This repository contains no personal data, device identifiers, device models, or local file paths. Diagnostic output is device-agnostic.

## License & attribution

This project is a derivative of [AirBeep](https://github.com/LinkPass888/AirBeep) by LinkPass888, released under the **GNU General Public License v3.0**. The original `LICENSE` file is preserved in this repository. See the [AirBeep README](https://github.com/LinkPass888/AirBeep) for its original credits (including Placard and AirCard contributors).

Modifications in ToneFit: dynamic tone generation to replace fixed bundled silence files.
