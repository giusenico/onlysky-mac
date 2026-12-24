# Third-party notices

What OnlySky uses that was made by others, under which licence, and what each asks for. Checked in December 2026 against the licence files in the
dependency's source and against the public model cards. This is a summary, not legal advice: the licences themselves are what counts.

## In the source of this repository

Nothing by others is copied here. The app icon is drawn by the project's own code.

## Libraries, downloaded when you build

| Library | Version | Licence | What it asks for |
|---|---|---|---|
| [FluidAudio](https://github.com/FluidInference/FluidAudio) | 0.18.7 (exact) | Apache-2.0 | If you distribute the app: include the licence, keep its notices, say what you changed |

FluidAudio itself contains or downloads the following (its `ThirdPartyLicenses/` folder has the full texts):

| Part | Licence | In a built app? |
|---|---|---|
| NemoTextProcessing 0.3.4 (ready-made binary framework, from `text-processing-rs`) | Apache-2.0; its Rust libraries are MIT or Apache-2.0 | Yes, linked |
| fastcluster | BSD 2-Clause. Copyright 2011 Daniel Müllner; changes from 1.1.24 on, Google Inc. | Yes, compiled in |
| VBx clustering | Apache-2.0 | Yes, compiled in |
| Kokoro code and conversion work (`mattmireles/kokoro-coreml`) | Apache-2.0, with a NOTICE to keep | Code only; OnlySky does not download the Kokoro model |
| Japanese, Spanish and French pronunciation data | Apache-2.0, BSD 3-Clause (UniDic), MIT | Code only |
| **LuxTTS English pronunciation data** (`FluidAudio_LuxTtsG2pResources.bundle`) | **Generated from eSpeak NG (GPL-3.0-or-later) and FrequencyWords (CC-BY-SA-4.0)** | **No: OnlySky does not use that voice, and `make-app.sh` leaves the file out** |

A built `OnlySky.app` carries the texts of these licences in `Contents/Resources/Licenses/`. `scripts/package.sh` stops if the LuxTTS data is inside, and GitHub's Mac
opens every packaged app once to see that it starts without it.

## Models, downloaded by you from inside the app

They come from Hugging Face, only when you click, and are not part of this repository or of the app.

| Model | Licence on the model card | Notes |
|---|---|---|
| [Parakeet TDT 0.6B v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3), by NVIDIA. Core ML version: [FluidInference/parakeet-tdt-0.6b-v3-coreml](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml) | CC-BY-4.0 | Commercial use allowed. **Attribution required** if you pass it on. The Core ML card's metadata says CC-BY-4.0 while its text says Apache 2.0: treat it as CC-BY-4.0, the original's licence |
| [Silero VAD](https://github.com/snakers4/silero-vad). Core ML version: [FluidInference/silero-vad-coreml](https://huggingface.co/FluidInference/silero-vad-coreml) | MIT | Keep the copyright notice if you pass it on |
| CAM++ speaker recognition, from 3D-Speaker / FunASR. Core ML version: [FluidInference/campplus-coreml](https://huggingface.co/FluidInference/campplus-coreml) | "Upstream licence applies". The upstream copy on Hugging Face ([funasr/campplus](https://huggingface.co/funasr/campplus)) says Apache-2.0 | The page of the exact original on ModelScope could not be read, so this one is **not fully confirmed**. Optional: only for «La tua voce» |

Attribution: speech recognition uses *Parakeet TDT 0.6B v3* by NVIDIA, licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), converted to Core ML by
FluidInference.

## Services and system parts

- **Anthropic's API** is used with your own key, under Anthropic's terms. "Claude" and the model names are Anthropic's.
- **Claude Code**, if installed, is started as it is, with your own sign-in. It is not included.
- **Apple's frameworks**, system voices, on-device recogniser and SF Symbols come with macOS, under Apple's terms. SF Symbols may be used only in software for
  Apple platforms, and not in logos.

## What this means for OnlySky's own licence

OnlySky's source is under the [MIT licence](LICENSE). Checked one by one, every part above is compatible with it:

- the source of this repository contains no code by others: FluidAudio is fetched by Swift Package Manager when you build;
- Apache-2.0, BSD and MIT libraries may be used in an MIT program. They keep their own licences, and ask for their texts and notices in what you distribute;
- the models are downloaded by each user and are not redistributed here. Parakeet's CC-BY-4.0 asks for the attribution given above.
- the ready-made app contains the libraries marked "Yes" above, with their licence texts, and neither the LuxTTS data nor any model.
