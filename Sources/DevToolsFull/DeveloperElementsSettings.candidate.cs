// Generated from Sources/DevToolsFull/DeveloperElementsSettings.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.DevToolsFull;

internal static class DeveloperElementsSettings
{
    public static readonly string userAgentShadowDOMKey = "developerTools.elements.showUserAgentShadowDOM";

    public static readonly string commentsKey = "developerTools.elements.showComments";

    public static readonly string rulersKey = "developerTools.elements.showRulersOnHover";

    public static readonly string detailedTooltipKey = "developerTools.elements.detailedInspectTooltip";

    public static readonly string wordWrapKey = "developerTools.elements.wrapLines";

    public static bool showUserAgentShadowDOM
    {
        get
        {
            return flag(userAgentShadowDOMKey, @default: false);
        }
    }

    public static bool showHTMLComments
    {
        get
        {
            return flag(commentsKey, @default: true);
        }
    }

    public static bool showRulersOnHover
    {
        get
        {
            return flag(rulersKey, @default: true);
        }
    }

    public static bool detailedInspectTooltip
    {
        get
        {
            return flag(detailedTooltipKey, @default: true);
        }
    }
}
