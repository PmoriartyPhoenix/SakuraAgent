import Foundation

/// A license type this app ships something under — the canonical license
/// body is stored once per type here, rather than once per dependency: a
/// dependency's own distinct copyright line is kept on
/// `ThirdPartyAcknowledgment` instead, so nothing about *which* copyright
/// holder said what is lost by sharing the boilerplate text.
nonisolated enum ThirdPartyLicenseKind: String, Equatable, Sendable {
    case mit = "MIT"
    case apache2 = "Apache-2.0"
    case bsd2Clause = "BSD-2-Clause"
    case ccBySA4 = "CC BY-SA 4.0"

    /// CC BY-SA 4.0's legal code is unusually long and is normally just
    /// linked to rather than embedded verbatim, even on professional
    /// acknowledgments screens — this links to the canonical text instead
    /// of reproducing it.
    var bodyText: String {
        switch self {
        case .mit: return Self.mitBody
        case .apache2: return Self.apache2Body
        case .bsd2Clause: return Self.bsd2ClauseBody
        case .ccBySA4: return Self.ccBySA4Body
        }
    }

    private static let mitBody = """
    Permission is hereby granted, free of charge, to any person obtaining a copy \
    of this software and associated documentation files (the "Software"), to \
    deal in the Software without restriction, including without limitation the \
    rights to use, copy, modify, merge, publish, distribute, sublicense, and/or \
    sell copies of the Software, and to permit persons to whom the Software is \
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in \
    all copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR \
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, \
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE \
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER \
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING \
    FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER \
    DEALINGS IN THE SOFTWARE.
    """

    private static let bsd2ClauseBody = """
    Redistribution and use in source and binary forms, with or without \
    modification, are permitted provided that the following conditions are met:

    1. Redistributions of source code must retain the above copyright notice, \
    this list of conditions and the following disclaimer.
    2. Redistributions in binary form must reproduce the above copyright \
    notice, this list of conditions and the following disclaimer in the \
    documentation and/or other materials provided with the distribution.

    THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" \
    AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE \
    IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE \
    ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE \
    LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR \
    CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF \
    SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS \
    INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN \
    CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) \
    ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE \
    POSSIBILITY OF SUCH DAMAGE.
    """

    private static let ccBySA4Body = """
    Licensed under the Creative Commons Attribution-ShareAlike 4.0 International \
    License (CC BY-SA 4.0). You are free to share and adapt this data, including \
    commercially, as long as you give appropriate credit and distribute any \
    derivative work under the same license. Full legal text: \
    https://creativecommons.org/licenses/by-sa/4.0/legalcode
    """

    private static let apache2Body = """
                                     Apache License
                               Version 2.0, January 2004
                            http://www.apache.org/licenses/

       TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION

       1. Definitions.

          "License" shall mean the terms and conditions for use, reproduction,
          and distribution as defined by Sections 1 through 9 of this document.

          "Licensor" shall mean the copyright owner or entity authorized by
          the copyright owner that is granting the License.

          "Legal Entity" shall mean the union of the acting entity and all
          other entities that control, are controlled by, or are under common
          control with that entity. For the purposes of this definition,
          "control" means (i) the power, direct or indirect, to cause the
          direction or management of such entity, whether by contract or
          otherwise, or (ii) ownership of fifty percent (50%) or more of the
          outstanding shares, or (iii) beneficial ownership of such entity.

          "You" (or "Your") shall mean an individual or Legal Entity
          exercising permissions granted by this License.

          "Source" form shall mean the preferred form for making modifications,
          including but not limited to software source code, documentation
          source, and configuration files.

          "Object" form shall mean any form resulting from mechanical
          transformation or translation of a Source form, including but
          not limited to compiled object code, generated documentation,
          and conversions to other media types.

          "Work" shall mean the work of authorship, whether in Source or
          Object form, made available under the License, as indicated by a
          copyright notice that is included in or attached to the work
          (an example is provided in the Appendix below).

          "Derivative Works" shall mean any work, whether in Source or Object
          form, that is based on (or derived from) the Work and for which the
          editorial revisions, annotations, elaborations, or other modifications
          represent, as a whole, an original work of authorship. For the purposes
          of this License, Derivative Works shall not include works that remain
          separable from, or merely link (or bind by name) to the interfaces of,
          the Work and Derivative Works thereof.

          "Contribution" shall mean any work of authorship, including
          the original version of the Work and any modifications or additions
          to that Work or Derivative Works thereof, that is intentionally
          submitted to Licensor for inclusion in the Work by the copyright owner
          or by an individual or Legal Entity authorized to submit on behalf of
          the copyright owner. For the purposes of this definition, "submitted"
          means any form of electronic, verbal, or written communication sent
          to the Licensor or its representatives, including but not limited to
          communication on electronic mailing lists, source code control systems,
          and issue tracking systems that are managed by, or on behalf of, the
          Licensor for the purpose of discussing and improving the Work, but
          excluding communication that is conspicuously marked or otherwise
          designated in writing by the copyright owner as "Not a Contribution."

          "Contributor" shall mean Licensor and any individual or Legal Entity
          on behalf of whom a Contribution has been received by Licensor and
          subsequently incorporated within the Work.

       2. Grant of Copyright License. Subject to the terms and conditions of
          this License, each Contributor hereby grants to You a perpetual,
          worldwide, non-exclusive, no-charge, royalty-free, irrevocable
          copyright license to reproduce, prepare Derivative Works of,
          publicly display, publicly perform, sublicense, and distribute the
          Work and such Derivative Works in Source or Object form.

       3. Grant of Patent License. Subject to the terms and conditions of
          this License, each Contributor hereby grants to You a perpetual,
          worldwide, non-exclusive, no-charge, royalty-free, irrevocable
          (except as stated in this section) patent license to make, have made,
          use, offer to sell, sell, import, and otherwise transfer the Work,
          where such license applies only to those patent claims licensable
          by such Contributor that are necessarily infringed by their
          Contribution(s) alone or by combination of their Contribution(s)
          with the Work to which such Contribution(s) was submitted. If You
          institute patent litigation against any entity (including a
          cross-claim or counterclaim in a lawsuit) alleging that the Work
          or a Contribution incorporated within the Work constitutes direct
          or contributory patent infringement, then any patent licenses
          granted to You under this License for that Work shall terminate
          as of the date such litigation is filed.

       4. Redistribution. You may reproduce and distribute copies of the
          Work or Derivative Works thereof in any medium, with or without
          modifications, and in Source or Object form, provided that You
          meet the following conditions: (a) You must give any other
          recipients of the Work or Derivative Works a copy of this License;
          (b) You must cause any modified files to carry prominent notices
          stating that You changed the files; (c) You must retain, in the
          Source form of any Derivative Works that You distribute, all
          copyright, patent, trademark, and attribution notices from the
          Source form of the Work; and (d) if the Work includes a "NOTICE"
          text file, any Derivative Works that You distribute must include a
          readable copy of the attribution notices contained within such
          NOTICE file.

       5. Submission of Contributions. Unless You explicitly state otherwise,
          any Contribution intentionally submitted for inclusion in the Work
          by You to the Licensor shall be under the terms and conditions of
          this License, without any additional terms or conditions.

       6. Trademarks. This License does not grant permission to use the trade
          names, trademarks, service marks, or product names of the Licensor.

       7. Disclaimer of Warranty. The Work is provided on an "AS IS" BASIS,
          WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or
          implied, including, without limitation, any warranties or conditions
          of TITLE, NON-INFRINGEMENT, MERCHANTABILITY, or FITNESS FOR A
          PARTICULAR PURPOSE.

       8. Limitation of Liability. In no event shall any Contributor be liable
          to You for damages, including any direct, indirect, special,
          incidental, or consequential damages arising as a result of this
          License or out of the use or inability to use the Work.

       9. Accepting Warranty or Additional Liability. You may choose to offer,
          and charge a fee for, warranty, support, or other liability
          obligations consistent with this License.

       END OF TERMS AND CONDITIONS
    """
}

