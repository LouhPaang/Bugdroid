# Trademarks and project identity

This file states how bugdroid distances itself from Google LLC and other
trademark holders. It is part of the repository's legal hygiene, alongside
NOTICE.md and LICENSE.md.

## No affiliation

bugdroid is an independent, unofficial fan-made tool. It is **not** affiliated
with, sponsored by, endorsed by, or otherwise connected to Google LLC, the
Open Handset Alliance, or the Android Open Source Project (AOSP).

Do not describe the project, its releases, or its repository as "official",
"by Google", "an AOSP project", or "approved by Google". Repository
descriptions, topics, release notes, package metadata and social posts should
say "unofficial" where the relationship might otherwise be ambiguous.

## Names and marks we do not use

* "Android" is used only as a descriptive term in prose (e.g. "Android
  mascot", "Android terminal"), with the attribution line required by Google:
  `Android is a trademark of Google LLC.` The first or most prominent
  instance in a given piece of text carries `™`.
* The Android **wordmark**, its custom typeface, and the Android **logo**
  (with or without the robot) are not used. Google's brand guidelines require
  a written agreement for those.
* No Google, AOSP, OHA, Google Play, or device-vendor logos, icons, badges or
  screenshots appear in the repository, the README art, or release assets.
* The project name `bugdroid` is a descriptive nickname for the mascot, used
  here as the name of this independent tool only. It is not offered as a
  trademark for the mascot itself.

## The robot artwork

The green Android robot is **CC BY 3.0**, not merely "fair use". Google's
brand guidelines expressly allow it to be reproduced and modified with this
attribution:

> The Android robot is reproduced or modified from work created and shared by
> Google and used according to terms described in the Creative Commons 3.0
> Attribution License.

`src/mask.rle` (and the copy embedded in `./bugdroid`) is a run-length
encoding derived from that artwork. It inherits CC BY 3.0 and the attribution
above. The project's AGPL-3.0 does not cover that artwork, and neither the
mask nor any derivative may be used to file a trademark application or to
claim trademark rights — Google retains all trademark rights to the Android
robot.

The original bitmap is not distributed; see `.gitignore` and `NOTICE`.

## Naming rules for forks and derivatives

If you fork or rename this project:

1. Pick your own name and your own icon. Do not use "Android", "Google",
   "AOSP", or confusingly similar names as part of the product/project name
   (use "for Android" or "with Android" instead, with `™` on first use).
2. Keep `NOTICE` and `TRADEMARKS.md`, or reproduce the attribution lines in
   your own legal file.
3. Do not imply Google's endorsement, compatibility certification, or
   partnership.

## Contributing

Contributions must not add Google/AOSP/vendor code, binaries, firmware,
logos, wordmarks, or proprietary assets. Code you submit is licensed under
the repository's AGPL-3.0; do not submit material you do not have the
right to license. If a contribution changes the mascot data, the CC BY 3.0
attribution in `NOTICE` must be preserved.

## Disclaimer

This file is a good-faith summary, not legal advice. Trademark and brand
policies can change; check Google's current Android brand guidelines and
Partner Marketing Hub before commercial use, and consult a lawyer if in
doubt.
