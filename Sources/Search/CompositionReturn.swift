// Return that ends a word still being composed (Chinese, Japanese input)
// is the input method's, not the page's (idea 1562).
//
// With Zhuyin, Pinyin or Kana, the characters are underlined until Return
// picks them. WebKit hands the page that Return as a keydown after the
// composition has already ended: `key` "Enter", `isComposing` false, and
// only `keyCode` 229 says the input method used it. Chrome's says
// `isComposing` true. Pages that check `isComposing` alone, as Threads'
// and Bilibili's comment boxes do, took the word's Return as "send" and
// posted half a comment. Safari does the same today.
//
// So in every frame, before the page's own scripts, a Return keydown with
// keyCode 229 (or still composing) goes no further than here, and nor does
// its keyup. Nothing is prevented: the input method has already put the
// word in, and the page simply never hears a Return it didn't get. Any
// other Return, and every other key, is the page's as before.
enum CompositionReturn {
    /// Every frame, in Search's world, before its document.
    static let script = """
    (function () {
      var swallowed = 0;
      function isReturn(e) {
        return e.key === 'Enter' || e.code === 'Enter' || e.code === 'NumpadEnter' || e.keyCode === 13;
      }
      addEventListener('keydown', function (e) {
        if (!isReturn(e) || !(e.isComposing || e.keyCode === 229)) { swallowed = 0; return; }
        swallowed = Date.now();
        e.stopImmediatePropagation();
      }, true);
      addEventListener('keyup', function (e) {
        if (!swallowed || !isReturn(e)) return;
        var recent = Date.now() - swallowed < 2000;
        swallowed = 0;
        if (recent) e.stopImmediatePropagation();
      }, true);
    })();
    """
}