/// One dependency or dataset this app ships, shown in Settings → About.
nonisolated struct ThirdPartyAcknowledgment: Identifiable, Equatable, Sendable {
    var id: String { name }
    var name: String
    var copyrightLine: String
    var license: ThirdPartyLicenseKind
    /// What it's used for — the "usage list" half of this screen.
    var usedFor: String

    static let all: [ThirdPartyAcknowledgment] = [
        ThirdPartyAcknowledgment(name: "ManifoldKit", copyrightLine: "Copyright (c) 2026 Rory Ford", license: .mit, usedFor: "Chat runtime, session history, and the message transcript UI."),
        ThirdPartyAcknowledgment(name: "SwiftMath", copyrightLine: "Copyright (c) 2023 Computer Inspirations", license: .mit, usedFor: "Typesets the Equation Pad's LaTeX preview."),
        ThirdPartyAcknowledgment(name: "KeyboardShortcuts", copyrightLine: "Copyright (c) Sindre Sorhus", license: .mit, usedFor: "The floating checklist's global keyboard shortcut."),
        ThirdPartyAcknowledgment(name: "KeychainAccess", copyrightLine: "Copyright (c) 2014 kishikawa katsumi", license: .mit, usedFor: "Secure local credential storage."),
        ThirdPartyAcknowledgment(name: "NetworkImage", copyrightLine: "Copyright (c) 2020 Guille Gonzalez", license: .mit, usedFor: "Loading images referenced in chat/search results."),
        ThirdPartyAcknowledgment(name: "swift-markdown-ui", copyrightLine: "Copyright (c) 2020 Guillermo Gonzalez", license: .mit, usedFor: "Rendering Markdown-formatted chat replies."),
        ThirdPartyAcknowledgment(name: "SwiftTerm", copyrightLine: "Copyright (c) 2019–2026 Miguel de Icaza; Copyright (c) 2017–2019 The xterm.js authors", license: .mit, usedFor: "Terminal-style console output for install/update steps."),
        ThirdPartyAcknowledgment(name: "EventSource", copyrightLine: "Copyright 2025 Mattt", license: .mit, usedFor: "Streaming model responses over Server-Sent Events."),
        ThirdPartyAcknowledgment(name: "swift-cmark", copyrightLine: "Copyright (c) 2014, John MacFarlane", license: .bsd2Clause, usedFor: "Markdown parsing (used by swift-markdown-ui)."),
        ThirdPartyAcknowledgment(name: "swift-argument-parser", copyrightLine: "The Swift Argument Parser Project", license: .apache2, usedFor: "Command-line argument parsing for helper tooling."),
        ThirdPartyAcknowledgment(name: "swift-asn1", copyrightLine: "The SwiftASN1 Project", license: .apache2, usedFor: "ASN.1 encoding used by swift-crypto."),
        ThirdPartyAcknowledgment(name: "swift-collections", copyrightLine: "The Swift Collections Project", license: .apache2, usedFor: "Additional data structures used across the app."),
        ThirdPartyAcknowledgment(name: "swift-crypto", copyrightLine: "The SwiftCrypto Project", license: .apache2, usedFor: "Cryptographic primitives."),
        ThirdPartyAcknowledgment(name: "swift-huggingface", copyrightLine: "The Swift Hugging Face Project", license: .apache2, usedFor: "Model catalog/metadata lookups."),
        ThirdPartyAcknowledgment(name: "swift-jinja", copyrightLine: "The Swift Jinja Project", license: .apache2, usedFor: "Chat prompt templating."),
        ThirdPartyAcknowledgment(name: "swift-markdown", copyrightLine: "The Swift Markdown Project", license: .apache2, usedFor: "Markdown parsing used when importing a website plan."),
        ThirdPartyAcknowledgment(name: "JMdict / JMnedict / KANJIDIC2", copyrightLine: "Electronic Dictionary Research and Development Group (EDRDG), Monash University", license: .ccBySA4, usedFor: "Japanese–English dictionary, place/personal names, and per-kanji readings and meanings."),
    ]
}
