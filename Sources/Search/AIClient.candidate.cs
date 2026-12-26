// Generated from Sources/Search/AIClient.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct AIMessage(Role role, string text)
{
    public Role role { get; init; } = role;
    public string text { get; init; } = text;
    public enum Role
    {
        user,
        assistant,
    }

    public static class RoleRawValues
    {
        public static string RawValue(Role value) => value switch
        {
            Role.user => "user",
            Role.assistant => "assistant",
            _ => throw new ArgumentOutOfRangeException(nameof(value)),
        };
    }
}
