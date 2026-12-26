// swift-tools-version: 6.0
import PackageDescription
import Foundation

// Keep the Windows sources beside their Swift counterparts without adding
// the WPF projects and assets to the Swift package's macOS target.
let windowsSourceFiles = [
    "CustomFilters.cs", "FilterRules.cs", "FilterResponses.cs", "ShieldSettings.cs", "Windows.cs",
    "SpaceRoutes.cs", "SpaceRouteSettings.cs", "Fold.cs",
    "Omnibox.Layout.cs",
    "History.cs", "ImportArc.generated.cs", "InternationalDomain.cs",
    "Design.generated.cs", "HTTPAuthentication.generated.cs", "SpaceSwipe.generated.cs", "PointerLock.generated.cs",
    "Forms.cs", "Passkeys.cs", "Tab.CrashCount.cs",
    "SpaceWheel.generated.cs", "SpaceSwipe.cs",
    "BlockedPopups.cs", "BlockedPopups.Views.cs",
    "WebsitePopup.cs",
    "Browser.Capture.cs",
    "PopupGesture.cs", "PopupGesture.generated.cs", "PopUnders.cs",
    "ExtensionPopup.cs", "ExtensionPopup.generated.cs", "ExtensionsUI.cs", "SidePanel.cs",
    "ExtensionPins.cs", "Fold.generated.cs",
    "Fold.constants.cs",
    "Side.generated.cs", "SideIcons.generated.cs",
    "Browser.TabActions.cs", "Browser.TabCommands.cs", "ClosedWindows.cs",
    "HistoryExport.cs", "HistoryPick.cs", "History.generated.cs", "History.Views.cs",
    "Player.cs", "Player.generated.cs", "Player.Views.cs", "Spotify.cs", "Spotify.Windows.cs",
    "ImportFile.cs", "ImportGeckoTabs.cs", "ImportHistory.cs",
    "Autoplay.cs", "VideoKeys.generated.cs", "VideoKeys.cs", "NativePiP.cs",
    "BookmarksBar.generated.cs", "Bookmarks.cs", "BookmarksBar.cs", "BookmarksFile.cs", "BookmarksExport.cs",
    "MediaKeys.cs", "MediaKeys.Windows.cs", "LocalMarkdownPreview.cs",
    "HomeGrid.cs", "HomeTiles.cs", "HomeTheme.cs",
    "AutoScroll.cs", "ModernKeys.Windows.cs", "WheelGlide.Windows.cs",
    "PageFind.cs", "PageFind.generated.cs", "PageFind.Windows.cs", "Find.cs", "FindIndicator.cs",
    "Webmail.cs", "Webmail.Views.cs", "BrowserRegistration.cs",
    "CaptureGeometry.cs", "CapturePage.cs", "CaptureSelection.cs",
    "LinkChooser.cs", "LinkChooserPanel.cs", "Tracking.Windows.cs",
    "FullScreenEscape.cs", "InWindowFullScreen.cs", "FullScreenReturn.cs", "FullScreenLights.cs",
    "Tab.Zoom.cs", "Tab.Zoom.Windows.cs", "TabJumps.cs", "TabShortcutHint.cs",
    "TabSwitcher.cs", "TabSwitcher.Windows.cs",
    "StatusLine.cs", "StatusLine.generated.cs",
    "Fold.Windows.cs",
    "Sleep.cs", "Sleep.Windows.cs", "Closing.cs", "Closing.Windows.cs",
    "Archive.cs", "Archive.Windows.cs", "PageDrafts.generated.cs", "TabMemory.cs",
    "Reader.cs", "Reader.Windows.cs",
    "Curtain.cs", "Curtain.Windows.cs", "Hidden.cs", "Hidden.Windows.cs",
    "Float.cs", "MeetPiP.cs", "Float.Windows.cs", "Float.Controls.cs",
    "DownloadFlight.cs", "DownloadFlight.Windows.cs",
    "AddressLine.cs", "Toolbar.cs", "IconBackdrop.cs", "Toolbar.Windows.cs", "IconBackdrop.Windows.cs",
    "SpacesSpread.cs", "SpacesSpread.Windows.cs", "WebSidePanel.cs", "SidePanel.Windows.cs", "Translate.cs", "Translate.Windows.cs",
    "Scrollbars.cs", "Scrollbars.Windows.cs", "TidyTitles.cs", "TidyTitles.Windows.cs",
    "PullRequestStatus.cs", "PullRequestStatus.Windows.cs",
    "Swipe.cs", "Swipe.Windows.cs",
    "SideIcons.Windows.cs", "DevMode.cs", "DevMode.Windows.cs",
    "Split.cs", "SplitControls.cs", "SplitTabItem.cs",
    "SiteStyles.cs", "SiteStyles.Windows.cs", "UserScripts.cs", "UserScripts.Windows.cs",
    "EngineSuggest.constants.cs", "History.constants.cs", "HomeTheme.constants.cs", "HomeTiles.constants.cs",
    "LinkChooser.constants.cs", "PageFind.constants.cs", "Snap.constants.cs", "TabJumps.constants.cs", "TabSwitcher.constants.cs",
    "HomeGrid.Windows.cs", "HomeTiles.Windows.cs", "HomeTheme.Windows.cs",
    "ThemesPage.cs", "ScrollKept.cs",
    "Peek.Windows.cs", "PeekMission.cs",
    "AutoScroll.generated.cs", "ModernKeys.generated.cs", "ModernKeys.cs", "WheelGlide.cs",
    "Markdown.cs",
    "Tab.Markdown.cs",
    "CaptureChoices.cs",
    "Engine.cs", "Engine.generated.cs", "EngineSuggest.cs",
    "Keyword.cs", "SiteSearch.cs", "SiteSearch.generated.cs",
    "Little.cs", "HotKey.cs",
    "BrowserPinFolders.cs", "PinFolderViews.cs", "LiveFolders.cs",
    "PinFolders.cs", "UnreadBadge.cs", "FolderPeek.cs", "PinPreview.cs", "SideIcons.cs",
    "Peek.cs", "Registrable.cs", "public_suffix_list.dat",
    "ImportSidebars.cs", "PinDrop.cs", "PinIconHome.cs", "Pins.cs", "SpaceGradient.cs", "Spaces.cs", "SpacesExport.cs",
    "Address.cs", "AddressCommands.cs", "AddressCommands.generated.cs", "App.cs", "Browser.cs", "BrowserPanels.cs", "Crx.cs",
    "DefaultBrowser.cs", "Design.cs", "DownloadsFloat.cs", "DownloadsPanel.cs", "Extensions.cs", "Fetching.cs",
    "Fuzzy.cs", "GlobalUsings.cs", "ImportArc.cs", "ImportPanel.cs", "ImportZen.cs", "KeptScroll.cs",
    "Launcher.cs", "Library.cs", "Lights.cs", "LocalMarkdownView.cs", "LocalText.cs", "Loot.cs", "MarkdownDocument.cs",
    "Omnibox.cs", "PageScripts.cs", "Prefs.cs", "Reader.js", "RemoteMarkdown.cs",
    "Search.Core.csproj", "Search.Windows.csproj", "Session.cs", "Settings.cs", "SettingsTransfer.cs",
    "Screenshots.cs", "Shield.cs", "Shield.json", "Shortcuts.cs", "Side.cs", "Store.cs", "Tab.cs", "WheelZoom.cs",
    "app.manifest",
]

