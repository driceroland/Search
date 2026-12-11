# Messages code picker: release checks

**Success:** the user chooses a code for the displayed HTTPS origin, explicitly confirms, and only the original field or original digit row receives it. macOS decides whether to suggest a code. A suggestion in the native sheet does **not** establish that the message belongs to the displayed website.

Use a dedicated macOS test account/profile and synthetic codes. Use the packaged app: running the SwiftPM executable does not test the app bundle's AutoFill configuration. Record the app revision, macOS and WebKit versions, scenario and result. Keep codes, phone numbers, message bodies and account details out of evidence. Capture layout with the sheet empty.

### Repeatable tests

On a disposable macOS runner:

```sh
swift test --filter 'MessageCode|FormFieldCorpusTests|FormFrameTests|FormRelayOriginTests|ApplePasswordsTests|ApplePairingTests|ContactFillTests|AccountListKeysTests|AccountListRoomTests|ReduceAnimationsTests|CertificateExceptionTests|AgentControlTests|SettingsIndexTests'
```

`MessageCodeTargetTests` crosses enabled/disabled, regular/private, human/agent, active/background/no active tab, and five URL schemes. It also checks document identity, host, port, path and field identity at confirmation. `message-code-cases.js` exercises the actual form script, checks whether the DOM changed, counts input/change events, and verifies filled boxes are marked secret. `MessageCodePromptTests` checks clear-on-dismiss and late callbacks. `AccountListRoomTests` can write offscreen layout captures to an existing directory named by `SEARCH_ACCOUNT_SHOTS`. Geometry assertions don't certify visual contrast or speech output.

**Verified on macOS 27.2.1 (December 11, 2026):** 195 of 196 selected tests passed on the PR branch. The failure was `SettingsIndexTests.testHalfAsLong`: 114 top-level rows with Advanced open, budget 112. The Messages control is nested and excluded from that count. Native tests exercised a synthetic confirmation through an AppKit sheet and back to the original WebKit field, plus refusal after a same-document URL change. Offscreen renders covered 190-, 320- and 800-point panes in four appearances. The 190-point render exposed a truncated provider name; the revised “Messages / Choose a code…” label fits.

`./build.sh debug` built an arm64 app. Its ad-hoc signature passed strict verification and its bundled `NSAutoFillRequiresTextContentTypeForOneTimeCodeOnMac` value is `true`. A separate Chromium run passed 31 synthetic form cases, four frame destinations and 52 field fixtures (17 positive, 35 negative).

### On-device acceptance

Run the ordinary success path, cancellation and “no suggestion” on each supported macOS major (14, 15, 26 and newer supported releases). Use a trusted HTTPS fixture under the test team's control. For each row below, record **pass**, **fail**, or **not exercised**; absence of a real suggestion is not a pass for delivered-code autofill.

| Exercise | Expected observation |
|---|---|
| Fresh install; enable the preference, restart, disable again. Try with Fill in sign-ins off, and Apple Passwords off, unpaired and paired. | Search's Messages row is opt-in, persists as configured and works without pairing. Turning it off removes its row without removing another provider's choice. The address bar doesn't offer delivered codes. |
| Deliver a fresh SMS forwarded from an iPhone; separately deliver a recognized code via Messages. Focus before and after delivery. Try an already-read/expired message, forwarding disabled, multiple recent codes and a domain-bound message. | A system suggestion, when available, enters the protected sheet field. The page stays empty until Fill. A missing or suppressed suggestion leaves manual entry and Cancel usable. Don't expect all domain-bound codes in an app-owned field. |
| Single field, open shadow root, 4/6/8 cells, leading zero, letters in a text field; same-origin iframe and a different-origin iframe. | Only the selected eligible destination receives the complete accepted value. Foreign frames and mismatched rows receive nothing. A site may submit in response to input; Search itself doesn't submit. |
| HTTP, private and agent tabs; a page with mixed content or an untrusted certificate after Continue Anyway. | No code reaches the page. An HTTPS certificate exception isn't authorization to open the picker. |
| While the sheet is open: reload the same URL, navigate, change tabs, close the window, disable and re-enable the option, switch apps, change the field, or replace one cell. | On invalidation the sheet dismisses or the fill is refused. Returning to the original context doesn't restore a cancelled sheet. Repeat after Cancel without reloading the page. |
| Mouse, trackpad, keyboard only and Full Keyboard Access. Use ↓/↑, Return without selecting a row, Return on the selected row, Escape, Tab and Shift-Tab. Repeat while Apple Passwords results arrive. | An already-in-flight click doesn't open the picker. Return with no selection stays with the page. Provider updates never turn a highlighted Messages row into another action. Escape cancels. An empty or whitespace-only field can't fill. |
| Light, Dark and Increase Contrast; normal and Reduce Motion; Search's Reduce animations setting; tall/narrow split panes, a small window, both page edges, scroll and page zoom. | Row stays on the correct pane and follows its field without animating behind it. Text, focus indication and the origin remain legible. The sheet stays above web content. Its shadow and the list's rounded corners don't intercept clicks outside the card. No code is visible during entrance or dismissal. |
| VoiceOver: navigate from the page through the row, sheet, empty field, Fill and Cancel, then dismiss. Try a long host and an explicit port. | The row announces the destination and that confirmation follows. The sheet identifies the full origin; the field is announced as protected. Keyboard focus is visible, doesn't move into the page behind the sheet, and returns to a usable location. |
| Test profile after Fill, Cancel, and quitting while the sheet is open. Inspect **Search-owned** history, settings, session restore, clipboard and logs using a synthetic sentinel. | No picker code or message is persisted or copied by Search. Only the opt-in preference persists. This does not cover what the destination site or OS independently records. |

Keep the packaged-app delivery, native keyboard/VoiceOver, and visual rows open until observed on the target systems. Passing a DOM fixture or inspecting an accessibility label is not a substitute.
