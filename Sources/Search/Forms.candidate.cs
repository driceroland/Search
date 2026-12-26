// Generated from Sources/Search/Forms.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal sealed class FormRelay : NSObject, WKScriptMessageHandler
{
    public static readonly string name = "officeForms";

    public static bool contacts = false;

    public static readonly string contactsOn = "window.__officeContacts = true;";

    public static string contacts(bool on)
    {
        return $"window.__officeContacts = {(on)};";
    }

    public static bool cards = false;

    public static bool passkeysOffered = false;

    public static readonly string withoutPasskeys = "(function () {\n  var real = window.PublicKeyCredential;\n  if (!real) return;\n  var claimed = false;\n  function answered() {\n    if (claimed) return true;\n    try {\n      if (navigator.credentials && Object.getOwnPropertyDescriptor(navigator.credentials, 'get')) claimed = true;\n      else if ((new Error().stack || '').indexOf('-extension://') >= 0) claimed = true;\n    } catch (e) {}\n    return claimed;\n  }\n  function refused() { return new DOMException('The operation either timed out or was not allowed.', 'NotAllowedError'); }\n  // Methods, not arrow functions: their names and lengths are WebKit's.\n  var none = {\n    isConditionalMediationAvailable() { return Promise.resolve(false); },\n    isUserVerifyingPlatformAuthenticatorAvailable() { return Promise.resolve(false); },\n    getClientCapabilities() {\n      var native = none.native.getClientCapabilities;\n      return Promise.resolve(native ? native.call(real) : {}).then(function (caps) {\n        var told = {};\n        Object.keys(caps || {}).forEach(function (key) { told[key] = caps[key]; });\n        ['conditionalCreate', 'conditionalGet', 'hybridTransport', 'passkeyPlatformAuthenticator',\n         'userVerifyingPlatformAuthenticator'].forEach(function (key) { told[key] = false; });\n        return told;\n      });\n    },\n    native: {}\n  };\n  ['isConditionalMediationAvailable', 'isUserVerifyingPlatformAuthenticatorAvailable', 'getClientCapabilities'].forEach(function (name) {\n    var native = real[name];\n    if (typeof native !== 'function') return;\n    none.native[name] = native;\n    var ours = none[name];\n    var wrapped = { [name]() { return answered() ? native.apply(this, arguments) : ours.apply(this, arguments); } }[name];\n    try { Object.defineProperty(real, name, { configurable: true, writable: true, enumerable: true, value: wrapped }); } catch (e) {}\n  });\n  var proto = CredentialsContainer.prototype;\n  // Search's own handling, if it stands ahead of this: then `native` is it.\n  var relayed = !!proto[Symbol.for('search.passkeys')];\n  function forKey(name, options) {\n    var pk = options.publicKey;\n    if (name === 'create') return !!(pk.authenticatorSelection && pk.authenticatorSelection.authenticatorAttachment === 'cross-platform');\n    if (options.mediation === 'conditional') return false;\n    return Array.prototype.some.call(pk.allowCredentials || [], function (c) {\n      return Array.prototype.some.call((c && c.transports) || [], function (t) { return t === 'usb' || t === 'nfc' || t === 'ble'; });\n    });\n  }\n  ['get', 'create'].forEach(function (name) {\n    var native = proto[name];\n    try {\n      Object.defineProperty(proto, name, {\n        configurable: true, writable: true,\n        value: { [name](options) {\n          if (!options || !options.publicKey) return native.apply(this, arguments);\n          var signal = options.signal;\n          if (signal && signal.aborted) return Promise.reject(signal.reason || new DOMException('The operation was aborted.', 'AbortError'));\n          try { if (relayed && forKey(name, options)) return native.apply(this, arguments); } catch (e) {}\n          return Promise.reject(refused());\n        } }[name]\n      });\n    } catch (e) {}\n  });\n})();";
}
