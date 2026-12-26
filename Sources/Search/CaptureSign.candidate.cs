// Generated from Sources/Search/CaptureSign.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct CaptureSign(Color colour) : View
{
    public Tab tab;
}

internal struct CaptureDot : View
{
    public Tab tab;
}

internal struct CaptureMenuItems : View
{
    public Tab tab;
}
