"""Bind reviewed XCTest classes from the release tree to the Windows test project."""

import argparse
from pathlib import Path
import re

from tree_sitter import Language, Parser
import tree_sitter_swift

from swift_to_csharp import (
    Converter, Unsupported, child_of, children, csharp_string, identifier, lines_of_block, require, text,
)
from swift_transpile import read_blobs, swift_files
from windows_parity import BASELINE, ROOT


# A class must translate without diagnostics. A platform-specific test can be
# excluded by name only when another Windows test supplies that piece.
BINDINGS = {
    "Tests/SearchTests/AddressCommandTests.swift": ("FuzzyTests", set()),
    "Tests/SearchTests/FoldFlingTests.swift": ("FoldFlingTests", {"testAgainstTheScreenEdge"}),
    "Tests/SearchTests/FoldDwellTests.swift": ("FoldDwellTests", {"testAScreenBesideKeepsTheBand"}),
    "Tests/SearchTests/SnappySpacesTests.swift": ("SnappySpacesTests", {"testOffByDefaultAndFindableInMotionSettings"}),
    "Tests/SearchTests/FoldStaysPutTests.swift": ("FoldStaysPutTests", {"testTheSwitchIsInSettings"}),
    "Tests/SearchTests/WindowFieldColumnTests.swift": ("WindowFieldColumnTests", set()),
    "Tests/SearchTests/ArcIconTests.swift": ("ArcIconTests", set()),
    "Tests/SearchTests/TabRunWheelTests.swift": ("TabRunWheelTests", {"testTheRunsScrollViewMoves"}),
    "Tests/SearchTests/PointerLockTests.swift": ("PointerLockTests", set()),
    "Tests/SearchTests/ExtensionPinOrderTests.swift": ("ExtensionPinOrderTests", {
        "testADragMovesAndAClickPresses", "testASquareStillDragsAndTaps",
    }),
    "Tests/SearchTests/PopupGestureTests.swift": ("PopupGestureTests", {
        "testRelayReadsTheKeysHeldFromItsMessage", "testRelayReadsThePressAndItsLink",
        "testRelayNamesTheLinkUnderThePress", "testPopUndersRefuseOnlyAnotherSitesUnsizedTab",
        "testRelaySaysWhichKeysWereHeld", "testRelayIgnoresRepeatedKeysAndSyntheticEvents",
        "testFragmentJumpKeepsTheDocument",
    }),
    **{f"Tests/SearchTests/{name}Tests.swift": (f"{name}Tests", set()) for name in (
        "CrashCount", "FormRelayOrigin", "HTTPAuthPageHost", "OwnPageMetrics", "PasskeyPageOrigin",
        "TopRowStill", "Unread", "WheelZoom", "FoldTitle", "SiteSearch", "Markdown",
        "AlertCall", "ColumnWindow", "DownloadFlight", "EngineSuggest", "FindReturn",
        "FullScreenTitle", "KeywordAddress", "PanelOwnSites", "PinDouble", "SidePanelToolbar", "SleepPace",
        "BlockedPopups", "DevMode", "EmailTypo", "HomeFieldTuning", "LinkChooser", "NarrowStrip", "PinCarried", "SiteStyles",
        "SpaceButtonsDrag", "SpaceRoutes", "SpaceWheel", "TidyTitles", "Webmail",
    )},
}
# These fixtures mix portable cases with AppKit/WebKit setup and helpers. Select
# real release methods by name so an unported case can never become an empty fact.
PORTABLE_METHODS = {
    "BlockedPopupsTests": {
        "testOnlyWebAddressesCanBeOpened", "testSiteIsTheRegistrableDomainOfAWebPage",
        "testAllowedSiteOnlyForItsOwnPageAndSameSiteFrames", "testListKeepsAFewOncePerAddress",
        "testSpentOnlyAfterTheInteractionHadItsWindow", "testMiddlePressGrantsOneWindowBehind",
    },
    "DevModeTests": {
        "mode", "testLocalHosts", "testOnByItselfForLocalSitesOnly", "testChoicesKeptPerSiteAndDroppedWhenDefault",
        "testPrivateTabsKeepNothing", "testCacheOffPerSite",
    },
    "EmailTypoTests": {
        "testTyposGiveTheAddressTheyWereMeantToBe", "testRealAddressesGiveNothing",
        "testTheLineShowsOnceThenTheAddressGoesAsTyped",
    },
    "EngineSuggestTests": {
        "fakeToken", "testOpenSearchAnswersAreRead", "testAnswersAreCappedAtSix",
        "testAnythingElseIsNothing", "testPlainWordsAreSent", "testAddressesAreNeverSent",
        "testPathsAreNeverSent", "testSecretsAndPersonalDetailsAreNeverSent", "testEmptyIsNeverSent",
    },
    "FullScreenTitleTests": {"testTheLabelIsThePagesTitleOrItsSite"},
    "HomeFieldTuningTests": {
        "testOlderTuningKeepsTheUsualField", "testFieldTuningRoundTrips", "testUnknownFieldSizeKeepsTheOtherSettings",
        "testFieldSizeScales", "testUpperLargeLayoutUsesTheScaledHeightAndWidth",
    },
    "LinkChooserTests": {
        "url", "testRememberedMovesToFrontAndCaps", "testTitleNamesSenderWhenKnown", "testPrunedDropsGoneSpaces",
        "testQueueKeepsOrderAndSurvivesCancel", "testAskIsOffByDefault", "testLinkChoicesRoundTrip",
        "testClearingAProfileDropsItsChoices",
    },
    "NarrowStripTests": {"testTheEdgeHeldNarrowsAtTheLineAndBack"},
    "PinCarriedTests": {"cells", "testStaysInItsCellUntilNearerAnother", "testDownIntoAWiderRowLandsByCentre"},
    "PanelOwnSitesTests": {
        "deepSeek", "testKeepingAddsOncePerSiteAndOnlyTheWeb", "testTheNameIsTheTitleElseTheSiteAndShort",
        "testKeptAcrossLaunchesAndNoneByDefault", "testANameReadsAsOneLineAndTheAddressKeepsNoPassword",
    },
    "PinDoubleTests": {
        "testFromAnotherSquareAWanderedPinGoesHome", "testFromAnotherSquareAPinAtHomeIsOnlyPicked",
        "testOnTheSquareYouAreOnItGoesHomeOrToItsLetter", "testOnlyADoubleClick",
    },
    "SidePanelToolbarTests": {"testTheFieldGoesOnlyToTheWeb", "testTheFieldOffersTheAddressThatArrived"},
    "SiteStylesTests": {"testASiteIsItsHostWithoutWww"},
    "SpaceRoutesTests": {
        "url", "work", "home", "spaces", "testSitesAsTyped", "testSiteOfAnAddressIsWebOnly",
        "testSubdomainsMatchAndTheMostSpecificWins", "testLocalHostsMatchExactly",
        "testOffSpacesOffAndGoneSpacesSendNothing", "testEverythingElseFromOtherAppsGoesToTheChosenSpace",
    },
    "SpaceWheelTests": {
        "run", "turn", "testEachNotchIsOneStepTurnedSteadily", "testAcceleratedNotchesStillOneStepEach",
        "testTurningBackStepsBackAtOnce", "testAFlickedFreeWheelIsPaced", "testOneNotchAfterARestIsOneStep",
        "testSmoothedNotchIsOneStep", "testSmoothedNudgeShortOfANotchIsNothing", "testSmoothedBigStepIsStillOneStep",
        "testSmoothedWobbleTheOtherWayStartsAfresh", "testTrackpadIsNotAWheel", "testPenPanIsOneSpaceADrag",
    },
    "TidyTitlesTests": {"long", "testTheAnswerIsCleanedToOneShortLine", "testTheModelIsToldWhereAPageIsOnTheWebOnly"},
}
PORTABLE_CALLS = {
    "AlertCallTests": {"Dialogs.stopsCall": "Dialogs.stopsCall"},
    "BlockedPopupsTests": {
        "BlockedPopups.openable": "BlockedPopups.Openable",
        "gesture.spent": "gesture.Spent", "claimed.claim": "claimed.Claim", "claimed.spent": "claimed.Spent",
    },
    "ColumnWindowTests": {"SideBar.drawingWindow": "SideBar.drawingWindow"},
    "DevModeTests": {"DevMode.isLocal": "DevMode.IsLocal", "mode.skipsCache": "mode.SkipsCache"},
    "EngineSuggestTests": {"EngineSuggest.parse": "EngineSuggest.Parse", "EngineSuggest.sendable": "EngineSuggest.Sendable"},
    "FullScreenTitleTests": {"FullScreenTitle.label": "FullScreenTitle.label"},
    "KeywordAddressTests": {"Keyword.address": "Keyword.Address", "Keyword.problem": "Keyword.Problem"},
    "LinkChooserTests": {
        "LinkChooser.Choice": "new LinkChooser.Choice", "LinkChooser.remembered": "LinkChooser.Remembered",
        "LinkChooser.title": "LinkChooser.Title", "LinkChooser.pruned": "LinkChooser.Pruned",
        "LinkChooser.cleared": "LinkChooser.Cleared", "queue.add": "queue.Add", "queue.finishCurrent": "queue.FinishCurrent",
    },
    "PinCarriedTests": {"CGRect": "new PinCell"},
    "PinDoubleTests": {"PinDouble.goesHome": "PinIconHome.GoesHome"},
    "SidePanelToolbarTests": {"SidePanelToolbar.target": "WebPanelSites.Target", "SidePanelToolbar.editable": "WebPanelSites.Editable"},
    "SiteStylesTests": {"SiteStyles.host": "SiteStyles.Host"},
    "SpaceButtonsDragTests": {
        "SpaceButtons.target": "SpaceButtons.Target", "SpaceButtons.slots": "SpaceButtons.Slots",
        "SpaceButtons.sizes": "SpaceButtons.Sizes",
    },
    "SpaceRoutesTests": {"SpaceRoutes.site": "SpaceRoutes.Site", "SpaceRoutes.match": "SpaceRoutes.Match"},
    "TidyTitlesTests": {"TidyTitles.clean": "TidyTitles.Clean", "TidyTitles.place": "TidyTitles.Place"},
}
RELEASE_MEMBERS = {
    "BlockedPopupsTests": {"middle": "Middle", "lastPathComponent": "Segments.LastOrDefault()"},
    "HomeFieldTuningTests": {"intensity": "Intensity", "fieldPosition": "FieldPosition", "fieldSize": "FieldSize",
                            "fieldClarity": "FieldClarity", "solid": "Solid", "width": "Width", "top": "Top",
                            "bottom": "Bottom", "height": "Height"},
    "LinkChooserTests": {"count": "Count", "site": "Site", "space": "Space", "sender": "Sender", "behind": "Behind",
                         "current": "Current", "url": "Url", "pid": "Pid", "asksSpaceForLinks": "AsksSpaceForLinks",
                         "linkChoices": "LinkChoices"},
    "SpaceButtonsDragTests": {"id": "Id"},
    "SpaceRoutesTests": {"id": "Id", "space": "Space"},
    "SpaceWheelTests": {"count": "Length"},
    "TidyTitlesTests": {"count": "Length", "longest": "Longest"},
    "WebmailTests": {"to": "To", "cc": "Cc", "bcc": "Bcc", "subject": "Subject", "body": "Body",
                     "absoluteString": "AbsoluteUri", "maxRecipients": "MaxRecipients", "maxLength": "MaxLength",
                     "keys": "Keys", "count": "Count"},
}
PORTABLE_ACTOR_FIXTURES = {
    "NarrowStripTests", "SpaceButtonsDragTests",
}
PARSER = Parser(Language(tree_sitter_swift.language()))
MARKER = "// <auto-generated> scripts/windows_regressions.py"