func windowsCandidates(in folder: String) -> [String] {
    let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(folder).path
    guard let files = FileManager.default.enumerator(atPath: path) else { return [] }
    return files.compactMap { $0 as? String }.filter { $0.hasSuffix(".candidate.cs") }.sorted()
}

let sharedCandidates = windowsCandidates(in: "Sources/DevToolsShared").map { "Shared/" + $0 }

let package = Package(
    name: "Search",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Search", targets: ["Search"]),
        // A developer tools package: downloaded on request, never in the
        // app (build.sh devtools, DevToolsPackages.swift).
        .library(name: "DevToolsLite", type: .dynamic, targets: ["DevToolsLite"]),
        .library(name: "DevToolsFull", type: .dynamic, targets: ["DevToolsFull"]),
    ],
    targets: [
        // What Search and a developer tools package say to each other.
        .target(
            name: "SearchPluginAPI",
            path: "Sources/SearchPluginAPI",
            exclude: windowsCandidates(in: "Sources/SearchPluginAPI"),
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "DevToolsLite",
            dependencies: ["SearchPluginAPI"],
            path: "Sources/DevToolsLite",
            // What build.sh puts in the feed for it, not code.
            exclude: ["package.json"] + sharedCandidates + windowsCandidates(in: "Sources/DevToolsLite"),
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Developer Tools Full: the Chrome-style panels. Its Lighthouse,
        // Recorder and device toolbar are Lite's, the same sources compiled
        // into each (Sources/DevToolsShared, linked in as Shared/).
        .target(
            name: "DevToolsFull",
            dependencies: ["SearchPluginAPI"],
            path: "Sources/DevToolsFull",
            exclude: ["package.json"] + sharedCandidates + windowsCandidates(in: "Sources/DevToolsFull"),
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "Search",
            dependencies: ["SearchPluginAPI"],
            path: "Sources/Search",
            exclude: windowsSourceFiles + windowsCandidates(in: "Sources/Search"),
            // Same reasoning as the canvas app next door: the whole interface is
            // main-thread by nature, and Swift 6's strict isolation buys nothing
            // here but ceremony.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Test-only: keeps every window the unit tests make off the screen.
        .target(
            name: "NoWindows",
            path: "Tests/NoWindows",
            exclude: windowsCandidates(in: "Tests/NoWindows"),
            linkerSettings: [.linkedFramework("AppKit")]
        ),
        // The developer tools package's own logic, tested without loading
        // the package into the app.
        .testTarget(
            name: "DevToolsFullUnitTests",
            dependencies: ["DevToolsFull"],
            path: "Tests/DevToolsFullUnitTests",
            exclude: windowsCandidates(in: "Tests/DevToolsFullUnitTests"),
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "SearchTests",
            dependencies: ["Search", "NoWindows"],
            path: "Tests/SearchTests",
            exclude: ["AddressCommandTests.cs", "DownloadFoldersTests.cs", "DownloadTwiceTests.cs",
                      "ExtensionPackageTests.cs", "ImportSidebarTests.cs", "SpacesExportTests.cs", "SpaceGradientTests.cs",
                      "SpaceButtonsDragTests.cs", "SpaceButtonsEveryProfileTests.cs", "SharedPinsTests.cs",
                      "PinLinkWayTests.cs", "PinLookTests.cs", "ListedPinsTilesTests.cs", "PinLooksAwakeTests.cs",
                      "PinDragTests.cs", "PinDoubleTests.cs", "PinSlashTests.cs", "PinCommandClickTests.cs", "PinNumberBackTests.cs",
                      "GroupPeekTests.cs", "PinPreviewTests.cs", "UnreadTests.cs",
                      "PinFoldersTests.cs", "NamedTabReopenTests.cs",
                      "LiveFoldersTests.cs",
                      "NewTabAfterCurrentTests.cs", "GroupCommandLinksTests.cs", "NewTabAndEscapeTests.cs",
                      "NewTabsPrivateTests.cs", "PrivateWindowTests.cs",
                      "SpaceRoutesTests.cs",
                      "AddressCommandTests.generated.cs", "FoldFlingTests.generated.cs", "FoldFlingTests.cs",
                      "FoldStaysPutTests.generated.cs", "WindowFieldColumnTests.generated.cs",
                      "ArcIconTests.generated.cs",
                      "CrashCountTests.generated.cs", "FormRelayOriginTests.generated.cs", "HTTPAuthPageHostTests.generated.cs",
                      "OwnPageMetricsTests.generated.cs", "PasskeyPageOriginTests.generated.cs", "TopRowStillTests.generated.cs",
                      "UnreadTests.generated.cs", "WheelZoomTests.generated.cs", "ReleaseUri.cs",
                      "TabRunWheelTests.generated.cs",
                      "PointerLockTests.generated.cs", "PopupGestureTests.generated.cs",
                      "ExtensionPinOrderTests.generated.cs", "ExtensionPinOrderTests.cs", "FoldTitleTests.generated.cs", "SiteSearchTests.generated.cs",
                      "FloatingAddressCommandTests.cs", "AddressLineLaunchTests.cs",
                      "AddressTests.cs",
                      "BookmarksAfterHistoryTests.cs", "ReturnTakesTopTests.cs", "FieldFinishTests.cs",
                      "KeywordAddressTests.cs", "SiteSearchTests.cs", "SiteSearchVisitTests.cs",
                      "EngineSuggestTests.cs",
                      "IconBackdrop.WindowsTests.cs",
                      "SpacesSpreadTests.cs", "SpacesSpread.WindowsTests.cs", "TranslateTests.cs", "Translate.WindowsTests.cs",
                      "SidePanelTests.cs", "SidePanel.WindowsTests.cs",
                      "ScrollbarsTests.cs", "Scrollbars.WindowsTests.cs", "TidyTitlesTests.cs",
                      "TidyTitlesSearchTests.cs", "TidyTitles.WindowsTests.cs",
                      "PullRequestStatusTests.cs", "PullRequestStatus.WindowsTests.cs",
                      "StartupModeTests.cs", "FreshAgainTests.cs",
                      "SwipeBackClosesTests.cs", "Swipe.WindowsTests.cs",
                      "SideIcons.WindowsTests.cs", "DevModeTests.cs", "DevMode.WindowsTests.cs",
                      "ArcToolbar.WindowsTests.cs", "ArcToolbarTests.cs", "IconBackdropTests.cs",
                      "FloatUnseenTests.cs", "FloatResizeTests.cs", "MeetPiPTests.cs", "DownloadFlightTests.cs",
                      "FoldIconsEdgeTests.cs", "FoldDwellTests.cs",
                      "FoldDwellTests.generated.cs", "ToolbarTests.cs",
                      "VeilingTabSwitchTests.cs",
                      "PrivateVeilTests.cs",
                      "HidePatternTests.cs", "HiddenPanelTests.cs", "CurtainTests.cs",
                      "ReaderGuessTests.cs", "ReaderTwinTests.cs",
                      "SleepFrontTests.cs",
                      "SleepPaceTests.cs", "KeepAwakeTests.cs", "ArchiveTests.cs", "TabCloseTests.cs",
                      "OpenedBehindNoticeTests.cs",
                      "UserScripts.WindowsTests.cs", "UserScriptsTests.cs",
                      "SiteStyles.WindowsTests.cs", "SiteStylesTests.cs",
                      "SplitControlsTests.cs", "SplitLayoutTests.cs",
                      "TabSwitcherTests.cs",
                      "SpaceShortcutHintTests.cs", "DownloadLifecycleRulesTests.cs",
                      "DownloadLifecycleTests.cs", "TabJumpsTests.cs", "TabShortcutHintTests.cs",
                      "FrameZoomTests.cs",
                      "OwnPageZoomTests.cs", "PageZoomTests.cs",
                      "InWindowFullScreenTests.cs", "FullScreenEscapeTests.cs",
                      "SessionCookiesTests.cs",
                      "LinkChooserPanelTests.cs", "LinkChooserTests.cs",
                      "CapturePageTests.cs", "CaptureGeometryTests.cs",
                      "WebmailRoutingTests.cs", "WebmailTests.cs", "BrowserRegistrationTests.cs",
                      "FindStageTests.cs", "FindReturnTests.cs", "PageFindTests.cs",
                      "PeekStackTests.cs",
                      "SettingsScrollKeptTests.cs",
                      "HomeTiles.WindowsTests.cs",
                      "TabLinksTests.cs",
                      "OptionClickSplitTests.cs",
                      "HomeGridTests.cs", "HomeTilesTests.cs", "HomeFieldTuningTests.cs", "HomeBackgroundSidebarTests.cs",
                      "ImportHistoryTests.cs", "WebKitImportTests.cs", "ModernKeysTests.cs", "WheelGlideTests.cs",
                      "ImportFileTests.cs",
                      "ManualBookmarkTests.cs", "BookmarkFolderMemoryTests.cs", "BookmarkOutlineNamesTests.cs", "BookmarkMenuEverywhereTests.cs",
                      "BookmarksExportTests.cs", "MarkdownDocumentTests.cs",
                      "BookmarksBarMenuTests.cs",
                      "MarkdownRoutingTests.cs", "BookmarksBarFoldTests.cs", "SideBookmarksTests.cs",
                      "MediaKeysKeeperTests.cs",
                      "BookmarksTests.cs", "BookmarkAllTabsTests.cs",
                      "TabCommandsTests.cs", "CloseKeysTests.cs", "CloseTabsBelowTests.cs", "CopyAddressTabTests.cs", "ClosedWindowsHistoryTests.cs", "ClearRecentlyClosedTests.cs",
                      "VideoKeysTests.cs", "AutoplayChoiceTests.cs",
                      "HistoryClickTests.cs", "HistoryExportTests.cs", "HistoryPickTests.cs", "ClearHistorySpanTests.cs", "HistoryCapTests.cs", "HistoryBatchRemovalTests.cs", "ZenImportTests.cs", "ImportSidebarsTests.cs",
                      "PlayerRowTests.cs", "PlayerTests.cs", "SpotifyTests.cs",
                      "SleepPausedPlayerTests.cs",
                      "MarkdownTests.generated.cs",
                      "IconCloseTests.cs", "NarrowStripTests.cs",
                      "ExtensionPopupSizingTests.cs", "ExtensionPagesTests.cs",
                      "PopupGestureRelayTests.cs", "PopupGestureTests.cs",
                      "PrivacyPermissionListTests.cs",
                      "WebsitePopupTests.cs", "BlockedPopupsTests.cs",
                      "TabRunWheelTests.cs", "SpaceWheelTests.cs",
                      "SnappySpacesTests.generated.cs",
                      "LauncherTests.cs",
                      "LittleWindowFrameTests.cs", "LittleLinksDefaultTests.cs",
                      "CustomFiltersTests.cs", "FilterRulesTests.cs", "FilterResponsesTests.cs",
                      "PinSpeakerTests.cs", "PinSpeakerClickTests.cs", "TabSpeakerClickTests.cs", "MutedTabRestoreTests.cs",
                      "TabKeysPinsTests.cs", "PinRowCrossTests.cs",
                      "LocalMarkdownPreviewTests.cs", "SessionTests.cs", "SettingsTransferTests.cs", "WheelZoomTests.cs"]
                + windowsCandidates(in: "Tests/SearchTests"),
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
