# Inline verification codes on Mac

**Expected interaction:** Focus a verification field. If macOS detects a recent code, its suggestion appears beside the caret. Click the code once. The website’s field receives it; Search opens no sheet. With no code, the website remains usable and Search draws no Messages row.

### Repeatable checks

| Example | What to expect |
|---|---|
| A password input marked `current-password one-time-code` | Offer codes. Keep the digits masked. Do not fill a saved password or offer to save the code as one. |
| A masked input labelled **SMS code**, even if the site marks it `current-password` | Treat it as a code. A masked six-digit **Account PIN** marked `current-password` stays a password, even if its internal name is `otp`. |
| The site reuses its focused password input and changes its autocomplete to `one-time-code` | Switch suggestions in place, without a second click or moving the caret. |
| Esc while the system code suggestion is visible | Dismiss without filling. Search puts away its own suggestions and sends the press through WebKit. With no system suggestion, the website still gets Esc. A scroll must not reopen the hint; leaving and refocusing the field can. |

```sh
swift test --filter 'MessageCode|FormFieldCorpusTests|FormFrameTests|FormRelayOriginTests|ApplePasswordsTests|ApplePairingTests|ContactFillTests|AccountListKeysTests|AccountListRoomTests|ReduceAnimationsTests|CertificateExceptionTests|AgentControlTests|SettingsIndexTests'
./build.sh debug
plutil -extract NSAutoFillRequiresTextContentTypeForOneTimeCodeOnMac raw -o - build/Search.app/Contents/Info.plist
```

The plist check should return `true`: other native inputs, including the address bar, aren't opted in. `testInlineCodeUsesWebKitsTextInputClient` focuses real WebKit fields and inserts `001234` through the active AppKit text-input client, once into a single input and once across six cells. The window’s key status and successful TLS check are supplied by the test. Passing this test does **not** establish that macOS displays a suggestion for a delivered SMS. Set `SEARCH_ACCOUNT_SHOTS` to an existing folder to capture the synthetic field before and after insertion.

### Required before merge

Use the packaged app, a dedicated Messages account and a trusted HTTPS test site. Compare Safari and Search on the same Mac. Record the app revision and OS version; use only test messages.

| Try | Check |
|---|---|
| Start with fresh preferences (**Offer codes from Messages** is on). Focus a code field and send a fresh SMS to the test iPhone with Text Message Forwarding enabled. Repeat with the message already on the Mac before focusing. | The system offers the actual code at the field. One click fills the original input and leaves focus on the page. No separate action is needed to open Messages or a picker. |
| No SMS, an expired code, a message marked read, Escape, multiple recent codes. Repeat with the switch off, after restart, and with Apple Passwords off, paired and unpaired. | No placeholder Messages row. Dismissal or lack of a suggestion leaves typing and paste usable. Turning the switch off removes eligibility. |
| Try a domain-bound SMS on its own site and a different site. Test the address bar, search field, private and agent tabs, HTTP, mixed content, a certificate exception and a cross-origin iframe. | No suggestion in an ineligible context. Record actual OS behavior for domain-bound SMS; a web-view content-type hint does not prove Safari-equivalent domain matching. |
| While a suggestion is visible, switch tabs/windows, move focus, navigate, disable the setting, hide/replace the original field or replace one cell. | An old suggestion must never put a code into a different destination. Test single boxes, same-origin frames, and 4/6/8-digit rows with leading zeros. |
| Keyboard, mouse, trackpad, VoiceOver; light/dark, Increase Contrast, Reduce Motion, zoom, split panes and scrolling. | The system suggestion stays beside the field, is distinguishable from other providers, can be accepted/dismissed accessibly, and leaves the caret usable. |
| Inspect Search-owned logs, clipboard, history, settings and session restore using a synthetic sentinel. | No message or code is collected by Search. The destination site receives the value the user chose to enter. |

Apple documents the general caret menu on macOS 26 and later. Verify real delivery there and on newer supported versions; on 14 and 15, record availability and verify ordinary typing if no menu appears. See [Apple’s AutoFill conditions](https://developer.apple.com/documentation/bundleresources/information-property-list/nsautofillrequirestextcontenttypeforonetimecodeonmac) and [domain-bound SMS rules](https://developer.apple.com/documentation/security/enabling-autofill-for-domain-bound-sms-codes).
