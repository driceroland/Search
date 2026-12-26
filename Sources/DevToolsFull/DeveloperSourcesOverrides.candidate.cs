// Generated from Sources/DevToolsFull/DeveloperSourcesOverrides.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal sealed class DeveloperLocalOverrides : ObservableObject
{
    public record struct File(string path)
    {
        public string path { get; init; } = path;
        public string id
        {
            get
            {
                return path;
            }
        }

        public bool isHeaders
        {
            get
            {
                return (name == DeveloperHeaderOverrides.fileName);
            }
        }
    }

    private static readonly string folderKey = "DeveloperLocalOverridesFolder";

    private static readonly string enabledKey = "DeveloperLocalOverridesEnabled";

    private static readonly string disabledKey = "DeveloperLocalOverridesDisabledFiles";

    private readonly UserDefaults defaults;

    public Uri? folder;

    public bool enabled;

    public List<File> files = new List<File> {  };

    public HashSet<string> disabledFiles;

    public string? status;

    public List<DeveloperHeaderOverrides.File> headerFiles = new List<DeveloperHeaderOverrides.File> {  };

    public Dictionary<string, string> headerErrors = new Dictionary<string, string> {  };

    private Dictionary<string, string> contents = new Dictionary<string, string> {  };

    private List<Weak> sessions = new List<Weak> {  };

    private bool applyPending = false;

    private bool applying = false;

    private record struct Application(List<Weak> sessions, List<Dictionary<string, Any>> items, List<Dictionary<string, Any>> rules, long headerCount)
    {
        public List<Weak> sessions { get; init; } = sessions;
        public List<Dictionary<string, Any>> items { get; init; } = items;
        public List<Dictionary<string, Any>> rules { get; init; } = rules;
        public long headerCount { get; init; } = headerCount;
    }

    public bool isOverridden(string url)
    {
        return (activeContent(@for: url) != null);
    }

    public string? text(File of)
    {
        return contents[of.path];
    }

    public void setFolder(Uri? url)
    {
        folder = url;
        if ((url is { } __swiftOptional8))
        {
            defaults.set(__swiftOptional8.path, forKey: Self.folderKey);
        }
        else
        {
            defaults.removeObject(forKey: Self.folderKey);
        }
        scan();
        applyAll();
    }

    public void clearConfiguration()
    {
        setFolder(null);
    }

    public Uri? fileURL(File @file)
    {
        return folder?.appendingPathComponent(@file.path);
    }

    public void setEnabled(File @file, bool on)
    {
        if (on)
        {
            disabledFiles.remove(@file.path);
        }
        else
        {
            disabledFiles.insert(@file.path);
        }
        saveDisabled();
        readHeaders();
        applyAll();
    }

    private void saveDisabled()
    {
        defaults.set(new Array(disabledFiles).sorted(), forKey: Self.disabledKey);
    }

    private Application? nextApplication()
    {
        if (!(applyPending))
        {
            return null;
        }
        applyPending = false;
        return new Application(sessions: sessions, items: overrides, rules: headerRules, headerCount: ((enabled && (folder != null)) ? headerFiles.count : 0));
    }

    private static readonly string script = "const manager = WI.networkManager;\nconst Override = WI.LocalResourceOverride;\nif (!manager || !Override || typeof manager.addLocalResourceOverride !== \"function\")\n    return {reason: \"This version of WebKit can’t override page files.\"};\nfor (const item of Array.from(manager.localResourceOverrides ?? [])) {\n    try { manager.removeLocalResourceOverride(item); } catch {}\n}\nif (!items.length)\n    return {count: 0};\nif (manager.interceptionEnabled === false)\n    manager.interceptionEnabled = true;\nlet count = 0;\nfor (const item of items) {\n    const headers = item.headers ?? {\"Content-Type\": item.mimeType};\n    const types = Override.InterceptType;\n    const override = types\n        ? Override.create(item.pattern, types.Response, {\n            responseMIMEType: item.mimeType, responseContent: item.content,\n            responseBase64Encoded: item.base64, responseStatusCode: 200, responseStatusText: \"OK\",\n            responseHeaders: headers, isCaseSensitive: true, isRegex: true, disabled: false,\n        })\n        : Override.create({\n            url: item.pattern, mimeType: item.mimeType, content: item.content, base64Encoded: item.base64,\n            statusCode: 200, statusText: \"OK\", headers, isCaseSensitive: true, isRegex: true, disabled: false,\n        });\n    manager.addLocalResourceOverride(override);\n    count += 1;\n}\nreturn {count};";

    public struct OverrideError : LocalizedError
    {
        public readonly string? errorDescription;

        public OverrideError(string text)
        {
            errorDescription = text;
        }
    }
}

internal record struct DeveloperOverridesNavigator(string filter) : View
{
    public string filter { get; init; } = filter;
    public DeveloperToolsSession session;

    private SourceResource? resource(DeveloperLocalOverrides.File @for)
    {
        return session.resources.first((__swiftArg18_0) => (DeveloperLocalOverrides.relativePath(@for: __swiftArg18_0.url) == @for.path));
    }
}
