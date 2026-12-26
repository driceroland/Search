// Generated from Tests/SearchTests/EngineSuggestTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class EngineSuggestTests
{
    [global::Xunit.Fact]
    public void testOpenSearchAnswersAreRead()
    {
        string google = "[\"coffee\",[\"coffee shop\",\"coffee shop nantes\",\"Coffee\",\"coffee pot\"],[],{\"google:suggestsubtypes\":[[512]]}]";
        ((Action)(() => { var __swiftActual1 = EngineSuggest.parse(new Data(google.utf8), asked: "coffee"); var __swiftExpected1 = new[] { "coffee shop", "coffee shop nantes", "coffee pot" }; global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1); }))();
        string plain = "[\"café\",[\"café\",\"café del mar\",\" café au lait \",\"café del mar\"]]";
        ((Action)(() => { var __swiftActual2 = EngineSuggest.parse(new Data(plain.utf8), asked: "Café "); var __swiftExpected2 = new[] { "café del mar", "café au lait" }; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
    }

    [global::Xunit.Fact]
    public void testAnswersAreCappedAtSix()
    {
        string many = "[\"a\",[\"a1\",\"a2\",\"a3\",\"a4\",\"a5\",\"a6\",\"a7\",\"a8\"]]";
        ((Action)(() => { var __swiftActual3 = EngineSuggest.parse(new Data(many.utf8), asked: "a").count; var __swiftExpected3 = 6; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
    }

    [global::Xunit.Fact]
    public void testPlainWordsAreSent()
    {
        foreach (var words in new[] { "coffee", "coffee shop near me", "café crème", "iphone 15 pro", "how to tie a tie", "what is node.js", "c++ tutorial", "東京 天気", "re: meeting notes", "10:30 train" })
        {
            global::Xunit.Assert.True((EngineSuggest.sendable(words)), words);
        }
    }

    [global::Xunit.Fact]
    public void testAddressesAreNeverSent()
    {
        foreach (var address in new[] { "https://example.com", "http://x", "example.com", "www.apple.com/mac", "localhost", "localhost:3000", "127.0.0.1", "192.168.1.1:8080", "[::1]:3000", "mailto:me@x.com", "javascript:alert(1)", "about:blank", "data:text/html,x", "file:///etc/hosts", "node.js", "a/b", "foo.bar", "ftp://files", "chrome-extension://abc" })
        {
            global::Xunit.Assert.False((EngineSuggest.sendable(address)), address);
        }
    }

    [global::Xunit.Fact]
    public void testPathsAreNeverSent()
    {
        foreach (var path in new[] { "/Users/drice/Documents/taxes.pdf", "~/Desktop", "./build.sh", "../secret", "C:\\Users\\x", "src/main.swift" })
        {
            global::Xunit.Assert.False((EngineSuggest.sendable(path)), path);
        }
    }

    [global::Xunit.Fact]
    public void testSecretsAndPersonalDetailsAreNeverSent()
    {
        foreach (var secret in new[] { "hunter2hunter2x", "sk-proj-4f9aX2kQ7", fakeToken, "AKIAIOSFODNN7EXAMPLE", "correcthorsebatterystaplecorrecthorse", "4111111111111111", "4111-1111-1111-1111", "my password is Tr0ub4dor&3xyzzy", "drice@officecommun.com", "write to me@example.org", "line one\nline two", new String(repeating: "word ", count: 17) })
        {
            global::Xunit.Assert.False((EngineSuggest.sendable(secret)), secret);
        }
    }

    [global::Xunit.Fact]
    public void testEmptyIsNeverSent()
    {
        foreach (var blank in new[] { "", " ", "\n", "\t " })
        {
            global::Xunit.Assert.False(EngineSuggest.sendable(blank));
        }
    }
}
