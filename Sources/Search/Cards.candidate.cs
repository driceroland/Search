// Generated from Sources/Search/Cards.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal enum CardBrand
{
    visa,
    mastercard,
    amex,
    discover,
    diners,
    jcb,
    unionpay,
    maestro,
    other,
}

internal static class CardBrandRawValues
{
    public static string RawValue(CardBrand value) => value switch
    {
        CardBrand.visa => "visa",
        CardBrand.mastercard => "mastercard",
        CardBrand.amex => "amex",
        CardBrand.discover => "discover",
        CardBrand.diners => "diners",
        CardBrand.jcb => "jcb",
        CardBrand.unionpay => "unionpay",
        CardBrand.maestro => "maestro",
        CardBrand.other => "other",
        _ => throw new ArgumentOutOfRangeException(nameof(value)),
    };
}

internal static class CardNumber
{
    public static bool valid(string digits)
    {
        return (luhn(digits) && brand(digits).lengths.contains(digits.count));
    }

    public static string masked(string last4)
    {
        return ("•••• " + last4);
    }
}

internal record struct CardExpiry
{
    public readonly long month;

    public readonly long year;

    public string monthText
    {
        get
        {
            return ((month < 10) ? $"0{(month)}" : $"{(month)}");
        }
    }

    public string yearText
    {
        get
        {
            return $"{(year)}";
        }
    }

    public string @short
    {
        get
        {
            return ((monthText + "/") + String)(yearText.suffix(2));
        }
    }
}

internal record struct SavedCard(string id, CardBrand brand, string last4, CardExpiry expiry, string nickname = "")
{
    public string id { get; init; } = id;
    public string title
    {
        get
        {
            return ((brand.name + " ") + CardNumber.masked)(last4);
        }
    }

    public string detail
    {
        get
        {
            var when = (expiry.expired() ? $"Expired {(expiry.@short)}" : $"Expires {(expiry.@short)}");
            return (nickname.isEmpty ? when : ((nickname + " · ") + when));
        }
    }
}

internal record struct CardSecret(string number, string holder, CardExpiry expiry) : CustomStringConvertible, CustomDebugStringConvertible
{
    public string description
    {
        get
        {
            return "CardSecret(redacted)";
        }
    }

    public string debugDescription
    {
        get
        {
            return description;
        }
    }

    public CardBrand brand
    {
        get
        {
            return CardNumber.brand(number);
        }
    }

    public Dictionary<string, string> fields(HashSet<string> @for)
    {
        var names = holder.split(separator: " ").map(String.init);
        Dictionary<string, string> @out = new Dictionary<string, string> {  };
        if (@for.contains("cc-number"))
        {
            @out["cc-number"] = number;
        }
        if (@for.contains("cc-name"))
        {
            @out["cc-name"] = holder;
        }
        if (@for.contains("cc-given-name"))
        {
            @out["cc-given-name"] = ((names.count > 1) ? names.dropLast().joined(separator: " ") : holder);
        }
        if (@for.contains("cc-family-name") && (names.count > 1))
        {
            @out["cc-family-name"] = names.last;
        }
        if ((!@for.isDisjoint)(with: new[] { "cc-exp", "cc-exp-month", "cc-exp-year" }))
        {
            @out["cc-exp-month"] = expiry.monthText;
            @out["cc-exp-year"] = expiry.yearText;
        }
        return @out.filter((__swiftArg1_0) => (!__swiftArg1_0.value.isEmpty));
    }
}

internal record struct SavedAddress(string id, string name = "", string organization = "", string street = "", string city = "", string region = "", string postalCode = "", string country = "", string countryName = "", string email = "", string phone = "")
{
    public static string countryName(string code)
    {
        return (code.isEmpty ? "" : (Locale.current.localizedString(forRegionCode: code.uppercased()) ?? ""));
    }
}

internal sealed class MemoryShelf : CardShelf
{
    private List<(SavedCard card, CardSecret secret)> kept = new List<(SavedCard card, CardSecret secret)> {  };

    private List<SavedAddress> places = new List<SavedAddress> {  };

    public long reads = 0;

    public SavedCard? keep(CardSecret secret, string nickname, string? replacing)
    {
        if (!(CardNumber.valid(secret.number)))
        {
            return null;
        }
        var card = new SavedCard(id: Guid.NewGuid().uuidString, brand: secret.brand, last4: secret.last4, expiry: secret.expiry, nickname: nickname);
        kept.removeAll((__swiftArg3_0) => (__swiftArg3_0.card.id == replacing));
        kept.append((card, secret));
        return card;
    }

