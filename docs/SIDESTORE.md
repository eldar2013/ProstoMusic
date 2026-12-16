# SideStore installation

The GitHub Actions workflow builds an **unsigned IPA** for physical iOS devices and uploads it as the `ProstoMusic-unsigned-IPA` artifact.

## Download the IPA

1. Open the repository's Actions tab.
2. Open the latest successful **iOS Build** run.
3. Download the `ProstoMusic-unsigned-IPA` artifact.
4. Extract the ZIP archive to get `ProstoMusic-unsigned.ipa`.

## Install with SideStore

1. Make sure SideStore is already installed and working on the iPhone.
2. Open SideStore and use the + button to import the IPA from the Files app.
3. Let SideStore sign and install the app with your Apple Account.

A free Apple Account has SideStore's normal signing limits, including a 7-day app signing period and a limit on simultaneously installed apps. Refresh apps in SideStore before they expire.

## Important

- This artifact is an unsigned device IPA. SideStore is expected to apply the signing before installation.
- The simulator build is a separate CI check and cannot be installed on a physical iPhone.
- This is a development build. It currently contains demo catalog entries and does not include licensed streaming audio.
- Never put Apple Account passwords, app-specific passwords, certificates, or private keys in the repository or GitHub workflow files.