def navigation(node):
    """Return the receiver, optional access operator, and member name."""
    receiver = require(node, "target")
    suffix = require(node, "suffix")
    operator = node.text[receiver.end_byte - node.start_byte:suffix.start_byte - node.start_byte].decode()
    return receiver, operator, text(require(suffix, "suffix"))


def call_arguments(suffix):
    arguments = children(suffix)
    if len(arguments) != 1 or arguments[0].type != "value_arguments" or arguments[0].children[0].type != "(":
        return None
    items = children(arguments[0])
    return ([require(item, "value") for item in items],
            [text(label) if (label := item.child_by_field_name("name")) else None for item in items])


def row_window(converter, node, context):
    start = converter.expression(require(node, "start"), context)
    end = converter.expression(require(node, "end"), context)
    return f"(lowerBound: (long){start}, upperBound: (long){end})"


class WindowsTests(Converter):
    def __init__(self, fixture, excluded):
        super().__init__()
        self.fixture = fixture
        self.excluded = excluded
        self.seen = set()

    def member(self, node, context, static=False):
        if node.type == "function_declaration":
            name = text(require(node, "name"))
            if name in self.excluded:
                self.seen.add(name)
                return []
        lines = super().member(node, context, static)
        if lines[:1] == ["[global::Xunit.Fact]"] and lines[2:] == ["{", "}"]:
            raise Unsupported(node, "XCTest method emitted no statements")
        return lines

    def statement(self, node, context):
        fixture = context.type_name
        source = text(node)
        if fixture == "DevModeTests":
            # The Windows model takes a preference provider. The release
            # suite and the per-method preference object serve the same scope.
            if source in {r'let suite = "devmode.tests.\(UUID().uuidString)"',
                          'addTeardownBlock { store.removePersistentDomain(forName: suite) }'}:
                return []
            if source == "let store = UserDefaults(suiteName: suite)!":
                return ["var store = new Preferences();"]
            if source == "mode.localOverride = local":
                return ["store.DeveloperLocal = local;"]
            if node.type == "property_declaration":
                pattern = require(node, "name")
                parts = children(pattern)
                if parts and all(part.type == "pattern" for part in parts):
                    names = [identifier(children(part)[0]) if text(part) != "_" else "_" for part in parts]
                    return [f"var ({', '.join(names)}) = {self.expression(require(node, 'value'), context)};"]
        if fixture == "HomeFieldTuningTests" and node.type == "assignment":
            field = children(require(node, "target"))[0]
            receiver, _, member = navigation(field)
            if text(receiver) == "tuning" and member in RELEASE_MEMBERS[fixture]:
                value = self.expression(require(node, "result"), context)
                return [f"tuning = tuning with {{ {RELEASE_MEMBERS[fixture][member]} = {value} }};"]
        if fixture == "LinkChooserTests":
            if source == "prefs.linkChoices = choices":
                return ["prefs.LinkChoices = choices.ToList();"]
            if source == "prefs.linkChoices = []":
                return ["prefs.LinkChoices.Clear();"]
            if node.type == "property_declaration":
                names = node.children_by_field_name("name")
                values = node.children_by_field_name("value")
                if len(names) > 1 and len(names) == len(values) and all(text(v) == "UUID()" for v in values):
                    return [f"var {identifier(require(n, 'bound_identifier'))} = Guid.NewGuid();" for n in names]
        if fixture == "BlockedPopupsTests":
            if source == "var list: [BlockedPopup] = []":
                return ["var list = new BlockedPopups();"]
            if node.type == "assignment" and re.fullmatch(r'list = BlockedPopups\.noting\(.*?, in: list\) \?\? list', source):
                result = require(node, "result")
                call = require(result, "value")
                raw, _ = call_arguments(children(call)[1])
                return [f"list.Note({self.expression(raw[0], context)});"]
            if source == "let blank = BlockedPopups.noting(nil, in: [])!":
                return ["var blank = new BlockedPopups();", "global::Xunit.Assert.True(blank.Note(null));"]
        if context.type_name == "PanelOwnSitesTests":
            result = self.panel_statement(node, context)
            if result is not None:
                return result
        if context.type_name == "DownloadFlightTests":
            # A fresh Windows Preferences instance supplies the default.
            if text(node) in {'let suite = "DownloadFlightTests.\\(UUID().uuidString)"',
                              'let store = UserDefaults(suiteName: suite)!'}:
                return []
        if node.type == "for_statement":
            item = require(node, "item")
            parts = children(item)
            if annotation := child_of(node, "type_annotation"):
                name = identifier(require(item, "bound_identifier"))
                typ = self.type_of(require(annotation, "name"))
                collection = self.expression(require(node, "collection"), context, f"{typ}[]")
                return [f"foreach (var {name} in {collection})",
                        *lines_of_block(self.statements(child_of(node, "statements"), context.fork()))]
            if parts and all(part.type == "pattern" for part in parts) and len(parts) == 2:
                names = [identifier(children(part)[0]) for part in parts]
                collection = self.expression(require(node, "collection"), context)
                return [f"foreach (var ({', '.join(names)}) in {collection})",
                        *lines_of_block(self.statements(child_of(node, "statements"), context.fork()))]
        if node.type == "property_declaration":
            names = node.children_by_field_name("name")
            values = node.children_by_field_name("value")
            if len(names) > 1 and len(names) == len(values) and all(v.type == "line_string_literal" for v in values):
                return [f"var {identifier(require(n, 'bound_identifier'))} = {self.expression(v, context)};"
                        for n, v in zip(names, values)]
            if not values and len(names) == 1:
                name, typ, _, _ = self.field_info(node)
                if typ.endswith("?"):
                    return [f"{typ} {name} = null;"]
        return super().statement(node, context)

    def panel_statement(self, node, context):
        if text(node) == "let prefs = Preferences()":
            return ['var store = new Store(Path.Combine(Path.GetTempPath(), "search-panel-" + Guid.NewGuid()));']
        if text(node) == "let saved = prefs.panelOwnSites":
            return []
        if node.type == "assignment" and text(require(node, "target")) == "prefs.panelOwnSites":
            value = require(node, "result")
            if text(value) == "saved":
                return ["if (Directory.Exists(store.DirectoryPath)) Directory.Delete(store.DirectoryPath, recursive: true);"]
            if value.type != "array_literal":
                raise Unsupported(value, "Panel membership setup requires an array literal")
            return ['store.Write("library", new Library { OwnPanelSites = ['
                    + ", ".join(self.expression(item, context) for item in value.children_by_field_name("element"))
                    + "] });"]
        # Windows returns a new site for the caller to append, while Swift
        # returns the updated list. Call the same Keep API the WPF menu uses.
        if node.type not in {"property_declaration", "assignment"}:
            return None
        value = node.child_by_field_name("value" if node.type == "property_declaration" else "result")
        if value is None or value.type != "call_expression":
            return None
        function, suffix = children(value)
        if text(function) != "PanelSites.keeping":
            return None
        raw, labels = call_arguments(suffix)
        if labels != [None, "title", "in"]:
            raise Unsupported(value, "Unexpected PanelSites.keeping arguments")
        collection = text(raw[2])
        declaration = node.type == "property_declaration"
        name = self.field_info(node)[0] if declaration else self.expression(require(node, "target"), context)
        lines = []
        if declaration and collection == "[]":
            lines.append(f"var {name} = new List<WebPanelSite>();")
        elif declaration or collection != name:
            raise Unsupported(node, "Panel membership conversion requires an empty initializer or the existing list")
        address, title = [self.expression(value, context) for value in raw[:2]]
        self.local_index += 1
        local = f"__swiftSite{self.local_index}"
        lines.extend([f"if (WebPanelSites.Keep({address}.AbsoluteUri, {title}, {name}) is {{ }} {local})",
                      *lines_of_block([f"{name}.Add({local});"])])
        return lines

    def assertion(self, node, name, values):
        if name == "XCTAssertEqual" and len(values) == 3 and values[2][0] is None:
            if self.fixture in {"EmailTypoTests", "NarrowStripTests", "SpaceRoutesTests"}:
                actual, expected, message = [value for _, value in values]
                self.local_index += 1
                first, second = f"__swiftActual{self.local_index}", f"__swiftExpected{self.local_index}"
                return (f"((Action)(() => {{ var {first} = {actual}; var {second} = {expected}; "
                        f"global::Xunit.Assert.True({first} == {second}, "
                        f"$\"Expected {{{second}}}, got {{{first}}}. \" + {message}); }}))()")
        if self.fixture == "WebmailTests" and name == "XCTAssertEqual" and len(values) == 2:
            actual, expected = [value for _, value in values]
            if actual.startswith("MailDraft.Parse(") and expected.startswith("new MailDraft("):
                self.local_index += 1
                first, second = f"__swiftActual{self.local_index}", f"__swiftExpected{self.local_index}"
                return (f"((Action)(() => {{ var {first} = {actual}; var {second} = {expected}; "
                        f"global::Xunit.Assert.Equivalent({second}, {first}, strict: true); }}))()")
        if (self.fixture in {"PanelOwnSitesTests", "EngineSuggestTests"} and name == "XCTAssertEqual"
                and len(values) == 3 and values[2][0] is None):
            actual, expected, message = [value for _, value in values]
            if expected.startswith("Array.Empty<"):
                return f"global::Xunit.Assert.True({actual}.SequenceEqual({expected}), {message})"
            # xUnit equality has no message overload. Keep XCTest's message
            # for scalar comparisons, and evaluate actual before expected.
            if actual == "own.Count":
                self.local_index += 1
                first, second = f"__swiftActual{self.local_index}", f"__swiftExpected{self.local_index}"
                return (f"((Action)(() => {{ var {first} = {actual}; var {second} = {expected}; "
                        f"global::Xunit.Assert.True(Equals({first}, {second}), "
                        f"$\"Expected {{{second}}}, got {{{first}}}. \" + {message}); }}))()")
        if name == "XCTAssertTrue" and len(values) == 1:
            for predicate in ("StartsWith", "EndsWith"):
                receiver, separator, argument = values[0][1].rpartition(f".{predicate}(")
                if separator and argument.endswith(", StringComparison.Ordinal)"):
                    expected = argument.removesuffix(", StringComparison.Ordinal)")
                    return f"global::Xunit.Assert.{predicate}({expected}, {receiver}, StringComparison.Ordinal)"
        if name in {"XCTAssertLessThan", "XCTAssertLessThanOrEqual", "XCTAssertGreaterThan", "XCTAssertGreaterThanOrEqual"} and len(values) in {2, 3}:
            op = {"XCTAssertLessThan": "<", "XCTAssertLessThanOrEqual": "<=", "XCTAssertGreaterThan": ">",
                  "XCTAssertGreaterThanOrEqual": ">="}[name]
            note = ", " + values[2][1] if len(values) == 3 else ""
            return f"global::Xunit.Assert.True({values[0][1]} {op} {values[1][1]}{note})"
        if name == "XCTAssertNotEqual" and len(values) == 2:
            return "global::Xunit.Assert.NotEqual(" + ", ".join(value for _, value in values) + ")"
        return super().assertion(node, name, values)

    def type_of(self, node):
        if text(node) == "Range<Int>":
            return "(long lowerBound, long upperBound)"
        if self.fixture == "SpaceWheelTests":
            if text(node) == "TimeInterval":
                return "double"
            if text(node) == "[(CGFloat, TimeInterval)]":
                return "(double, double)[]"
            if text(node) == "[Int]":
                return "long[]"
        if self.fixture == "DevModeTests" and text(node) == "UserDefaults":
            return "Preferences"
        if self.fixture == "SpaceRoutesTests" and text(node) in {"Space", "[UUID: Space]"}:
            return {"Space": "Workspace", "[UUID: Space]": "Workspace[]"}[text(node)]
        if text(node) == "NSEvent.ModifierFlags":
            return "bool"
        if text(node) == "NSEvent?":
            return "bool?"
        if text(node) == "NSEvent.Phase":
            return "bool"
        if text(node) == "NSPoint":
            return "Fold.Pointer"
        return super().type_of(node)

    def literal_type(self, node):
        if node and node.type == "postfix_expression" and text(require(node, "operation")) == "!":
            inferred = self.literal_type(require(node, "target"))
            if inferred == "Uri?":
                return "Uri"
        if node and node.type == "call_expression" and text(children(node)[0]) == "URL":
            return "Uri?"
        if node and node.type == "call_expression" and text(children(node)[0]) == "SearchSite":
            return "SearchSite"
        if node and node.type == "call_expression" and text(children(node)[0]) == "CGSize":
            return "Fold.Bounds"
        if node and node.type == "call_expression" and text(children(node)[0]) == "CGPoint":
            return "(double X, double Y)"
        if node and node.type == "additive_expression":
            lhs, rhs = require(node, "lhs"), require(node, "rhs")
            if self.literal_type(lhs) == self.literal_type(rhs) == "string":
                return "string"
        if self.fixture == "SpaceRoutesTests" and node and node.type == "call_expression" and text(children(node)[0]) == "Space":
            return "Workspace"
        if self.fixture == "PinCarriedTests" and node and node.type == "array_literal":
            elements = node.children_by_field_name("element")
            if elements and all(item.type == "call_expression" and text(children(item)[0]) == "CGRect" for item in elements):
                return "PinCell[]"
        return super().literal_type(node)

    def expression(self, node, context, target_type=""):
        source = text(node)
        fixture = context.type_name
        if node.type == "array_literal" and target_type.endswith("[]"):
            items = node.children_by_field_name("element")
            return f"new {target_type} {{ " + ", ".join(self.expression(item, context) for item in items) + " }"
        if fixture == "EmailTypoTests" and node.type == "dictionary_literal":
            return super().expression(node, context, "Dictionary<string, string>")
        if fixture == "DevModeTests":
            if node.type == "dictionary_literal":
                return super().expression(node, context, "Dictionary<string, bool>")
            access = {
                'store.dictionary(forKey: DevMode.sitesKey) as? [String: Bool]': "store.DeveloperSites",
                'store.dictionary(forKey: DevMode.sitesKey)?["localhost"] as? Bool':
                    '(store.DeveloperSites?.TryGetValue("localhost", out var localChoice) == true ? (bool?)localChoice : null)',
                'store.object(forKey: DevMode.sitesKey)': "store.DeveloperSites",
            }
            if source in access:
                return access[source]
        if fixture == "LinkChooserTests":
            if source == "Preferences().linkChoices":
                return ("System.Text.Json.JsonSerializer.Deserialize<Preferences>("
                        "System.Text.Json.JsonSerializer.Serialize(prefs))!.LinkChoices")
            if source == "Preferences().linkChoices.isEmpty":
                return "new Preferences().LinkChoices.Count == 0"
            if source in {"many.first", "many.last"}:
                return "many." + ("FirstOrDefault()" if source.endswith("first") else "LastOrDefault()")
        if fixture in {"SpaceRoutesTests", "SpaceButtonsDragTests"} and node.type == "dictionary_literal":
            if fixture == "SpaceRoutesTests":
                # Swift keys these workspaces by ID, Windows takes the list
                # and looks up the same Workspace.Id values.
                keys = node.children_by_field_name("key")
                values = node.children_by_field_name("value")
                if not values or any(text(key) != text(value) + ".id" for key, value in zip(keys, values)):
                    raise Unsupported(node, "Windows routing requires each workspace's own ID as its key")
                return "new[] { " + ", ".join(self.expression(value, context) for value in values) + " }"
            return super().expression(node, context, "Dictionary<Guid, double>")
        if fixture == "SpaceWheelTests":
            if source == "[]":
                return "Array.Empty<long>()"
            if source in {".began", ".changed", ".ended", ".mayBegin"}:
                return "true"
            if node.type == "additive_expression" and source.startswith("turn(") and "+ (turn(" in source:
                left, right = require(node, "lhs"), require(node, "rhs")
                value = require(right, "value")
                return f"{self.expression(left, context)}.Concat({self.expression(value, context)}).ToArray()"
            if source == "0..<count":
                return "Enumerable.Range(0, checked((int)count))"
            if node.type == "navigation_expression":
                receiver, _, member = navigation(node)
                if member in {"0", "1"}:
                    return self.expression(receiver, context) + f".Item{int(member) + 1}"
        if fixture == "HomeFieldTuningTests":
            cases = {".centre": "FieldPosition.Centre", ".upper": "FieldPosition.Upper",
                     ".medium": "FieldSize.Medium", ".large": "FieldSize.Large"}
            if source in cases:
                return cases[source]
            if match := re.fullmatch(r"FieldSize\.(small|medium|large)\.scale", source):
                return f"new HomeTuning {{ FieldSize = FieldSize.{match[1].title()} }}.Scale"
            if source == "tuning.text":
                return "System.Text.Json.JsonSerializer.Serialize(tuning)"
        if fixture == "BlockedPopupsTests":
            if source == "list":
                return "list.Requests"
            if source == "blank.count":
                return "blank.Requests.Count"
            if source == "blank[0].url":
                return "blank.Requests[0]"
            if source == "$0.url":
                return super().expression(require(node, "target"), context)
            if source == "[]":
                return "Array.Empty<string>()"
            if target_type == "HashSet<string>" and node.type == "array_literal":
                items = [self.expression(value, context) for value in node.children_by_field_name("element")]
                return "new HashSet<string> { " + ", ".join(items) + " }"
        if fixture == "TidyTitlesTests" and source == "cut.count":
            return "new System.Globalization.StringInfo(cut).LengthInTextElements"
        if fixture == "WebmailTests":
            if source == 'URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems ?? []':
                return ('(url ?? throw new global::Xunit.Sdk.XunitException("Expected a value.")).Query.TrimStart(\'?\')'
                        '.Split(\'&\', StringSplitOptions.RemoveEmptyEntries).Select(field => field.Split(\'=\', 2))'
                        '.Select(parts => (name: Uri.UnescapeDataString(parts[0]), '
                        'value: parts.Length == 2 ? Uri.UnescapeDataString(parts[1]) : ""))')
            if source == 'URLComponents(url: url, resolvingAgainstBaseURL: false)!.percentEncodedFragment!.dropFirst("mailto=".count).removingPercentEncoding!':
                return 'Uri.UnescapeDataString(url.Fragment[(1 + "mailto=".Length)..])'
            if source == "[:]":
                return "new Dictionary<string, string>()"
            if source == "[]":
                return "Array.Empty<string>()"
            if match := re.fullmatch(r"(?:Webmail)?\.(gmail|outlook|fastmail|proton|none)", source):
                return "Webmail." + ("WindowsDefault" if match[1] == "none" else match[1].title())
            if source == 'url!.fragment':
                return '(url!.Fragment.Length == 0 ? null : url.Fragment)'
            if source == "url.absoluteString.utf8.count":
                return "System.Text.Encoding.UTF8.GetByteCount(url.AbsoluteUri)"
            if source == "mail.rawValue":
                return "mail.ToString().ToLowerInvariant()"
        if node.type == "navigation_expression" and fixture in RELEASE_MEMBERS:
            receiver, operator, member = navigation(node)
            if mapped := RELEASE_MEMBERS[fixture].get(member):
                return self.expression(receiver, context) + operator + "." + mapped
        if node.type == "postfix_expression" and text(require(node, "operation")) == "!":
            operand = require(node, "target")
            if self.literal_type(operand) == "Uri?" or fixture == "WebmailTests":
                return self.assertion(node, "XCTUnwrap", [(None, self.expression(operand, context))])
        if source == "[]":
            empty_types = {"AlertCallTests": "int", "EngineSuggestTests": "string",
                           "KeywordAddressTests": "KeyValuePair<string, string>",
                           "PanelOwnSitesTests": "WebPanelSite"}
            if context.type_name == "FindReturnTests":
                return "false"
            if element := empty_types.get(context.type_name):
                return f"Array.Empty<{element}>()"
        if context.type_name == "FindReturnTests" and source == ".shift":
            return "true"
        if context.type_name == "ColumnWindowTests":
            if source == "window.count":
                return "(window.upperBound - window.lowerBound)"
            if node.type == "range_expression" and "..<" in source:
                return row_window(self, node, context)
            if node.type == "additive_expression" and source.startswith("Array("):
                left = self.expression(require(node, "lhs"), context)
                right = self.expression(require(node, "rhs"), context)
                return f"{left}.Concat({right})"
        if context.type_name == "PanelOwnSitesTests":
            if source == "kept.first?.url.absoluteString":
                return "kept.FirstOrDefault()?.Url"
            if source == "long.count":
                return "new System.Globalization.StringInfo(@long).LengthInTextElements"
            if source == "own.count":
                return "own.Count"
            if source == "Preferences().panelOwnSites":
                return 'store.Read("library", () => new Library()).OwnPanelSites'
        if context.type_name == "DownloadFlightTests":
            if source in {".infinity", "-.infinity"}:
                return "double." + ("NegativeInfinity" if source.startswith("-") else "PositiveInfinity")
            if node.type == "navigation_expression":
                receiver, _, member = navigation(node)
                if member in {"x", "y", "lift", "roof", "landing", "fadeIn"}:
                    return self.expression(receiver, context) + "." + member[0].upper() + member[1:]
        if context.type_name == "SleepPaceTests":
            cases = {".later": "SleepPace.Later", ".normal": "SleepPace.Normal", ".sooner": "SleepPace.Sooner"}
            if source in cases:
                return cases[source]
            if node.type == "navigation_expression" and source.endswith(".wait"):
                receiver, _, _ = navigation(node)
                pace = cases.get("." + text(receiver).split(".")[-1], text(receiver))
                return f"Sleep.Wait(new Preferences {{ SleepAfterMinutes = (int){pace} }}, false).TotalSeconds"
        if context.type_name in {"SidePanelToolbarTests", "EngineSuggestTests"} and node.type == "navigation_expression":
            receiver, operator, member = navigation(node)
            # Uri.AbsoluteUri adds a slash to a bare host. Swift's URL
            # preserves the spelling, which matters in these assertions.
            property_name = {"absoluteString": "OriginalString", "count": "Count"}.get(member)
            if property_name:
                return self.expression(receiver, context) + operator + "." + property_name
        if (context.type_name == "EngineSuggestTests" and node.type == "raw_string_literal"
                and source.startswith('#"') and (interpolations := node.children_by_field_name("interpolation"))):
            parts = []
            offset = 2
            for item in interpolations:
                start = item.start_byte - node.start_byte
                parts.append(csharp_string(node.text[offset:start].decode("utf-8")))
                parts.append(self.expression(require(require(item, "interpolation"), "value"), context))
                offset = item.end_byte - node.start_byte
            parts.append(csharp_string(node.text[offset:-2].decode("utf-8")))
            return "(" + " + ".join(parts) + ")"
        if context.type_name == "MarkdownTests" and node.type == "navigation_expression":
            field = text(require(require(node, "suffix"), "suffix"))
            if field in {"html", "title"}:
                return self.expression(require(node, "target"), context) + "." + field.title()
        if context.type_name == "ExtensionPinOrderTests" and text(node) == "[]":
            return "Array.Empty<string>()"
        if context.type_name == "SiteSearchTests" and node.type == "navigation_expression":
            access = {"site.name": "site.Name", "site.host": "site.Host", "site.template": "site.Template",
                      "site.aliases": "site.Aliases", "keyword.template": "keyword.Value"}
            if text(node) in access:
                return access[text(node)]
        if node.type == "range_expression" and re.fullmatch(r"-?[0-9]+(\.\.\.|\.\.<)-?[0-9]+", text(node)):
            start = int(text(require(node, "start")))
            end = int(text(require(node, "end"))) + int("..." in text(node))
            if -(2**31) <= start <= end <= 2**31 - 1 and end - start <= 2**31 - 1:
                return f"Enumerable.Range({start}, {end - start})"
        if context.type_name == "TabRunWheelTests":
            if text(node) == "[]":
                return "false"
            if text(node) in {".began", ".changed"}:
                return "true"
        if node.type == "navigation_expression":
            if text(node) == "Metrics.fieldWidth":
                return "Omnibox.FieldWidth"
            if text(node) == "count.gaveUp" and context.type_name == "CrashCountTests":
                return "count.GaveUp"
            if text(node) == "gesture.behind" and context.type_name == "PopupGestureTests":
                return "gesture.Behind"
            target = require(node, "target")
            suffix = text(require(require(node, "suffix"), "suffix"))
            if suffix in {"decomposedStringWithCanonicalMapping", "precomposedStringWithCanonicalMapping"}:
                form = "FormD" if suffix.startswith("decomposed") else "FormC"
                return self.expression(target, context) + f".Normalize(System.Text.NormalizationForm.{form})"
            if context.type_name == "FoldDwellTests" and suffix in {"trueEdge", "hiddenEdge", "screenEdge", "dwell"}:
                return self.expression(target, context) + "." + suffix[0].upper() + suffix[1:]
            if context.type_name == "FoldFlingTests" and suffix in {"width", "height", "x", "y", "overshoot", "edge"}:
                return self.expression(target, context) + "." + suffix.capitalize()
        return super().expression(node, context, target_type)

    def call(self, node, context):
        if len(children(node)) != 2:
            return super().call(node, context)
        target, suffix = children(node)
        name = text(target)
        contents = children(suffix)
        arguments = call_arguments(suffix)
        fixture = context.type_name
        if target.type == "navigation_expression" and len(contents) == 1 and contents[0].type == "lambda_literal":
            method = {"filter": "Where", "allSatisfy": "All"}.get(name.split(".")[-1])
            if fixture in {"SpaceWheelTests", "SpaceButtonsDragTests"} and method:
                receiver = self.expression(require(target, "target"), context)
                return f"{receiver}.{method}({self.expression(contents[0], context)})" + (".ToArray()" if method == "Where" else "")
        if fixture == "WebmailTests" and contents and contents[0].children[0].type == "[":
            index = require(children(contents[0])[0], "value")
            receiver, key = self.expression(target, context), self.expression(index, context)
            return f"{receiver}[{key}]" if text(target) == "out" else f"{receiver}.GetValueOrDefault({key})"
        if fixture == "LinkChooserTests" and text(suffix) == "[1]" and name == "list":
            return "list[1]"
        if fixture == "SpaceButtonsDragTests" and name == "spaces" and text(suffix) == "[0]":
            return "spaces[0]"
        if fixture == "WebmailTests" and name.endswith(".joined") and len(parts := children(target)) == 2:
            raw, labels = arguments
            if labels == ["separator"]:
                return f"string.Join({self.expression(raw[0], context)}, {self.expression(parts[0], context)})"
        if arguments is not None:
            raw, labels = arguments
            if fixture == "EmailTypoTests" and name in {"EmailTypo.suggestion", "EmailTypo.hold"}:
                values = [self.expression(value, context) for value in raw]
                if labels == ["for"]:
                    values.append("null")
                return f"OptIn.SuggestEmail({', '.join(values)})"
            if fixture == "DevModeTests":
                if name == "DevMode" and labels == ["store"]:
                    return "new DevMode(() => " + self.expression(raw[0], context) + ")"
                if name in {"mode", "self.mode"}:
                    return "this.mode(" + ", ".join(self.expression(value, context) for value in raw) + ")"
                if name.endswith((".isOn", ".set", ".setSkipsCache")):
                    receiver, _, member = navigation(target)
                    return self.expression(receiver, context) + "." + member[0].upper() + member[1:] + "(" + ", ".join(
                        self.expression(value, context) for value in raw) + ")"
            if fixture == "HomeFieldTuningTests":
                if name == "HomeTuning.read" and labels == [None]:
                    return "System.Text.Json.JsonSerializer.Deserialize<HomeTuning>(" + self.expression(raw[0], context) + ")"
                if name == "Omnibox.fieldLayout" and labels == ["in", "tuning"]:
                    page, tuning = [self.expression(value, context) for value in raw]
                    return f"HomeBackground.Field({page}.Width, {page}.Height, {tuning}, high: false)"
            if fixture in {"HomeFieldTuningTests", "SpaceButtonsDragTests"} and name == "XCTAssertEqual" and labels == [None, None]:
                actual, expected = [self.expression(value, context) for value in raw]
                if raw[1].type == "array_literal":
                    expected = self.expression(raw[1], context, "double[]")
                return self.assertion(node, name, [(None, actual), (None, expected)])
            if fixture == "SpaceButtonsDragTests":
                if name == "Dictionary" and labels == ["uniqueKeysWithValues"]:
                    return self.expression(raw[0], context) + ".ToDictionary(item => item.Item1, item => (double)item.Item2)"
            if fixture == "LinkChooserTests":
                if name == "LinkChooser.remembered" and labels == [None, "site", "space"] and text(raw[0]) == "[]":
                    site, space = (self.expression(value, context) for value in raw[1:])
                    return f"LinkChooser.Remembered(Array.Empty<LinkChooser.Choice>(), {site}, {space})"
                if name == "LinkChooser.cleared" and labels == [None, "spaces"] and text(raw[1]) == "[]":
                    return f"LinkChooser.Cleared({self.expression(raw[0], context)}, Array.Empty<Guid>())"
            if fixture == "PinCarriedTests" and name == "PinCarried.target" and labels == ["travel", "from", "cells"]:
                travel, index, cells = raw
                if text(travel) == ".zero":
                    dx = dy = "0"
                elif travel.type == "call_expression" and text(children(travel)[0]) == "CGSize":
                    offsets, offset_labels = call_arguments(children(travel)[1])
                    if offset_labels != ["width", "height"]:
                        raise Unsupported(travel, "Unexpected pin travel arguments")
                    dx, dy = [self.expression(value, context) for value in offsets]
                else:
                    raise Unsupported(travel, "Expected pin travel size")
                if index.type != "integer_literal" or cells.type != "simple_identifier":
                    raise Unsupported(node, "Expected a constant index into the pin cells")
                all_cells = self.expression(cells, context)
                cell = f"{all_cells}[{self.expression(index, context)}]"
                # Swift sends the travel from the original center. The
                # Windows grid accepts a point in the grid's coordinates.
                return (f"PinDrop.GridSlot({cell}.X + {cell}.Width / 2 + {dx}, "
                        f"{cell}.Y + {cell}.Height / 2 + {dy}, {all_cells})")
            if fixture in {"SpaceButtonsDragTests", "SpaceRoutesTests"} and name == "Space" and labels == ["id", "name", "colour"]:
                if text(raw[2]) != "0":
                    raise Unsupported(node, "Nondefault workspace color needs a Windows binding")
                identity, title = [self.expression(value, context) for value in raw[:2]]
                return f"new Workspace {{ Id = {identity}, Name = {title} }}"
            if fixture == "SpaceRoutesTests":
                if name == "SpaceRoute" and labels == ["site", "space"]:
                    return "new SpaceRoute(" + ", ".join(self.expression(value, context) for value in raw) + ")"
                if name == "SpaceRoutes.space" and labels in (["for", "routes", "on", "spaces"],
                                                             ["forOutside", "routes", "other", "on", "spaces"]):
                    target_url, routes, *options, enabled, spaces = [self.expression(value, context) for value in raw]
                    other = f", SpaceForOtherLinks = {options[0]}" if options else ""
                    outside = "true" if options else "false"
                    return (f"SpaceRoutes.Destination({target_url}, new Preferences {{ UsesSpaces = true, "
                            f"SendsLinksToSpaces = {enabled}, SpaceRoutes = {routes}.ToList(){other} }}, {spaces}, outside: {outside})")
            if fixture == "SpaceWheelTests":
                if name == "run":
                    events = self.expression(raw[0], context, "(double, double)[]")
                    return f"run({events}, notched: {self.expression(raw[1], context)})"
                if name in {"wheel.feed", "nudge.feed"}:
                    values = {label: self.expression(value, context) for label, value in zip(labels, raw)}
                    return f"{name}({values[None]}, notched: {values['notched']}, pen: {values.get('pen', 'false')}, at: {values['at']})"
                if name == "WheelSteps.isWheel":
                    values = ["false" if text(value) == "[]" else self.expression(value, context) for value in raw]
                    return "WheelSteps.isWheel(" + ", ".join(values) + ")"
                if name == "XCTAssertEqual" and len(raw) == 2 and raw[1].type == "array_literal":
                    return self.assertion(node, name, [(None, self.expression(raw[0], context)),
                                                       (None, self.expression(raw[1], context, "long[]"))])
            if fixture == "BlockedPopupsTests":
                if name == "BlockedPopups.site":
                    if labels == ["of"]:
                        return "BlockedPopups.Site(" + self.expression(raw[0], context) + ")"
                    if labels == ["scheme", "host"]:
                        scheme, host = [self.expression(value, context) for value in raw]
                        return f'BlockedPopups.Site(ReleaseUri.Parse({scheme} + "://" + {host}))'
                if name == "BlockedPopups.allows" and labels == [None, "top", "frameScheme", "frameHost"]:
                    sites, top, scheme, host = [self.expression(value, context) for value in raw]
                    return (f"new BlockedPopups().Allows(new Preferences {{ PopupSites = {sites}.ToList() }}, "
                            f'{top}, ReleaseUri.Parse({scheme} + "://" + {host}))')
                if name == "BlockedPopups.noting" and labels == [None, "in"]:
                    value = self.expression(raw[0], context)
                    receiver = text(raw[1])
                    if receiver in {"list", "blank"}:
                        return f"({receiver}.Note({value}) ? {receiver} : null)"
                if name in {"gesture.record", "gesture.take", "claimed.record"}:
                    receiver, _, member = navigation(target)
                    return self.expression(receiver, context) + "." + member.title() + "(" + ", ".join(
                        f"{label}: {self.expression(value, context)}" for label, value in zip(labels, raw)) + ")"
            if fixture == "TidyTitlesTests" and name == "URL" and labels == ["fileURLWithPath"]:
                return 'new Uri("file://" + ' + self.expression(raw[0], context) + ")"
            if fixture in {"NarrowStripTests", "DownloadFlightTests"} and name == "stride" and labels == ["from", "through", "by"]:
                first, last, step = [self.expression(value, context) for value in raw]
                return (f"Enumerable.Range(0, checked((int)Math.Floor(({last} - {first}) / {step}) + 1))"
                        f".Select(index => {first} + index * {step})")
            if fixture in {"TidyTitlesTests", "WebmailTests"} and target.type == "navigation_expression" and labels == [None]:
                matched = {"hasSuffix": "EndsWith", "hasPrefix": "StartsWith", "contains": "Contains"}
                receiver, _, member = navigation(target)
                if member in matched:
                    return f"{self.expression(receiver, context)}.{matched[member]}({self.expression(raw[0], context)}, StringComparison.Ordinal)"
            if fixture == "WebmailTests":
                if name == "MailDraft" and labels == ["string"]:
                    return "MailDraft.Parse(" + self.expression(raw[0], context) + ")"
                if name.endswith(".compose") and labels == [None]:
                    receiver = self.expression(require(target, "target"), context)
                    return f"Mail.Compose({receiver}, {self.expression(raw[0], context)})"
                if name.endswith(".sorted") and not raw:
                    return self.expression(require(target, "target"), context) + ".Order(StringComparer.Ordinal)"
            if target_name := PORTABLE_CALLS.get(context.type_name, {}).get(name):
                return target_name + "(" + ", ".join(self.expression(value, context) for value in raw) + ")"
            if context.type_name == "FindReturnTests":
                if name == "NSEvent.keyEvent":
                    flags = raw[labels.index("modifierFlags")]
                    return self.expression(flags, context)
                if name == "FindBar.forward":
                    return "FindBar.Forward(" + self.expression(raw[0], context) + ")"
            if context.type_name == "ColumnWindowTests":
                if name == "Array" and labels == [None]:
                    return self.expression(raw[0], context) + ".ToArray()"
                if name.endswith(".reversed") and not raw:
                    return self.expression(require(target, "target"), context) + ".Reverse()"
                if name == "window.contains" and labels == [None]:
                    value = self.expression(raw[0], context)
                    return f"(window.lowerBound <= {value} && {value} < window.upperBound)"
            if context.type_name == "EngineSuggestTests" and name == "Data" and labels == [None]:
                receiver, _, member = navigation(raw[0])
                if member == "utf8":
                    return "System.Text.Encoding.UTF8.GetBytes(" + self.expression(receiver, context) + ")"
            if context.type_name == "PanelOwnSitesTests":
                if name == "PanelSites.Own" and labels == ["name", "url"]:
                    return f"new WebPanelSite({self.expression(raw[0], context)}, {self.expression(raw[1], context)}.AbsoluteUri)"
                if name == "PanelSites.name" and labels == ["for", "title"]:
                    return f"WebPanelSites.Name({self.expression(raw[1], context)}, {self.expression(raw[0], context)})"
                if name.endswith(".hasSuffix") and labels == [None]:
                    return self.expression(require(target, "target"), context) + f".EndsWith({self.expression(raw[0], context)}, StringComparison.Ordinal)"
            if context.type_name == "SleepPaceTests":
                if name == "zip" and labels == [None, None]:
                    return f"{self.expression(raw[0], context)}.Zip({self.expression(raw[1], context)})"
                if name == "paces.dropFirst" and not raw:
                    return "paces.Skip(1)"
            if context.type_name == "DownloadFlightTests":
                if name == "store.bool" and labels == ["forKey"] and text(raw[0]) == '"motion.downloads"':
                    return "new Preferences().AnimatesDownloads"
                methods = {"DownloadFlight.point": "Point", "DownloadFlight.glide": "Glide",
                           "DownloadFlight.scale": "Scale", "DownloadFlight.opacity": "Opacity"}
                if name in methods:
                    return f"DownloadFlight.{methods[name]}(" + ", ".join(self.expression(value, context) for value in raw) + ")"
                if name == "CGPoint" and labels == ["x", "y"]:
                    return "(X: (double)" + self.expression(raw[0], context) + ", Y: (double)" + self.expression(raw[1], context) + ")"
                if name.endswith(".min") and not raw:
                    return self.expression(require(target, "target"), context) + ".Select(value => (double?)value).Min()"
            if context.type_name in {"PopupGestureTests", "PointerLockTests"}:
                match = re.fullmatch(r"(PopupGesture|input|permission|idle|gesture)\.(record|take|menuClosed|recent|"
                                     r"takeHandOff|clear|opened|claim|originKey)", name)
                if match:
                    receiver, method = match.groups()
                    args = [(f"{label}: " if label else "") + self.expression(value, context)
                            for label, value in zip(labels, raw)]
                    return f"{receiver}.{method[0].upper() + method[1:]}(" + ", ".join(args) + ")"
            if name == "URL" and labels == ["string"]:
                return "ReleaseUri.Parse(" + self.expression(raw[0], context) + ")"
            if context.type_name == "MarkdownTests":
                if name.endswith(".replacingOccurrences") and labels == ["of", "with"]:
                    receiver = self.expression(require(target, "target"), context)
                    return receiver + ".Replace(" + ", ".join(self.expression(v, context) for v in raw) + ", StringComparison.Ordinal)"
                if name == "Date" and not raw:
                    return "System.Diagnostics.Stopwatch.GetTimestamp()"
                if name == "Date().timeIntervalSince" and len(raw) == 1:
                    return "System.Diagnostics.Stopwatch.GetElapsedTime(" + self.expression(raw[0], context) + ").TotalSeconds"
                if name == "Markdown.page" and labels == [None, "base"]:
                    return "Markdown.Page(" + ", ".join(self.expression(value, context) for value in raw) + ")"
                if name.endswith((".contains", ".hasPrefix")) and labels == [None]:
                    method = "Contains" if name.endswith(".contains") else "StartsWith"
                    receiver = self.expression(require(target, "target"), context)
                    return receiver + "." + method + "(" + self.expression(raw[0], context) + ", StringComparison.Ordinal)"
            if context.type_name == "SiteSearchTests":
                if name == "SiteSearch.match" and labels == [None, "learnedToo", "keywords"] and text(raw[1]) == "false":
                    return "SiteSearch.Match(" + self.expression(raw[0], context) + ", " + self.expression(raw[2], context) + ")"
                if name == "SiteSearch.words" and labels == ["in", "searchedOn"]:
                    return "SiteSearch.Words(" + self.expression(raw[0], context) + ", " + self.expression(raw[1], context) + ".Template)"
            if name == "Date" and labels == ["timeIntervalSinceReferenceDate"]:
                seconds = self.expression(raw[0], context)
                return f"new DateTimeOffset(2001, 1, 1, 0, 0, 0, TimeSpan.Zero).AddSeconds({seconds})"
            if name.endswith(".addingTimeInterval") and labels == [None]:
                target_date = self.expression(require(target, "target"), context)
                return f"{target_date}.AddSeconds({self.expression(raw[0], context)})"
            if name == "Array" and len(raw) == 1 and text(raw[0]).endswith(".utf8") and context.type_name == "FuzzyTests":
                # The Windows API accepts a Unicode string directly.
                return self.expression(require(raw[0], "target"), context)
            if name == "String" and labels == ["repeating", "count"]:
                value, count = [self.expression(value, context) for value in raw]
                return f"string.Concat(Enumerable.Repeat({value}, checked((int){count})))"
            if name == "Arc.symbol":
                args = [f"{label}: {self.expression(value, context)}" for label, value in zip(labels, raw)]
                return "ImportArc.Symbol(" + ", ".join(args) + ")"
            adapters = {
                "Fold.frontColumn": "Fold.FrontColumn", "Fold.rising": "Fold.Rising",
                "Fold.edgeBrings": "Fold.EdgeBrings", "Fold.edgeComes": "Fold.EdgeComes",
                "Fold.hiddenZone": "Fold.HiddenZone",
                "Extensions.ordered": "ExtensionPins.Ordered", "Extensions.moving": "ExtensionPins.Moving",
                "Extensions.pinning": "ExtensionPins.Pinning", "Browser.foldTitle": "FoldCommands.foldTitle",
                "Keyword": "new KeyValuePair<string, string>", "SearchSite": "new SearchSite",
                "count.another": "count.Another", "FormRelay.sameOrigin": "FormRelay.SameOrigin",
                "Passkeys.isPage": "Passkeys.IsPage", "Unread.count": "Unread.Count",
                "WheelZoom.factor": "WheelZoom.Factor", "WheelZoom.Notch": "new WheelZoom.Notch",
                "Fuzzy.match": "Fuzzy.Match", "Fuzzy.abbreviates": "Fuzzy.Abbreviates",
                "Fuzzy.nearly": "Fuzzy.Nearly", "NSPoint": "new Fold.Pointer",
                "CGSize": "new Fold.Bounds", "Fold.flung": "Fold.Flung",
                "Fold.edgeWatched": "Fold.EdgeWatched", "Omnibox.clearsColumn": "Omnibox.ClearsColumn",
                "Omnibox.width": "Omnibox.Width",
                "Spaces.icons.contains": "ImportArc.Icons.ContainsKey",
            }
            if name in adapters:
                return adapters[name] + "(" + ", ".join(self.expression(value, context) for value in raw) + ")"
            if name == "Fuzzy.Word" and len(raw) == 1:
                return self.expression(raw[0], context)
            if name.endswith(".lowercased") and not raw:
                return self.expression(require(target, "target"), context) + ".ToLowerInvariant()"
        if target.type == "navigation_expression" and name.endswith(".map") and len(contents) == 1 and contents[0].type == "lambda_literal":
            return self.expression(require(target, "target"), context) + ".Select(" + self.expression(contents[0], context) + ").ToArray()"
        return super().call(node, context)


