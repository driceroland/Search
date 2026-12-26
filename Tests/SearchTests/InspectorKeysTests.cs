using Search.Core;
using Xunit;

namespace Search.Tests;

public sealed class InspectorKeysTests
{
    [Theory]
    [InlineData(true, 'F', true, false, false, InspectorFind.Field)]
    [InlineData(true, 'G', true, false, false, InspectorFind.Next)]
    [InlineData(true, 'G', true, true, false, InspectorFind.Previous)]
    [InlineData(false, 'F', true, false, false, InspectorFind.None)]
    [InlineData(true, 'F', true, true, false, InspectorFind.None)]
    [InlineData(true, 'F', false, false, false, InspectorFind.None)]
    [InlineData(true, 'F', true, false, true, InspectorFind.None)]
    [InlineData(true, 'I', true, false, true, InspectorFind.None)]
    public void OnlyTheFocusedInspectorTakesFindKeys(bool focused, char key, bool ctrl, bool shift, bool alt, InspectorFind expected) =>
        Assert.Equal(expected, InspectorKeys.Find(focused, key, ctrl, shift, alt));
}
