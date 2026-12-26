import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from tree_sitter import Language, Parser
import tree_sitter_swift

from swift_to_csharp import Converter
from swift_transpile import place_candidates
from windows_regressions import translate
from windows_tables import field


class SwiftTranspileTests(unittest.TestCase):
    parser = Parser(Language(tree_sitter_swift.language()))

    def convert(self, swift):
        converter = Converter()
        output = converter.convert(self.parser.parse(swift.encode()).root_node, "fixture.swift", "Fixture")
        return output, converter.diagnostics

    def test_swift_precedence_and_optional_binding(self):
        output, diagnostics = self.convert("""
enum Decision {
    static func go(_ count: Int?, armed: Bool) -> Bool {
        guard let count else { return false }
        return count == 0 || count == 2 && armed
    }
}
""")
        self.assertIn("count is { } __swiftOptional1", output)
        self.assertIn("((__swiftOptional1 == 0) || ((__swiftOptional1 == 2) && armed))", output)
        self.assertEqual([], diagnostics)

    def test_swift_raw_multiline_and_unicode_strings(self):
        output, diagnostics = self.convert(r'''
enum Strings {
    static let source = #"""
    let path = "W:\test"
      indent
    """#
    static let label = "snowman: \u{2603}"
}
''')
        self.assertIn(r'\"W:\\test\"\n  indent', output)
        self.assertIn("snowman: ☃", output)
        self.assertEqual([], diagnostics)

    def test_reports_unsupported_members_without_filling_in_behavior(self):
        output, diagnostics = self.convert("""
import SwiftUI
@MainActor
enum Panel {
    static let width = 300
    static func open() {
        switch route { case 0: first(); default: other() }
        show()
    }
}
""")
        self.assertIn("long width = 300;", output)
        self.assertNotIn("open(", output)
        self.assertEqual([3, 7], [item["line"] for item in diagnostics])

    def test_no_candidate_for_only_untranslated_behavior(self):
        output, diagnostics = self.convert("""
final class Preferences {
    func reset() { switch route { case 0: first(); default: other() } }
}
""")
        self.assertEqual("", output)
        self.assertEqual(1, len(diagnostics))

    def test_defer_runs_on_scope_exit_in_reverse_order(self):
        output, diagnostics = self.convert("""
enum Transfer {
    static func run() {
        start()
        defer { close() }
        defer { flush() }
        write()
    }
}
""")
        statements = ["start();", "try", "write();", "finally", "flush();", "close();"]
        positions = [output.index(statement) for statement in statements]
        self.assertEqual(sorted(positions), positions)
        self.assertEqual([], diagnostics)

    def test_supported_xctest_assertions_write_fact_and_keep_accuracy(self):
        output, diagnostics = self.convert("""
import XCTest
final class Scales: XCTestCase {
    func testScale() throws {
        XCTAssertEqual(try XCTUnwrap(factor()), 1.1, accuracy: 0.0001)
        XCTAssertNil(other(), "optional")
    }
}
""")
        self.assertIn("[global::Xunit.Fact]", output)
        self.assertIn("global::Xunit.Assert.Equal(__swiftExpected1, __swiftActual1, 0.0001)", output)
        self.assertIn('global::Xunit.Assert.True((other()) is null, "optional")', output)
        self.assertEqual([], diagnostics)

    def test_release_fixture_adapters_preserve_swift_cases(self):
        source = b"""final class FuzzyTests: XCTestCase {
            func testWords() {
                let word = String(repeating: "abc", count: 5)
                XCTAssertTrue(Fuzzy.abbreviates("ac", word))
            }
        }"""
        output = translate("Words.swift", source, "FuzzyTests", set())
        self.assertIn('Enumerable.Repeat("abc", checked((int)5))', output)
        self.assertIn('Fuzzy.Abbreviates("ac", word)', output)
        self.assertEqual(1, output.count("[global::Xunit.Fact]"))
        with self.assertRaises(ValueError):
            translate("Words.swift", source, "FuzzyTests", {"testMissing"})
        with self.assertRaises(ValueError):
            translate("Words.swift", source.replace(b"XCTAssertTrue", b"XCTUnsupported"), "FuzzyTests", set())

    def test_partial_release_fixture_requires_every_selected_method(self):
        source = b"""@MainActor
final class SidePanelToolbarTests: XCTestCase {
    override class func setUp() { TestWorld.enter() }
    func testTheFieldGoesOnlyToTheWeb() {
        XCTAssertEqual(SidePanelToolbar.target("example.com")?.absoluteString, "https://example.com")
    }
    func testTheFieldOffersTheAddressThatArrived() {
        XCTAssertEqual(SidePanelToolbar.editable(nil), "")
    }
    func testNeedsAppKit() { throw Unavailable() }
}"""
        output = translate("SidePanelToolbarTests.swift", source, "SidePanelToolbarTests", set())
        self.assertIn('WebPanelSites.Target("example.com")?.OriginalString', output)
        self.assertIn("WebPanelSites.Editable(null)", output)
        self.assertIn("Release methods requiring separate Windows coverage: testNeedsAppKit.", output)
        self.assertNotIn("void testNeedsAppKit", output)
        self.assertEqual(2, output.count("[global::Xunit.Fact]"))
        with self.assertRaisesRegex(ValueError, "missing or duplicate portable fixture members"):
            translate("SidePanelToolbarTests.swift", source.replace(b"testTheFieldOffers", b"testAlsoOffers"),
                      "SidePanelToolbarTests", set())

    def test_swift_table_conversion_refuses_computed_and_ambiguous_values(self):
        def table(source):
            return field(self.parser.parse(source.encode()).root_node, "items")
        self.assertEqual([["café", ["☕"]]], table('let items = [("café", ["☕"])]'))
        self.assertEqual({"x": "y"}, table('let items = ["x": "y"]'))
        with self.assertRaises(ValueError):
            table('let items = [makeName()]')
        with self.assertRaises(ValueError):
            table('let items = ["one"]\nlet items = ["two"]')

    def test_candidate_placement_preserves_native_and_reviewed_code(self):
        with TemporaryDirectory() as temp:
            root = Path(temp).resolve()
            generated = (root / "out" / "csharp")
            generated.mkdir(parents=True)
            (root / "Example.swift").write_bytes(b"enum Example {}")
            (root / "Example.cs").write_bytes(b"native implementation")
            (generated / "Example.cs").write_bytes(b"draft\n")
            results = [{"swift": "Example.swift", "candidate": "csharp/Example.cs"}]
            self.assertEqual(1, place_candidates(root / "out", results, root=root))
            self.assertEqual(0, place_candidates(root / "out", results, root=root))
            (root / "Example.candidate.cs").write_bytes(b"reviewed")
            with self.assertRaisesRegex(ValueError, "Candidate differs"):
                place_candidates(root / "out", results, root=root)
            self.assertEqual(b"reviewed", (root / "Example.candidate.cs").read_bytes())
            self.assertEqual(b"native implementation", (root / "Example.cs").read_bytes())


if __name__ == "__main__":
    unittest.main()