    public bool remove(string card)
    {
        var before = kept.count;
        kept.removeAll((__swiftArg4_0) => (__swiftArg4_0.card.id == card));
        return (kept.count < before);
    }

    public List<SavedAddress> addresses()
    {
        return places;
    }

    public bool remove(string address)
    {
        var before = places.count;
        places.removeAll((__swiftArg6_0) => (__swiftArg6_0.id == address));
        return (places.count < before);
    }
}

internal sealed class KeychainShelf : CardShelf
{
    private readonly string cardService = "com.officecommun.search.cards";

    private readonly string addressService = "com.officecommun.search.addresses";

    public static bool usable
    {
        get
        {
            return (KeychainVault.group != null);
        }
    }

    private LAContext silent()
    {
        var context = new LAContext();
        context.interactionNotAllowed = true;
        return context;
    }
}

internal static class CardKeeper
{
    public static CardShelf shelf = (Store.testing ? new MemoryShelf() : new KeychainShelf());

    public static bool usable
    {
        get
        {
            return (Store.testing || KeychainShelf.usable);
        }
    }

    private static readonly string neverKey = "cards.never";

    public static bool isNever(string host)
    {
        return never.contains(Vault.registrable(host));
    }

    public static readonly string needsPassword = "Set a password for your Mac to save cards";

    public static bool known(CardSecret secret)
    {
        return shelf.cards().contains((__swiftArg9_0) => (((__swiftArg9_0.brand == secret.brand) && (__swiftArg9_0.last4 == secret.last4)) && (__swiftArg9_0.expiry == secret.expiry)));
    }
}

internal static class CardGate
{
    public static readonly List<string> paymentSites = new List<string> { "js.stripe.com", "*.braintreegateway.com", "checkoutshopper-*.adyen.com", "js.checkout.com", "www.paypal.com", "www.sandbox.paypal.com", "web.squarecdn.com", "sandbox.web.squarecdn.com", "js.mollie.com", "api.recurly.com", "checkout.pci.shopifyinc.com", "core.spreedly.com" };

    public static bool secure(string? scheme, string? host, bool testing = Store.testing)
    {
        var scheme = scheme?.lowercased();
        return ((scheme == "https") || (((testing && (scheme == "http")) && loopback(host))));
    }

    public static string origin(string scheme, string host, long port)
    {
        var scheme = scheme.lowercased();
        var usual = (((port == 0) || (((scheme == "https") && (port == 443)))) || (((scheme == "http") && (port == 80))));
        var bracketed = ((host.contains(":") && (!host.hasPrefix)("[")) ? $"[{(host)}]" : host);
        return ($"{(scheme)}://{(bracketed.lowercased())}" + ((usual ? "" : $":{(port)}")));
    }

    public record struct Frame(string scheme, string host, long port)
    {
        public string origin
        {
            get
            {
                return CardGate.origin(scheme: scheme, host: host, port: port);
            }
        }
    }
}

internal static class CardProof
{
    public static readonly TimeInterval grace = 60;

    private static Dictionary<string, (LAContext context, DateTimeOffset at)> proven = new Dictionary<string, (LAContext context, DateTimeOffset at)> {  };

    public static bool asking = false;

    public static long asked = 0;

    private static bool watching = false;

    public static void age(TimeInterval seconds)
    {
        if (!(Store.testing))
        {
            return;
        }
        foreach (var site in proven.keys)
        {
            proven[site]?.at = DateTimeOffset.UtcNow.addingTimeInterval((-seconds));
        }
    }
}

internal sealed class CardRelay : NSObject, WKScriptMessageHandler
{
    public static readonly string name = "officeCards";

    public static readonly string cardsOn = "window.__officeCards = true;";

    public static string cards(bool on)
    {
        return $"window.__officeCards = {(on)};";
    }

