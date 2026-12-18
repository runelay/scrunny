# Licensing

Scrunny Pro is a one-time payment: a lifetime license that includes every v1 update. Screenshots stay free.
Pro unlocks screen recording and the video editor (auto-zoom, smooth cursor, backgrounds, webcam, GIF/MP4 export).

The recording engine is closed source and only ships in official releases. Builds from this repository have no recording, with or without a key.

## How it works

A license key is checked offline, with no server involved. The app embeds only an Ed25519 public key
(`LicenseKey.publicKey` in `Sources/License.swift`) and verifies the key's signature on activation and on every launch.
Keys are issued by the private `payments` worker (`pay.runelay.com/scrunny/buy`) after purchase; this repository can verify keys but cannot create them.

The price is R$ 49,90 in Brazil and US$ 12 everywhere else. The upgrade window picks the currency from the Mac's region,
lets the buyer switch, and opens the checkout with `?currency=brl` or `?currency=usd`.

The key is stored in the login Keychain. Code gates with `License.shared.isPro`, or `License.shared.requirePro()`,
which opens the upgrade window when needed.

## Activating

After buying, the success page has an **Activate Scrunny Pro** button that opens `scrunny://activate?key=<key>`
and activates in one click. The key is also shown on that page: paste it in Settings → License, or in the upgrade window.

## Testing Pro without a key

Build with `SCRUNNY_DEBUG=1 ./build.sh`, then run the binary with `SCRUNNY_PRO=1`:

```bash
SCRUNNY_PRO=1 build/Scrunny.app/Contents/MacOS/Scrunny
```

The override only exists in builds compiled with `-D DEBUG`; release builds ignore the variable.
