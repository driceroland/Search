namespace Search.Windows;

internal static class KeptScroll
{
    internal const string Script = """
        (function () {
          var kept = null;
          addEventListener('pagehide', function (e) {
            kept = e.persisted && history.scrollRestoration === 'manual'
              ? [window.scrollX, window.scrollY] : null;
          });
          addEventListener('pageshow', function (e) {
            var was = kept;
            kept = null;
            if (!e.persisted || !was || !(was[0] || was[1])) return;
            if (window.scrollX === 0 && window.scrollY === 0) window.scrollTo(was[0], was[1]);
          });
        })();
        """;
}
