# MikeysModuleLab

Modular Android root toolkit: YouTube Graphics and Termux /tmp Bridge, with WebUI.
The `module/` directory is the installation payload; see [module/README.txt](module/README.txt).
Initial source imported from the v1.2.0 ZIP (SHA-256 `ef80203b611e495eef06475b6e4cbcd5b92349c7cf463c0e7d8c096f61316ec0`).

## Development

On Linux, install Python 3.9+, Git, Node.js and BusyBox. Stage intended module changes before building. Run `python3 scripts/check.py` for the same package checks used in CI, or `python3 scripts/build.py` to build only. Results are in `dist/`. GitHub Actions runs checks on pushes, PRs and manual dispatch, uploads the verified ZIP and SHA-256 only on success. The job name for branch protection is `Module checks and build`; configure it separately if desired. No automated release or privileged device operations.

CI uses simulated Android commands; physical root-manager installation, SELinux/mount propagation and WebUI integration require real-device acceptance. Build ZIP contains only tracked `module/` files; no CI scripts, tests or runtime state.

## Devtool

The repository includes `.devtool.toml`, with the native generic command runner and target `modulelab`. No Gradle or Android SDK is needed for these host-side checks. With Devtool installed, run `devtool -r . --target modulelab build` or `devtool -r . --target modulelab test`. The `package` action runs the complete ZIP checks; the `dist/` directory contains the module and SHA-256 sidecar. Local and hosted checks use the same script. CI status is not device acceptance.
