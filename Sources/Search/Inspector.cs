namespace Search.Core;

public enum InspectorDock
{
    Right,
    Bottom,
    Left
}

public static class InspectorLayout
{
    public static double DefaultExtent(InspectorDock dock) => dock == InspectorDock.Bottom ? 260 : 400;

    public static double Extent(InspectorDock dock, double available, double requested)
    {
        var minimum = dock == InspectorDock.Bottom ? 140 : 235;
        var maximum = Math.Max(0, Math.Min(available * .7, available - 120));
        if (!double.IsFinite(requested)) requested = DefaultExtent(dock);
        return Math.Min(maximum, Math.Max(minimum, requested));
    }

    public static double Drag(InspectorDock dock, double width, double height) => dock switch
    {
        InspectorDock.Left => width,
        InspectorDock.Bottom => -height,
        _ => -width
    };
}

public enum InspectorFind
{
    None,
    Field,
    Next,
    Previous
}

public static class InspectorKeys
{
    public static InspectorFind Find(bool focused, char key, bool control, bool shift, bool alt) =>
        !focused || !control || alt ? InspectorFind.None : key switch
        {
            'F' when !shift => InspectorFind.Field,
            'G' => shift ? InspectorFind.Previous : InspectorFind.Next,
            _ => InspectorFind.None
        };
}