    public static readonly string core = "function searchCardsCore(keepSecret) {\n  var sure = /^(cc-number|cc-exp|cc-exp-month|cc-exp-year|cc-name|cc-given-name|cc-family-name|cc-csc)$/;\n  var elsewhere = /^(name|given-name|additional-name|family-name|nickname|organization|email|username|current-password|new-password|one-time-code|street-address|postal-code|country|country-name|bday.*|tel.*|address-.*|transaction-.*|webauthn)$/;\n  // In order: a card's \"verification code\" is its CVC, not its number.\n  var guesses = [\n    ['cc-csc', /cvc|cvv|cvn|(^|[^a-z])csc|(^|[^a-z])cid([^a-z]|$)|security.?code|card.?verif|verification.?(code|number|value)|code.?de.?s[eé]curit|cryptogram|pr[uü]f(nummer|ziffer)|c[oó]digo.?de.?seguridad|codice.?di.?sicurezza/],\n    ['cc-number', /card.?num|card.?no([^a-z]|$)|cc.?num|credit.?card|debit.?card|num[eé]ro.?de.?(la.?)?carte|kartennummer|n[uú]mero.?de.?(la.?)?tarjeta|numero.?(della.?)?carta|^\\s*pan\\s*$/],\n    ['cc-exp-month', /(exp|expir|valid|ablauf|venc|scad).*(month|mois|monat|mes|mese)|(month|mois|monat|mes|mese).*(exp|expir|valid|ablauf|venc|scad)|cc.?month|card.?month/],\n    ['cc-exp-year', /(exp|expir|valid|ablauf|venc|scad).*(year|ann[eé]e|jahr|a[nñ]o|anno)|(year|ann[eé]e|jahr|a[nñ]o|anno).*(exp|expir|valid|ablauf|venc|scad)|cc.?year|card.?year/],\n    ['cc-exp', /expir|exp.?date|^\\s*exp\\s*$|valid.?(thru|through|until|till)|mm\\s*\\/\\s*(yy|aa|jj)|date.?d.?exp|ablaufdatum|g[uü]ltig.?bis|vencimiento|caducidad|scadenza/],\n    ['cc-name', /(card|cc).?holder|name.?on.?(the.?)?card|card.?name|cc.?name|nom.?(du.?|sur.?la.?)(titulaire|carte)|titulaire|karteninhaber|titular|intestatario/]\n  ];\n  // A gift card's or a loyalty card's number is no payment card's.\n  var not = /gift|coupon|promo|voucher|loyalty|member|reward|fid[eé]lit|cadeau|geschenk|regalo/;\n  function tokensOf(el) { return (el.getAttribute('autocomplete') || '').toLowerCase().split(/\\s+/).filter(Boolean); }\n  function labelsOf(el) {\n    var out = [];\n    try { (el.labels || []).forEach(function (l) { out.push(l.textContent || ''); }); } catch (e) {}\n    var by = el.getAttribute('aria-labelledby');\n    if (by) by.split(/\\s+/).forEach(function (id) { var l = document.getElementById(id); if (l) out.push(l.textContent || ''); });\n    return out.join(' ').slice(0, 200);\n  }\n  function wordsOf(el) {\n    return [el.name, el.id, el.getAttribute('aria-label'), el.getAttribute('placeholder'), labelsOf(el)].join(' ').toLowerCase();\n  }\n  // A box a card's detail can go in: never a password box.\n  function box(el) {\n    if (!el || el.disabled || el.readOnly) return false;\n    var tag = (el.tagName || '').toLowerCase();\n    if (tag === 'select') return true;\n    if (tag !== 'input') return false;\n    return ['text', 'tel', 'number', ''].indexOf((el.getAttribute('type') || '').toLowerCase()) >= 0;\n  }\n  // Seen, not tucked away to catch what a fill puts in it.\n  function visible(el) {\n    var r = el.getBoundingClientRect();\n    if (!(r.width > 1 && r.height > 1)) return false;\n    if (el.tabIndex < 0 || (el.closest && el.closest('[inert], [aria-hidden=\"true\"]'))) return false;\n    try { return !el.checkVisibility || el.checkVisibility({ opacityProperty: true, visibilityProperty: true }); } catch (e) { return false; }\n  }\n  // What a box takes of a card: { kind, sure }, or null.\n  function kindOf(el) {\n    if (!box(el)) return null;\n    var t = tokensOf(el).filter(function (x) { return !/^(section-.*|shipping|billing)$/.test(x); });\n    var last = t[t.length - 1];\n    if (last && sure.test(last)) return { kind: last, sure: true };\n    if (last && elsewhere.test(last)) return null;\n    var w = wordsOf(el);\n    if (not.test(w)) return null;\n    for (var i = 0; i < guesses.length; i++) if (guesses[i][1].test(w)) return { kind: guesses[i][0], sure: false };\n    return null;\n  }\n  function scopeOf(el) {\n    var form = el.form || (el.closest && el.closest('form'));\n    if (form) return form;\n    var best = el.parentElement, up = el.parentElement;\n    for (var level = 0; up && level < 8; level++, up = up.parentElement) {\n      if (up.querySelectorAll('input, select, textarea').length > 24) break;\n      best = up;\n    }\n    return best || document;\n  }\n  function boxesIn(scope) {\n    var all = scope.querySelectorAll('input, select'), out = [];\n    for (var i = 0; i < all.length && out.length < 24; i++) {\n      var k = kindOf(all[i]);\n      if (k) out.push({ box: all[i], kind: k.kind, sure: k.sure });\n    }\n    return out;\n  }\n  // Whether cards hang from a box, and as what: the page says it is a\n  // card's, or the boxes around it make a card form (a number box and\n  // an expiry or a security code). Never under the security code's box.\n  function verdict(el) {\n    var k = kindOf(el);\n    if (!k || k.kind === 'cc-csc' || !visible(el)) return null;\n    if (k.sure) return k.kind;\n    var all = boxesIn(scopeOf(el));\n    var number = all.some(function (b) { return b.kind === 'cc-number'; });\n    var more = all.some(function (b) { return b.kind !== 'cc-number' && b.kind !== 'cc-name'; });\n    return number && more ? k.kind : null;\n  }\n  var ids = new WeakMap(), lastId = 0;\n  function idOf(el) { if (!ids.has(el)) ids.set(el, ++lastId); return ids.get(el); }\n  function active() {\n    var a = document.activeElement;\n    for (var i = 0; a && a.shadowRoot && a.shadowRoot.activeElement && i < 32; i++) a = a.shadowRoot.activeElement;\n    return a;\n  }\n  function put(el, value) {\n    var proto = (el.tagName || '').toLowerCase() === 'select' ? window.HTMLSelectElement.prototype : window.HTMLInputElement.prototype;\n    var setter = Object.getOwnPropertyDescriptor(proto, 'value');\n    if (setter && setter.set) setter.set.call(el, value); else el.value = value;\n    el.dispatchEvent(new Event('input', { bubbles: true }));\n    el.dispatchEvent(new Event('change', { bubbles: true }));\n  }\n  // The option of a list whose value or words are one of `numbers`.\n  function pickNumber(select, numbers) {\n    for (var i = 0; i < select.options.length; i++) {\n      var o = select.options[i];\n      var v = (o.value || '').trim(), t = (o.text || '').trim();\n      var n = /^\\d+$/.test(v) ? +v : /^\\d+/.test(t) ? parseInt(t, 10) : NaN;\n      if (numbers.indexOf(n) >= 0) { put(select, o.value); return true; }\n    }\n    return false;\n  }\n  // An expiry in one box, written the way the box asks: MM/YY, MM / YY,\n  // MM/YYYY, MMYY.\n  function expiryFor(el, month, year) {\n    var hint = (el.getAttribute('placeholder') || '') + ' ' + wordsOf(el);\n    var max = el.maxLength > 0 ? el.maxLength : 0;\n    var four = /yyyy|aaaa|jjjj/i.test(hint);\n    var y = four ? year : year.slice(2);\n    if (max === 4) return month + year.slice(2);\n    if (max === 6 && four) return month + year;\n    var v = month + (/\\s\\/\\s/.test(el.getAttribute('placeholder') || '') ? ' / ' : '/') + y;\n    if (max > 0 && v.length > max) v = month + '/' + year.slice(2);\n    if (max > 0 && v.length > max) v = month + year.slice(2);\n    return v;\n  }\n  function flash(el, tint, delay) {\n    try { el.animate([{ backgroundColor: tint }, { backgroundColor: tint, offset: 0.08 }], { duration: 950, delay: delay, easing: 'ease-out' }); } catch (e) {}\n  }\n  // The kinds of box the form of the box with the caret has: only those\n  // details are handed over.\n  function kinds(boxId) {\n    var el = active();\n    if (boxId != null && (!el || idOf(el) !== boxId)) return [];\n    if (!verdict(el)) return [];\n    var seen = {};\n    boxesIn(scopeOf(el)).forEach(function (b) { if (b.kind !== 'cc-csc') seen[b.kind] = true; });\n    return Object.keys(seen);\n  }\n  // A card into the form of the box with the caret (the one the list\n  // hung from, `boxId`): that box always, the others only if empty and\n  // seen. Never the security code: the caret goes to its box instead.\n  function fill(values, boxId, tint) {\n    var el = active();\n    if (boxId != null && (!el || idOf(el) !== boxId)) return -1;\n    if (!verdict(el)) return -1;\n    var took = [], code = null, month = values['cc-exp-month'], year = values['cc-exp-year'];\n    boxesIn(scopeOf(el)).forEach(function (b) {\n      var x = b.box, kind = b.kind, tag = (x.tagName || '').toLowerCase();\n      if (kind === 'cc-csc') { if (!code && visible(x) && !x.value) code = x; return; }\n      if (x !== el && (!visible(x) || (tag !== 'select' && (x.value || '').trim()))) return;\n      var v = null;\n      if (kind === 'cc-exp-month' && month) {\n        if (tag === 'select') { if (pickNumber(x, [+month])) took.push(x); return; }\n        v = month;\n      } else if (kind === 'cc-exp-year' && year) {\n        if (tag === 'select') { if (pickNumber(x, [+year, +year.slice(2)])) took.push(x); return; }\n        v = x.maxLength === 2 || /^\\s*(yy|aa|jj)\\s*$/i.test(x.getAttribute('placeholder') || '') ? year.slice(2) : year;\n      } else if (kind === 'cc-exp' && month && year) {\n        if (tag === 'select') return;\n        v = expiryFor(x, month, year);\n      } else if (tag !== 'select') {\n        v = values[kind];\n      }\n      if (!v || (x.maxLength > 0 && v.length > x.maxLength)) return;\n      keepSecret(x);\n      put(x, v);\n      took.push(x);\n    });\n    took.forEach(keepSecret);\n    try { (code || el).focus(); } catch (e) {}\n    if (tint) took.forEach(function (x, i) { flash(x, tint, i * 30); });\n    return took.length;\n  }\n  function luhn(d) {\n    var sum = 0;\n    for (var i = 0; i < d.length; i++) {\n      var n = +d.charAt(d.length - 1 - i);\n      if (i % 2 === 1) { n *= 2; if (n > 9) n -= 9; }\n      sum += n;\n    }\n    return sum % 10 === 0;\n  }\n  // Boxes you typed or pasted into (trusted input only): only a card you\n  // typed is offered a place in the keychain, never one a page wrote or\n  // planted with a made-up input event.\n  var typed = new WeakSet();\n  document.addEventListener('input', function (e) { if (!e.isTrusted) return; try { var t = e.composedPath ? e.composedPath()[0] : e.target; if (t && (t.tagName === 'INPUT' || t.tagName === 'SELECT')) typed.add(t); } catch (err) {} }, true);\n  // The card typed into this document: its number (passing Luhn), and\n  // whatever of the expiry and the name is beside it. Never the code.\n  function found() {\n    var all = document.querySelectorAll('input'), number = null, out = {};\n    for (var i = 0; i < all.length; i++) {\n      var k = kindOf(all[i]);\n      if (!k || k.kind !== 'cc-number' || !typed.has(all[i])) continue;\n      var d = (all[i].value || '').replace(/[\\s-]/g, '');\n      if (/^\\d{12,19}$/.test(d) && luhn(d)) { number = all[i]; out.number = d; break; }\n    }\n    var scope = number ? scopeOf(number) : document;\n    boxesIn(scope).forEach(function (b) {\n      var v = (b.box.value || '').trim();\n      if (!v || b.kind === 'cc-csc' || b.kind === 'cc-number' || !typed.has(b.box)) return;\n      if (b.box.tagName === 'SELECT') { var o = b.box.options[b.box.selectedIndex]; v = o ? (/^\\d+$/.test(o.value) ? o.value : o.text) : ''; }\n      out[b.kind] = v;\n    });\n    return out.number || out['cc-exp'] || out['cc-exp-month'] ? out : null;\n  }\n  return { verdict: verdict, kinds: kinds, fill: fill, found: found, idOf: idOf, active: active, kindOf: kindOf };\n}";
}
