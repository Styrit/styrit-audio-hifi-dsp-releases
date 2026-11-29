# Windows setup for the optional Styrit test driver

The driver supports Windows 10/11 x64 and is test signed, not Microsoft certified.
The complete app setup contains the approved driver. Without a saved component choice,
setup preselects **App + Styrit Virtual Audio Driver** on prepared Windows.
**App only** is for testing, needs no Windows preparation and has no bit-perfect playback.

## Prepare Windows for the driver

1. Make your BitLocker recovery key accessible before changing firmware or boot settings. See [Microsoft recovery guidance](https://learn.microsoft.com/en-us/windows/security/operating-system-security/data-protection/bitlocker/bitlocker-key-management-faq). On managed computers, contact your administrator.
2. Disable Secure Boot in firmware if supported; follow the computer manufacturer's instructions.
3. Open Command Prompt as administrator and run:

   ```cmd
   bcdedit /set testsigning on
   ```

4. Restart Windows yourself. The command does not enable test signing in the already running session. See [Microsoft test-signing instructions](https://learn.microsoft.com/en-us/windows-hardware/drivers/install/the-testsigning-boot-configuration-option).
5. Close the app, run the complete Styrit setup and choose **App with Styrit driver**.

Setup checks the active test-signing, Secure Boot and memory-integrity state. Unknown
or unsupported results block driver installation; **App only** remains available.
Neither setup nor the app changes boot/security settings or restarts Windows.

Do not disable memory integrity (HVCI) as a general preparation step. Use the driver
with HVCI only when the included package has been explicitly tested for it.
Other Windows or organization policies may still prevent driver loading.

## Install or repair

1. Run the complete app setup; select **App with Styrit driver**. The driver is machine-wide and requires administrator permission; the app is installed for your user.
2. Compare the displayed certificate SHA-256 fingerprint with the driver identity in the release notes before consenting. Only the fixed public certificate enters Local Machine Root and Trusted Publishers. A changed certificate requires new consent.
3. Approve UAC only if you intended this installation. Declining certificate trust or cancelling UAC leaves the selected driver step incomplete.
4. If Windows requests a restart, restart it yourself before using the Styrit source.

To add or repair the driver later, run the complete setup again. The app itself has
no installation or repair action. Other player processes are not forcibly closed.

## Updates and removal

- Setup remembers your component choice. Updates reuse compatible installed drivers. Missing saved choice, including upgrades from 0.1.0, defaults to app-only.
- If Windows preparation no longer permits the driver, the app can update while driver work is deferred. Prepare Windows and rerun complete setup to finish.
- App-only can use other audio sources and an already compatible Styrit driver.
- App uninstall retains the machine-wide driver and certificate. Use **Styrit Virtual Audio Driver** to remove the driver separately.
- Certificate removal and reverting Windows boot settings are separate administrator decisions.
