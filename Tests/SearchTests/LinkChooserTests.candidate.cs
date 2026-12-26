// Generated from Tests/SearchTests/LinkChooserTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class LinkChooserTests
{
    private List<Space> spaces(List<string> names, Guid profile)
    {
        return names.map((__swiftArg1_0) => new Space(id: Guid.NewGuid(), name: __swiftArg1_0, colour: 0, profile: profile));
    }

    [global::Xunit.Fact]
    public void testDigitsByKeyCode()
    {
        ((Action)(() => { var __swiftActual2 = LinkChooser.digit(keyCode: 18); var __swiftExpected2 = 1; global::Xunit.Assert.Equal(__swiftExpected2, __swiftActual2); }))();
        ((Action)(() => { var __swiftActual3 = LinkChooser.digit(keyCode: 25); var __swiftExpected3 = 9; global::Xunit.Assert.Equal(__swiftExpected3, __swiftActual3); }))();
        ((Action)(() => { var __swiftActual4 = LinkChooser.digit(keyCode: 29); var __swiftExpected4 = 0; global::Xunit.Assert.Equal(__swiftExpected4, __swiftActual4); }))();
        ((Action)(() => { var __swiftActual5 = LinkChooser.digit(keyCode: 83); var __swiftExpected5 = 1; global::Xunit.Assert.Equal(__swiftExpected5, __swiftActual5); }))();
        ((Action)(() => { var __swiftActual6 = LinkChooser.digit(keyCode: 82); var __swiftExpected6 = 0; global::Xunit.Assert.Equal(__swiftExpected6, __swiftActual6); }))();
        global::Xunit.Assert.Null(LinkChooser.digit(keyCode: 49));
        global::Xunit.Assert.Null(LinkChooser.digit(keyCode: 0));
    }

    [global::Xunit.Fact]
    public void testPreselectsMemoryThenFront()
    {
        var list = rows("Home", "Work", "Mail");
        var memory = new[] { new LinkChooser.Choice(site: "github.com", space: list[2].space) };
        ((Action)(() => { var __swiftActual7 = LinkChooser.preselected(site: "github.com", rows: list, memory: memory, front: list[1].space); var __swiftExpected7 = 2; global::Xunit.Assert.Equal(__swiftExpected7, __swiftActual7); }))();
        ((Action)(() => { var __swiftActual8 = LinkChooser.preselected(site: "example.org", rows: list, memory: memory, front: list[1].space); var __swiftExpected8 = 1; global::Xunit.Assert.Equal(__swiftExpected8, __swiftActual8); }))();
        ((Action)(() => { var __swiftActual9 = LinkChooser.preselected(site: null, rows: list, memory: memory, front: null); var __swiftExpected9 = 0; global::Xunit.Assert.Equal(__swiftExpected9, __swiftActual9); }))();
        var gone = new[] { new LinkChooser.Choice(site: "github.com", space: Guid.NewGuid()) };
        ((Action)(() => { var __swiftActual10 = LinkChooser.preselected(site: "github.com", rows: list, memory: gone, front: list[1].space); var __swiftExpected10 = 1; global::Xunit.Assert.Equal(__swiftExpected10, __swiftActual10); }))();
    }

    [global::Xunit.Fact]
    public void testHiddenCountsUntilJustBeforeTheLink()
    {
        global::Xunit.Assert.True(Links.cameWhile(true, endedAgo: null));
        global::Xunit.Assert.True(Links.cameWhile(false, endedAgo: 0.04));
        global::Xunit.Assert.False(Links.cameWhile(false, endedAgo: 5));
        global::Xunit.Assert.False(Links.cameWhile(false, endedAgo: null));
    }

    [global::Xunit.Fact]
    public void testTitleNamesSenderWhenKnown()
    {
        ((Action)(() => { var __swiftActual11 = LinkChooser.title(sender: "Slack"); var __swiftExpected11 = "Open a link from Slack"; global::Xunit.Assert.Equal(__swiftExpected11, __swiftActual11); }))();
        ((Action)(() => { var __swiftActual12 = LinkChooser.title(sender: null); var __swiftExpected12 = "Open a link"; global::Xunit.Assert.Equal(__swiftExpected12, __swiftActual12); }))();
    }

    [global::Xunit.Fact]
    public void testQueueKeepsOrderAndSurvivesCancel()
    {
        var queue = new LinkChooser.Queue();
        global::Xunit.Assert.Null(queue.current);
        queue.add(url("https://a.example/"), sender: "Slack");
        queue.add(url("https://b.example/"), sender: null, pid: 42);
        queue.add(url("https://c.example/"), sender: "Mail");
        ((Action)(() => { var __swiftActual13 = queue.current?.url; var __swiftExpected13 = url("https://a.example/"); global::Xunit.Assert.Equal(__swiftExpected13, __swiftActual13); }))();
        ((Action)(() => { var __swiftActual14 = queue.current?.sender; var __swiftExpected14 = "Slack"; global::Xunit.Assert.Equal(__swiftExpected14, __swiftActual14); }))();
        ((Action)(() => { var __swiftActual15 = queue.behind; var __swiftExpected15 = 2; global::Xunit.Assert.Equal(__swiftExpected15, __swiftActual15); }))();
        queue.finishCurrent();
        ((Action)(() => { var __swiftActual16 = queue.current?.url; var __swiftExpected16 = url("https://b.example/"); global::Xunit.Assert.Equal(__swiftExpected16, __swiftActual16); }))();
        ((Action)(() => { var __swiftActual17 = queue.current?.pid; var __swiftExpected17 = 42; global::Xunit.Assert.Equal(__swiftExpected17, __swiftActual17); }))();
        queue.finishCurrent();
        ((Action)(() => { var __swiftActual18 = queue.current?.url; var __swiftExpected18 = url("https://c.example/"); global::Xunit.Assert.Equal(__swiftExpected18, __swiftActual18); }))();
        ((Action)(() => { var __swiftActual19 = queue.behind; var __swiftExpected19 = 0; global::Xunit.Assert.Equal(__swiftExpected19, __swiftActual19); }))();
        queue.finishCurrent();
        global::Xunit.Assert.Null(queue.current);
        ((Action)(() => { var __swiftActual20 = queue.behind; var __swiftExpected20 = 0; global::Xunit.Assert.Equal(__swiftExpected20, __swiftActual20); }))();
    }

    [global::Xunit.Fact]
    public void testAskIsOffByDefault()
    {
        global::Xunit.Assert.False(new Preferences().asksSpaceForLinks);
        global::Xunit.Assert.True(new Preferences().linkChoices.isEmpty);
    }
}
