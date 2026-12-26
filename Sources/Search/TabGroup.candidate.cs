// Generated from Sources/Search/TabGroup.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct TabGroup(Guid id, string name, bool collapsed, long? colour = null);
