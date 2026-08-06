# strongswan-deb-build

Builds patched strongSwan `.deb` packages (`strongswan-libcharon`,
`libcharon-extra-plugins`) with FortiGate/FortiClient compatibility patches,
from the official Ubuntu/Debian source package (`apt-get source strongswan`).

## What this is for

FortiGate gateways expect proprietary FortiClient behavior over standard
IKEv2/EAP that stock strongSwan doesn't implement: specific vendor IDs, a
`FORTICLIENT_CONNECT` notify with identity data, a final AUTH payload keyed
from `SK_pi` instead of the EAP MSK, tolerance for a non-standard 5-byte
EAP-Success, and an externally-sourced EAP-GTC token (for email/app 2FA).
The patches in `patches/` add exactly that, as a small, reviewable diff
against upstream strongSwan — nothing else is modified.

This repo only builds the two patched strongSwan packages. It does **not**
include the NetworkManager integration (D-Bus service, GUI editor, install
script) — that lives in a separate repo, `fortivpn-nm` (private).

## Usage

```bash
./build.sh [output-dir]     # default output-dir: ./dist
```

Requires:
- Debian/Ubuntu with `deb-src` enabled in your apt sources. If it isn't:
  ```bash
  sudo sed -i 's/^Types: deb$/Types: deb deb-src/' /etc/apt/sources.list.d/*.sources
  sudo apt-get update
  ```
  (adjust the file/format if your system still uses the classic
  `/etc/apt/sources.list` with `deb-src` lines.)
- `sudo` access — the script installs packaging tools (`dpkg-dev`,
  `fakeroot`) and strongSwan's build dependencies if they're missing.

The script downloads the strongSwan source into a temp directory, applies
the 6 patches below in order, builds with
`fakeroot debian/rules binary-arch`, and copies the two packages you need
into `output-dir`.

Verified end-to-end on a clean install (from zero build tools and `deb-src`
disabled, to installed and running patched `strongswan-swanctl` with
`eap-gtc`/`eap-mschapv2` loaded):

- Ubuntu 26.04 LTS "Resolute Raccoon" (`VERSION_ID=26.04`, codename `resolute`)
- Kernel `7.0.0-14-generic`
- strongSwan source package `6.0.4-1ubuntu3.1`

## Patches (applied in this order)

| Patch | What it does |
|---|---|
| `eap_payload-fortigate.patch` | Tolerate a 5-byte `EAP-Success` (proprietary trailing byte signals "next method is GTC") instead of rejecting it as malformed. |
| `eap_authenticator-fortigate.patch` | Support multi-round EAP within one IKE_AUTH session (Identity → MSCHAPv2 → GTC), matching FortiClient's flow. |
| `eap_gtc-otp-v3.patch` | EAP-GTC token sourced from an external `otp_helper` program (configurable path/mode via `strongswan.conf`) instead of a static secret in `ipsec.secrets`. |
| `eap_authenticator-fortigate-pskauth.patch` | Final IKE_AUTH signed from the MSCHAPv2 MSK, not from GTC (GTC doesn't produce an MSK). |
| `ike_auth-fortigate-fct.patch` | Send the `FORTICLIENT_CONNECT` (0xF100) notify with FortiClient identity data (`fortigate_fct_file`) in the first IKE_AUTH message. |
| `ike_vendor-forticlient-vid.patch` | Send the FortiClient vendor IDs the gateway expects to recognize a "real" FortiClient. |

Config knobs these patches add (`charon { ... }` / `charon.plugins.eap-gtc { ... }`
in `strongswan.conf`): `fortigate_auth_key`, `fortigate_suppress_eap_only`,
`fortigate_send_forticlient_vid`, `fortigate_fct_file`, `otp_helper`,
`otp_mode` (see the FortiVPN client repo for the actual config that turns
these on).

## After building

```bash
sudo dpkg -i dist/strongswan-libcharon_*.deb dist/libcharon-extra-plugins_*.deb
sudo apt-mark hold strongswan-libcharon libcharon-extra-plugins
```

`apt-mark hold` matters — without it, the next `apt upgrade` silently
overwrites the patches with stock code.
