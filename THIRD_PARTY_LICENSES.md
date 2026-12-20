# Third-Party Notices

SakuraAgent is licensed under the Apache License 2.0 (see `LICENSE`). It uses
the following Swift packages, each under its own license. Versions are those
pinned in `Package.resolved`; full license texts ship in each upstream repository.

| Package | Version | License | Source |
|---|---|---|---|
| EventSource | 1.5.1 | MIT | https://github.com/mattt/EventSource |
| ForceGraph | 0.3.0 | MIT | https://github.com/ianleon/ForceGraph |
| google-api-objectivec-client-for-rest | 5.5.0 | Apache-2.0 | https://github.com/google/google-api-objectivec-client-for-rest |
| gtm-session-fetcher | 5.3.1 | Apache-2.0 | https://github.com/google/gtm-session-fetcher |
| KeyboardShortcuts | 3.1.0 | MIT | https://github.com/sindresorhus/KeyboardShortcuts |
| KeychainAccess | 4.2.2 | MIT | https://github.com/kishikawakatsumi/KeychainAccess |
| ManifoldKit | 0.79.0 | MIT | https://github.com/ManifoldKit/ManifoldKit |
| NetworkImage | 6.0.1 | MIT | https://github.com/gonzalezreal/NetworkImage |
| swift-argument-parser | 1.8.2 | Apache-2.0 | https://github.com/apple/swift-argument-parser |
| swift-asn1 | 1.7.3 | Apache-2.0 | https://github.com/apple/swift-asn1 |
| swift-cmark (cmark-gfm) | 0.9.0 | BSD-2-Clause / MIT (see upstream `COPYING`) | https://github.com/swiftlang/swift-cmark |
| swift-collections | 1.7.1 | Apache-2.0 | https://github.com/apple/swift-collections |
| swift-crypto | 4.5.2 | Apache-2.0 | https://github.com/apple/swift-crypto |
| swift-huggingface | 0.10.1 | Apache-2.0 | https://github.com/huggingface/swift-huggingface |
| swift-jinja | 2.5.1 | Apache-2.0 | https://github.com/huggingface/swift-jinja |
| swift-markdown | 0.9.0 | Apache-2.0 | https://github.com/apple/swift-markdown |
| swift-markdown-ui | 2.4.1 | MIT | https://github.com/gonzalezreal/swift-markdown-ui |
| SwiftMath | 1.7.3 | MIT | https://github.com/mgriebling/SwiftMath |
| SwiftTerm | 1.20.0 | MIT | https://github.com/migueldeicaza/SwiftTerm |

The Apache-2.0 packages are redistributed unmodified under the terms of that
license; any upstream `NOTICE` files apply to them.

## Components downloaded at runtime (not part of this repository)

The music-scanning feature (version 2.0) downloads Audiveris the first time you
use it, after showing you its license and asking you to confirm. Audiveris is
**not** included in this repository or in the app download, is not linked into
SakuraAgent, and runs as a separate program that exchanges files with it. It is
stored under `~/Library/Application Support/SakuraAgent/MusicReader/` and can be
removed from Settings. Check the project for the license that applies to the
version you receive.

| Component | License | Source |
|---|---|---|
| Audiveris (optical music recognition) | AGPL-3.0 | https://github.com/Audiveris/audiveris |
| Libraries Audiveris depends on (for example Tesseract-based text recognition) | Various, see each project | listed by the Audiveris release |

## Runtimes: your system copy or an optional copy the app installs

Node.js and Python are not shipped in this repository or the app download. For
each, you choose the first time it is needed: use the copy on your Mac (for
example from Homebrew), point the app to a location, or let SakuraAgent
download its own copy into `~/Library/Application Support/SakuraAgent/Runtimes/`.
Audiveris needs no separate Java: its own download includes a Java runtime.

| Component | License | Source |
|---|---|---|
| Node.js | MIT | https://nodejs.org |
| Python | PSF License | https://www.python.org |
| OpenJDK (Azul Zulu build, bundled inside the Audiveris download) | GPL-2.0 with Classpath Exception | https://openjdk.org, https://www.azul.com/downloads/ |

SakuraAgent itself stays under the Apache License 2.0. The AGPL-3.0 terms of
Audiveris apply to Audiveris, which is obtained directly from its official
source; SakuraAgent does not copy, modify, or redistribute it.

## Fonts and scores bundled with the app

| Item | License | Source |
|---|---|---|
| Bravura music font, `Bravura.otf` (copyright Steinberg Media Technologies GmbH; license text in `SakuraAgent/Resources/Music/Fonts/Bravura-OFL.txt`) | SIL Open Font License 1.1 | https://github.com/steinbergmedia/bravura |
| Für Elise (Beethoven, WoO 59), `Fur-Elise-WoO59.mid` | Public domain (placed in the public domain by the typesetter, Stelios Samelis; from Breitkopf & Härtel, 1888) | https://www.mutopiaproject.org/ftp/BeethovenLv/WoO59/fur_Elise_WoO59/ (Mutopia-2015/08/18-931) |
| Ode to Joy (Beethoven), piano and B♭ clarinet, `Ode-to-Joy-*.musicxml` | Melody public domain (1824); the MusicXML encodings were written for SakuraAgent | `Resources/Music/Samples/SOURCES.md` |

Each bundled score's source and license is also listed in `SakuraAgent/Resources/Music/Samples/SOURCES.md`.