def translate(path, source, class_name, excluded):
    root = PARSER.parse(source).root_node
    matches = [node for node in children(root) if node.type == "class_declaration" and text(require(node, "name")) == class_name]
    if len(matches) != 1 or matches[0].has_error:
        raise ValueError(f"{path}: missing or invalid source class {class_name}")
    fixture = matches[0]
    converter = WindowsTests(class_name, excluded)
    swift = fixture.text
    member_names = {"function_declaration", "property_declaration"}
    members = [(text(require(node, "name")), node) for node in children(require(fixture, "body"))
               if node.type in member_names]
    portable = PORTABLE_METHODS.get(class_name)
    if portable is not None:
        selected = [(name, node) for name, node in members if name in portable]
        if len(selected) != len(portable) or {name for name, _ in selected} != portable:
            raise ValueError(f"{path}: missing or duplicate portable fixture members")
        # The selected methods use no AppKit initialization or rendering helpers.
        swift = f"final class {class_name}: XCTestCase {{\n".encode() + b"\n".join(
            node.text for _, node in selected) + b"\n}"
    if class_name == "ColumnWindowTests":
        swift = swift.removeprefix(b"@MainActor\n")
        # Parentheses keep the Swift grammar from treating a sum as a callee.
        swift = swift.replace(b"Array(-2...120) + Array((0...120).reversed())",
                              b"Array(-2...120) + (Array((0...120).reversed()))")
    if class_name == "DownloadFlightTests":
        swift = swift.replace(b'        defer { store.removePersistentDomain(forName: suite) }\n', b'')
    if class_name == "FindReturnTests":
        swift = swift.replace(b"@MainActor func test", b"func test")
    if class_name in PORTABLE_ACTOR_FIXTURES:
        swift = re.sub(rb"(?m)^[ \t]*@MainActor[ \t]*\r?\n", b"", swift)
    if class_name in {"FoldTitleTests", "SiteSearchTests"}:
        # These fixtures use no UI services. Keep the fixture fields and every assertion.
        swift = swift.removeprefix(b"@MainActor\n")
    if class_name in {"ExtensionPinOrderTests", "SnappySpacesTests"}:
        # Native UI tests use the separate WPF fixture. Pure tests need no AppKit setup.
        tests = [func.text for func in children(require(fixture, "body")) if func.type == "function_declaration"
                 and text(require(func, "name")).startswith("test")]
        swift = f"final class {class_name}: XCTestCase {{\n".encode() + b"\n".join(tests) + b"\n}"
    if class_name == "PopupGestureTests":
        # Keep conversion calls grouped with their argument in the Swift AST.
        swift = swift.replace(b"10 + Double(offset) / 10", b"10 + (Double(offset) / 10)")
    if class_name == "SpaceWheelTests":
        # Keep calls as the operands of the Swift operators in the AST.
        swift = swift.replace(b" + turn(-4, count: 5, every: 0.008, from: 101)",
                              b" + (turn(-4, count: 5, every: 0.008, from: 101))")
        swift = swift.replace(b"100 + Double($0)", b"100 + (Double($0))")
        swift = swift.replace(b"start + Double($0)", b"start + (Double($0))")
    if class_name == "SpaceButtonsDragTests":
        swift = swift.replace(b"-across - 1", b"(-across) - 1")
    if class_name == "TabRunWheelTests":
        # Only the NSWindow test requires the UI thread. It runs in WPF.
        swift = swift.removeprefix(b"@MainActor\n")
        # C# requires all mandatory parameters before optional parameters.
        swift = swift.replace(b"dx: CGFloat = 0, dy: CGFloat,", b"dy: CGFloat, dx: CGFloat = 0,")
    output = converter.convert(PARSER.parse(swift).root_node, path, "Search.Tests.Release")
    methods = {name for name, node in members if node.type == "function_declaration" and name.startswith("test")}
    emitted = set(re.findall(r"\bvoid (test\w+)\(", output))
    expected = (methods & portable) if portable is not None else (methods - excluded)
    if converter.diagnostics or converter.seen != excluded or not emitted or expected != emitted:
        raise ValueError(f"{path}: check {expected ^ emitted}, {converter.diagnostics}")
    if output.count("[global::Xunit.Fact]") != len(emitted):
        raise ValueError(f"{path}: expected one xUnit fact per Swift test")
    header = f"{MARKER}\n// {path} at {BASELINE[:12]}\nusing Search.Core;\n"
    if excluded:
        header += "// Windows-specific coverage in the native suite for " + ", ".join(sorted(excluded)) + ".\n"
    if portable is not None and methods - emitted:
        header += "// Release methods requiring separate Windows coverage: " + ", ".join(sorted(methods - emitted)) + ".\n"
    return header + output.split("\n", 1)[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    options = parser.parse_args()
    outputs = {}
    files = list(swift_files(BASELINE, BINDINGS))
    if len(files) != len(BINDINGS):
        raise ValueError("Missing release files")
    for path, source in read_blobs(files):
        destination = ROOT / Path(path).with_suffix(".generated.cs")
        outputs[destination] = translate(path, source, *BINDINGS[path])
    for destination, content in outputs.items():
        if destination.is_symlink() or not destination.resolve().is_relative_to(ROOT):
            raise ValueError(f"Refusing redirected output {destination}")
        existing = destination.read_text(encoding="utf-8") if destination.exists() else ""
        if existing == content:
            continue
        if options.check or existing and not existing.startswith(MARKER + "\n"):
            raise ValueError(f"Check {destination}")
        destination.write_text(content, encoding="utf-8", newline="\n")
    print(f"{len(outputs)} release fixtures, {sum(c.count('[global::Xunit.Fact]') for c in outputs.values())} xUnit tests")


if __name__ == "__main__":
    main()
