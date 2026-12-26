// Generated from Tests/SearchTests/ExtensionPageScriptTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class ExtensionPageScriptTests
{
    [global::Xunit.Fact]
    public void testEvaluation()
    {
        var token = new String(repeating: "a", count: 32);
        var plain = ExtensionPageScript.evaluation(source: "var x = 1;", expected: "https://www.youtube.com/watch?v=1", token: token);
        global::Xunit.Assert.True((plain.hasPrefix("(() => {\n  if (location.origin + location.pathname + location.search !== \"https://www.youtube.com/watch?v=1\") throw \"")), plain);
        global::Xunit.Assert.True(plain.contains("queueMicrotask"));
        global::Xunit.Assert.True(plain.hasSuffix("var x = 1;\n;void 0"));
        var strict = ExtensionPageScript.evaluation(source: "/* hi */\n'use strict'; var y;", expected: "https://a.b/", token: token);
        global::Xunit.Assert.True((strict.hasPrefix("\"use strict\";(() => {")), strict);
        var quoted = ExtensionPageScript.evaluation(source: "", expected: "https://a.b/?q=\"</script>\\", token: token);
        global::Xunit.Assert.True((quoted.contains("!== \"https://a.b/?q=\\\"</script>\\\\\")")), quoted);
    }
}
