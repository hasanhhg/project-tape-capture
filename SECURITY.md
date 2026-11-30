# Security

## Reporting a problem

Please do not open a public issue for a security problem. Use **Report a vulnerability** on
the repository's [Security tab](https://github.com/hasanhhg/project-vhs-to-digital/security) instead. Only the maintainers can read it.
Fixes go into the `main` branch, which is the only supported version.

## Good to know before you use it

- **usbipd-win (route C)** offers every bound USB device on TCP port 3240 to your whole
  network, without a password. Run `usbipd unbind --busid <BUSID>` when you are done, and
  do not bind devices on public Wi-Fi.
- **The Windows virtual machine** has no password login. Its user logs in only with the SSH
  key that `build-tapevm.ps1` creates (`~\.ssh\tapevm_ed25519`, no passphrase) and has
  passwordless `sudo`. It sits behind Hyper-V's private Default Switch. Do not expose it to
  other networks.
- **The recorder** runs as a normal user. Only `install.sh` uses `sudo`, to install packages
  and to give your user access to the video and sound devices.
- **Downloads** in `build-tapevm.ps1` come only from `cloud-images.ubuntu.com` and are
  checked against Ubuntu's SHA256 list before use.
