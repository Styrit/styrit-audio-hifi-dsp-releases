# Linux setup

Needs an x64 computer with Ubuntu Desktop 24.04 or newer and PipeWire. Tested on Ubuntu 26.10 only.
Locking a DAC for the app needs WirePlumber 0.5 or newer.

## Install, update or remove

1. Run in a terminal as your normal user:

   ```bash
   curl -fsSL https://raw.githubusercontent.com/Styrit/styrit-audio-hifi-dsp-releases/main/styrit-audio.sh | bash
   ```

2. Run the same command again to update, reinstall or uninstall.

- The script asks for your password to install the `.deb` package.
- While no stable Linux release exists, it installs the newest pre-release.
- Options go after `bash -s --`, for example `... | bash -s -- update --prerelease`; `--help` lists them.

## Install manually

1. Download the `.deb` from [GitHub Releases](https://github.com/Styrit/styrit-audio-hifi-dsp-releases/releases).
2. Run `sudo apt install ./Styrit-Audio-HiFi-DSP_X.Y.Z_amd64.deb`.

The `.deb` does not update itself. The AppImage does, but needs a system as new as its build computer.

## Sound profile

If the app reports too few output channels, choose a profile with more channels for the
DAC in the sound settings, for example 7.1 or Pro Audio.

## Remove manually

1. Unlock every DAC in the app's System settings. A locked DAC otherwise stays hidden from the desktop.
2. Close the app and run `sudo apt remove styrit-audio-hi-fi-dsp`.
3. Log out and in again to remove the virtual output.

Settings, presets and measurements stay in `~/.local/share/com.styrit.hifidsp`.
