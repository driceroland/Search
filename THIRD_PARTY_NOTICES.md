# Third-party notices

Search is MIT licensed (see [LICENSE](LICENSE)). Parts of the optional
developer tools packages, which Search downloads only when asked (Settings ›
About › Developer), are adapted from the projects below, under their own
licenses. Each package carries this file in its bundle
(Contents/Resources/THIRD_PARTY_NOTICES.md).

## Search: GitHub pull request icons

The four 16-unit SVGs in `Sources/Search/Octicons.swift` are unmodified
[Primer Octicons](https://github.com/primer/octicons/tree/3373ca66d742139a82ba6cac8e25bde287b79c15/icons)
by GitHub, Inc., under the MIT license:

```
MIT License

Copyright (c) 2026 GitHub Inc.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Local Markdown diagrams

Search bundles [Mermaid Tiny 12.4.1](https://registry.npmjs.org/@mermaid-js/tiny/-/tiny-12.4.1.tgz)
for offline rendering. `Sources/Search/Mermaid/` is copied into the app at
`Contents/Resources/Mermaid/`. It contains Mermaid’s MIT `LICENSE`, upstream `THIRD_PARTY_NOTICES`
(Pele), and `DEPENDENCY_LICENSES`. The upstream JavaScript, including its
embedded license notices, is compressed without modification:

- npm archive integrity: `sha512-7J/PqHLNKM3ElSIHuhnmGXZ+Qca9OAQVubhKvAD+6Rd+9OM7mdCBPH6uw4/TcmTqRTThIcOxgwl8WEL/WLdDQA==`
- `package/dist/mermaid.tiny.js` SHA-256: `b600fd4cc8927eb4f8f0b2883bfcd864d3575a983d07a44e243c949bdd3ea27f`
- Reproduce the asset on macOS with `compression_tool -encode -a lzfse -i package/dist/mermaid.tiny.js -o mermaid.tiny.lzfse`. `LocalMermaidTests` verifies the decompressed bytes.

## Developer Tools Lite (Sources/DevToolsLite)

### Lighthouse

Copyright Google LLC. Licensed under the Apache License, Version 2.0 (text
below). https://github.com/GoogleChrome/lighthouse

Adapted, not copied as code: the audit ids, titles and descriptions; the
category weights and groups (core/config/default-config.js); the metric
score curves (core/audits/metrics/*.js); the log-normal scoring
(core/lib/statistics.js, core/audits/audit.js); byte-efficiency scoring
(core/audits/byte-efficiency/byte-efficiency-audit.js); and the shape of the
result JSON (LHR). Changes: reimplemented in Swift and JavaScript for
WebKit, over a subset of the audits; the Lantern throttling simulation,
the treemap and the legacy JavaScript detector are not included.
Lighthouse ships no NOTICE file.

### Speedline

Copyright (c) Pierre-Marie Dartus. MIT License (text below).
https://github.com/paulirish/speedline

The Speed Index follows Speedline's method: colour histograms of frames,
near-white pixels left out, each frame's progress from the first to the
last, and the index as the area above the progress curve.

### Chromium DevTools

Copyright The Chromium Authors. BSD 3-Clause License (text below).
https://chromium.googlesource.com/devtools/devtools-frontend

The device toolbar's device list (sizes, pixel ratios, user agents) is a
subset of models/emulation/EmulatedDevices.ts. The Recorder reads and writes
Chrome DevTools Recorder's JSON format; no code of Chrome's Recorder or of
@puppeteer/replay is used.

### Colour vision deficiency matrices

From G. M. Machado, M. M. Oliveira and L. A. F. Fernandes, "A
Physiologically-based Model for Simulation of Color Vision Deficiency",
IEEE TVCG 15(6), 2009, at full severity.


## Developer Tools Full (Sources/DevToolsFull)

Full carries Lite's Lighthouse, Recorder and device toolbar, the same
sources (Sources/DevToolsShared), under the notices above.

### Chromium DevTools

Copyright The Chromium Authors. BSD 3-Clause License (text below).
https://chromium.googlesource.com/devtools/devtools-frontend

Ported to Swift and JavaScript for WebKit's inspector protocol, from
front_end/:

- the Styles pane's inline editors: the colour picker and its colour
  conversions (core/common/Color.ts), the cubic-bezier editor and its
  presets (ui/legacy/components/inline_editor/BezierEditor.ts,
  AnimationTimingModel.ts), the shadow editor (CSSShadowEditor.ts), the
  angle editor (CSSAngle.ts) and the font editor (FontEditor.ts);
- the Network filter box's parser (models/text_utils/TextUtils.ts
  FilterParser) and the Copy as cURL / fetch / Node.js writers
  (panels/network/NetworkLogView.ts);
- the element path and selectors (panels/elements/DOMPath.ts), Toggle
  class and Store as global (core/sdk/PageFunctions.ts), the element state
  pane (ElementStatePaneWidget.ts) and the Computed pane's groups
  (PropertyNameCategories.ts);
- the device and emulation settings' names and values
  (models/emulation/EmulatedDevices.ts, EmulationModel.ts settings);
- the Console's settings, sidebar, live expressions and context menu
  wording (panels/console/ConsoleView.ts, ConsoleSidebar.ts,
  ConsolePinPane.ts), and the command menu's command names and keys
  (ui/legacy/ActionRegistration.ts and each panel's module.ts).

Changes: rewritten for WebKit and Search; nothing of Chromium's code is
included as is.

### Lighthouse (Performance insights)

Copyright Google LLC. Apache License 2.0 (text below). The Performance
panel's insights use Lighthouse's cache-lifetime rules
(core/audits/byte-efficiency/uses-long-cache-ttl.js and
core/lib/cache-headers.js) and image-format savings ratios, in Swift.

---

### Apache License 2.0 (Lighthouse)

```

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
      meet the following conditions:

      (a) You must give any other recipients of the Work or
          Derivative Works a copy of this License; and

      (b) You must cause any modified files to carry prominent notices
          stating that You changed the files; and

      (c) You must retain, in the Source form of any Derivative Works
          that You distribute, all copyright, patent, trademark, and
          attribution notices from the Source form of the Work,
          excluding those notices that do not pertain to any part of
          the Derivative Works; and

      (d) If the Work includes a "NOTICE" text file as part of its
          distribution, then any Derivative Works that You distribute must
          include a readable copy of the attribution notices contained
          within such NOTICE file, excluding those notices that do not
          pertain to any part of the Derivative Works, in at least one
          of the following places: within a NOTICE text file distributed
          as part of the Derivative Works; within the Source form or
          documentation, if provided along with the Derivative Works; or,
          within a display generated by the Derivative Works, if and
          wherever such third-party notices normally appear. The contents
          of the NOTICE file are for informational purposes only and
          do not modify the License. You may add Your own attribution
          notices within Derivative Works that You distribute, alongside
          or as an addendum to the NOTICE text from the Work, provided
          that such additional attribution notices cannot be construed
          as modifying the License.

      You may add Your own copyright statement to Your modifications and
      may provide additional or different license terms and conditions
      for use, reproduction, or distribution of Your modifications, or
      for any such Derivative Works as a whole, provided Your use,
      reproduction, and distribution of the Work otherwise complies with
      the conditions stated in this License.

   5. Submission of Contributions. Unless You explicitly state otherwise,
      any Contribution intentionally submitted for inclusion in the Work
      by You to the Licensor shall be under the terms and conditions of
      this License, without any additional terms or conditions.
      Notwithstanding the above, nothing herein shall supersede or modify
      the terms of any separate license agreement you may have executed
      with Licensor regarding such Contributions.

   6. Trademarks. This License does not grant permission to use the trade
      names, trademarks, service marks, or product names of the Licensor,
      except as required for reasonable and customary use in describing the
      origin of the Work and reproducing the content of the NOTICE file.

   7. Disclaimer of Warranty. Unless required by applicable law or
      agreed to in writing, Licensor provides the Work (and each
      Contributor provides its Contributions) on an "AS IS" BASIS,
      WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or
      implied, including, without limitation, any warranties or conditions
      of TITLE, NON-INFRINGEMENT, MERCHANTABILITY, or FITNESS FOR A
      PARTICULAR PURPOSE. You are solely responsible for determining the
      appropriateness of using or redistributing the Work and assume any
      risks associated with Your exercise of permissions under this License.

   8. Limitation of Liability. In no event and under no legal theory,
      whether in tort (including negligence), contract, or otherwise,
      unless required by applicable law (such as deliberate and grossly
      negligent acts) or agreed to in writing, shall any Contributor be
      liable to You for damages, including any direct, indirect, special,
      incidental, or consequential damages of any character arising as a
      result of this License or out of the use or inability to use the
      Work (including but not limited to damages for loss of goodwill,
      work stoppage, computer failure or malfunction, or any and all
      other commercial damages or losses), even if such Contributor
      has been advised of the possibility of such damages.

   9. Accepting Warranty or Additional Liability. While redistributing
      the Work or Derivative Works thereof, You may choose to offer,
      and charge a fee for, acceptance of support, warranty, indemnity,
      or other liability obligations and/or rights consistent with this
      License. However, in accepting such obligations, You may act only
      on Your own behalf and on Your sole responsibility, not on behalf
      of any other Contributor, and only if You agree to indemnify,
      defend, and hold each Contributor harmless for any liability
      incurred by, or claims asserted against, such Contributor by reason
      of your accepting any such warranty or additional liability.

   END OF TERMS AND CONDITIONS

   APPENDIX: How to apply the Apache License to your work.

      To apply the Apache License to your work, attach the following
      boilerplate notice, with the fields enclosed by brackets "[]"
      replaced with your own identifying information. (Don't include
      the brackets!)  The text should be enclosed in the appropriate
      comment syntax for the file format. We also recommend that a
      file or class name and description of purpose be included on the
      same "printed page" as the copyright notice for easier
      identification within third-party archives.

   Copyright [yyyy] [name of copyright owner]

   Licensed under the Apache License, Version 2.0 (the "License");
   you may not use this file except in compliance with the License.
   You may obtain a copy of the License at

       http://www.apache.org/licenses/LICENSE-2.0

   Unless required by applicable law or agreed to in writing, software
   distributed under the License is distributed on an "AS IS" BASIS,
   WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
   See the License for the specific language governing permissions and
   limitations under the License.
```

### MIT License (Speedline)

```
The MIT License (MIT)

Copyright (c) Pierre-Marie Dartus <p.dartus@salesforce.com> (github.com/pmdartus)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
```

APCA contrast in the optional Full package adapts the luminance and signed contrast
functions in [Chromium DevTools' ColorUtils.ts](https://github.com/ChromeDevTools/devtools-frontend/blob/b6c7456a9a228c45bcdd7cf5f35eb278b2698f0d/front_end/core/common/ColorUtils.ts#L95-L147)
under the BSD 3-Clause License below.

### BSD 3-Clause License (Chromium)

```
Copyright 2014 The Chromium Authors

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google LLC nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```
