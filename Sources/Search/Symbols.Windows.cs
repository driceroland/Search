using System.Windows.Documents;

namespace Search.Windows;

internal static class Symbols
{
    private const double FaceSize = 12;
    private const string Circle = "M6,1.2 A4.8,4.8 0 1 1 6,10.8 A4.8,4.8 0 1 1 6,1.2 Z";
    private const string Speaker = "M1,4.4 H3.1 L5.55,2.1 Q6,1.7 6,2.3 V9.7 Q6,10.3 5.55,9.9 L3.1,7.6 H1 Q.65,7.6 .65,7.25 V4.75 Q.65,4.4 1,4.4 Z";

    // The paths share a 12 DIP drawing area. Each shape has its own optical margins.
    private static readonly IReadOnlyDictionary<string, Shape> Shapes = new Dictionary<string, Shape>(StringComparer.Ordinal)
    {
        ["person.2"] = Outline("M1.1,10 C1.1,6 7.3,6 7.3,10 Z M4.2,2 A1.95,1.95 0 1 1 4.2,5.9 A1.95,1.95 0 1 1 4.2,2 M7.6,2.4 A1.85,1.85 0 0 1 7.6,6 M8,7.2 Q10.8,7.2 10.8,10 H9"),
        ["square.and.arrow.down"] = Outline("M1.6,5.2 V9.7 Q1.6,10.6 2.5,10.6 H9.5 Q10.4,10.6 10.4,9.7 V5.2 M6,1 V7.5 M3.8,5.3 L6,7.5 L8.2,5.3"),
        ["wand.and.stars"] = Outline("M3.3,4.35 L4.35,3.3 L10.6,9.55 L9.55,10.6 Z M5,6 L6,5 M8.7,1.2 V3.9 M7.35,2.55 H10.05 M2.3,7.25 V9.65 M1.1,8.45 H3.5"),
        ["square.3.layers.3d"] = Outline("M1,3.85 L6,1.2 L11,3.85 L6,6.45 Z M1,6 L6,8.65 L11,6 M1,8.2 L6,10.85 L11,8.2"),
        ["rectangle.3.group"] = Outline("M1.1,2.2 H10.9 V9.8 H1.1 Z M4.4,2.2 V9.8 M7.6,2.2 V9.8"),
        ["square.on.square.intersection.dashed"] = Outline(
            "M2,1.3 H6.9 Q7.8,1.3 7.8,2.2 V4.2 H9.8 Q10.7,4.2 10.7,5.1 V9.8 Q10.7,10.7 9.8,10.7 H5.1 Q4.2,10.7 4.2,9.8 V7.8 H2.2 Q1.3,7.8 1.3,6.9 V2.2 Q1.3,1.3 2,1.3 Z M4.2,7.8 V7 M4.2,5.1 Q4.2,4.2 5.1,4.2 M7,4.2 H7.8 V5 M7.8,7 Q7.8,7.8 7,7.8 M5.1,7.8 H4.2"),
        ["drop"] = Outline("M6,1 Q6.25,1 6.5,1.4 C7.4,2.8 9.45,5.35 9.45,7.3 A3.45,3.45 0 1 1 2.55,7.3 C2.55,5.35 4.6,2.8 5.5,1.4 Q5.75,1 6,1 Z"),
        ["doc.on.doc"] = Outline("M4.6,8.5 H2.8 Q1.8,8.5 1.8,7.5 V2 Q1.8,1 2.8,1 H6 Q7,1 7,2 V3.5 M5.5,3.5 H8 L10.25,5.75 V10 Q10.25,11 9.25,11 H5.5 Q4.5,11 4.5,10 V4.5 Q4.5,3.5 5.5,3.5 Z M8,3.5 V5.75 H10.25"),
        ["circle.dotted"] = Outline("M6,1.25 h.1 M8.35,1.9 h.1 M10.1,3.65 h.1 M10.75,6 h.1 M10.1,8.35 h.1 M8.35,10.1 h.1 M6,10.75 h.1 M3.65,10.1 h.1 M1.9,8.35 h.1 M1.25,6 h.1 M1.9,3.65 h.1 M3.65,1.9 h.1"),
        ["circle.lefthalf.filled"] = Outline(Circle, "M6,1.2 A4.8,4.8 0 0 0 6,10.8 Z"),
        ["sidebar.left"] = Outline("""
            M2.3,2.25 H9.7 Q11,2.25 11,3.55 V8.45 Q11,9.75 9.7,9.75 H2.3 Q1,9.75 1,8.45 V3.55 Q1,2.25 2.3,2.25 Z
            M4.45,2.3 V9.7 M2.6,4.45 H2.85 M2.6,6 H2.85 M2.6,7.55 H2.85
            """),
        ["sidebar.right"] = Outline("""
            M2.3,2.25 H9.7 Q11,2.25 11,3.55 V8.45 Q11,9.75 9.7,9.75 H2.3 Q1,9.75 1,8.45 V3.55 Q1,2.25 2.3,2.25 Z
            M7.55,2.3 V9.7 M9.15,4.45 H9.4 M9.15,6 H9.4 M9.15,7.55 H9.4
            """),
        ["chevron.left"] = Outline("M7.65,2.55 L4.2,6 L7.65,9.45"),
        ["chevron.right"] = Outline("M4.35,2.55 L7.8,6 L4.35,9.45"),
        ["chevron.down"] = Outline("M2.55,4.35 L6,7.8 L9.45,4.35"),
        ["chevron.up"] = Outline("M2.55,7.65 L6,4.2 L9.45,7.65"),
        ["arrow.clockwise"] = Outline("M9.7,6.2 A3.8,3.8 0 1 1 8.2,3 M8.2,1.2 V3 H6.35"),
        ["arrow.uturn.backward"] = Outline("M4.6,2.45 L1.65,5.4 L4.6,8.35 M1.65,5.4 H7.3 A2.9,2.9 0 0 1 10.2,8.3 V9.5"),
        ["arrow.right"] = Outline("M1.5,6 H10.4 M7.25,2.85 L10.4,6 L7.25,9.15"),
        ["xmark"] = Outline("M2.85,2.85 L9.15,9.15 M9.15,2.85 L2.85,9.15"),
        ["xmark.circle"] = Outline(Circle + " M4.3,4.3 L7.7,7.7 M4.3,7.7 L7.7,4.3"),
        ["xmark.square"] = Outline("M2.6,1.35 H9.4 Q10.65,1.35 10.65,2.6 V9.4 Q10.65,10.65 9.4,10.65 H2.6 Q1.35,10.65 1.35,9.4 V2.6 Q1.35,1.35 2.6,1.35 Z M4,4 L8,8 M4,8 L8,4"),
        ["hammer"] = Outline("M1.2,9.4 L6.1,4.5 L7.55,5.95 L2.65,10.85 Z M3.1,3.8 Q5.6,.15 7.7,2.25 L9.3,3.85 L9.9,3.65 L11,4.75 L8.8,6.95 L7.7,5.85 L7.9,5.25 L6.1,3.45 Q5.3,2.65 3.1,3.8 Z"),
        ["pin"] = Outline("M4.2,1.3 H7.8 M4.8,1.5 L4.5,5 Q4.4,5.7 3.5,6.2 L2.7,7.3 H9.3 L8.5,6.2 Q7.6,5.7 7.5,5 L7.2,1.5 M6,7.5 V10.9"),
        ["rectangle.split.2x1"] = Outline("M2.4,2 H9.6 Q11,2 11,3.4 V8.6 Q11,10 9.6,10 H2.4 Q1,10 1,8.6 V3.4 Q1,2 2.4,2 Z M6,2 V10"),
        ["rectangle.topthird.inset.filled"] = Outline("M2.4,2 H9.6 Q11,2 11,3.4 V8.6 Q11,10 9.6,10 H2.4 Q1,10 1,8.6 V3.4 Q1,2 2.4,2 Z", "M2.4,3.4 H9.6 V5.1 H2.4 Z"),
        ["sun.max"] = Outline("M6,3.4 A2.6,2.6 0 1 1 6,8.6 A2.6,2.6 0 1 1 6,3.4 Z M6,.65 V1.95 M6,10.05 V11.35 M.65,6 H1.95 M10.05,6 H11.35 M2.2,2.2 L3.15,3.15 M8.85,8.85 L9.8,9.8 M2.2,9.8 L3.15,8.85 M8.85,3.15 L9.8,2.2"),
        ["camera.viewfinder"] = Outline("""
            M1,3.8 V2.5 Q1,1.4 2.2,1.4 H3.8 M8.2,1.4 H9.8 Q11,1.4 11,2.5 V3.8
            M11,8.2 V9.5 Q11,10.6 9.8,10.6 H8.2 M3.8,10.6 H2.2 Q1,10.6 1,9.5 V8.2
            M6,3 A3,3 0 1 1 6,9 A3,3 0 1 1 6,3 Z
            """),
        ["arrow.up.and.down.and.arrow.left.and.right"] = Outline("""
            M.8,6 H11.2 M6,.8 V11.2 M4.3,2.5 L6,.8 L7.7,2.5 M4.3,9.5 L6,11.2 L7.7,9.5
            M2.5,4.3 L.8,6 L2.5,7.7 M9.5,4.3 L11.2,6 L9.5,7.7
            """),
        ["doc.on.clipboard"] = Outline("""
            M3.3,2 H2 Q1.2,2 1.2,2.8 V8.2 Q1.2,9 2,9 H3
            M3.3,1.1 H6 V2.9 H3.3 Z M6,2 H7.1 Q8,2 8,2.9
            M5.3,4.2 H8.4 L10.7,6.5 V10 Q10.7,10.9 9.8,10.9 H5.3 Q4.4,10.9 4.4,10 V5.1 Q4.4,4.2 5.3,4.2 Z
            M8.3,4.2 V6.6 H10.7
            """),
        ["chevron.left.forwardslash.chevron.right"] = Outline("M3.3,3.6 L.8,6 L3.3,8.4 M8.7,3.6 L11.2,6 L8.7,8.4 M7.1,1.7 L4.9,10.3"),
        ["arrow.triangle.2.circlepath"] = Outline("""
            M2.1,4.6 A4.2,4.2 0 0 1 10.1,5.1 M7.65,4.9 L10.1,5.1 L10.8,2.7
            M9.9,7.4 A4.2,4.2 0 0 1 1.9,6.9 M4.35,7.1 L1.9,6.9 L1.2,9.3
            """),
        ["circle.grid.2x1"] = Outline("M3,4 A2,2 0 1 1 3,8 A2,2 0 1 1 3,4 Z M9,4 A2,2 0 1 1 9,8 A2,2 0 1 1 9,4 Z"),
        ["command"] = Outline("""
            M4.3,4.3 H2.9 A1.55,1.55 0 1 1 4.3,2.9 V9.1 A1.55,1.55 0 1 1 2.9,7.7 H9.1
            A1.55,1.55 0 1 1 7.7,9.1 V2.9 A1.55,1.55 0 1 1 9.1,4.3 Z
            """),
        ["questionmark.square.dashed"] = Outline("""
            M1.25,3 V2.4 Q1.25,1.25 2.4,1.25 H3 M5,1.25 H7 M9,1.25 H9.6 Q10.75,1.25 10.75,2.4 V3
            M1.25,5 V7 M10.75,5 V7 M1.25,9 V9.6 Q1.25,10.75 2.4,10.75 H3 M5,10.75 H7
            M9,10.75 H9.6 Q10.75,10.75 10.75,9.6 V9 M4.55,4.7 C4.75,2.55 8.6,3.2 7.3,5.2 Q6,6 6,6.9 M6,8.5 V8.55
            """),
        ["rectangle.portrait"] = Outline("M3.8,1 H8.2 Q9.5,1 9.5,2.3 V9.7 Q9.5,11 8.2,11 H3.8 Q2.5,11 2.5,9.7 V2.3 Q2.5,1 3.8,1 Z"),
        ["text.alignleft"] = Outline("M1,2.1 H11 M1,4.7 H7 M1,7.3 H11 M1,9.9 H7.8"),
        ["text.line.first.and.arrowtriangle.forward"] = Outline("M5.5,2.25 H11 M1,5.9 H11 M1,9.55 H8.5",
            "M1,0.65 L3.95,2.25 L1,3.85 Z"),
        ["speedometer"] = Outline("""
            M2.3,9.65 A4.9,4.9 0 1 1 9.7,9.65 M2.75,6.6 H3.55 M3.65,4.2 L4.2,4.75
            M6,3.35 V4.15 M8.35,4.2 L6,7.1 M9.25,6.6 H8.45
            """, "M6,6.45 A.85,.85 0 1 1 6,8.15 A.85,.85 0 1 1 6,6.45 Z"),
        ["translate"] = Outline("M.9,3 H7.4 M4,1.4 V3 M5.9,3 C5.5,5.9 3.6,7.55 1,8.7 M2.6,4.7 Q3.4,6.5 5.1,7.4 M5.9,10.65 L8.4,4.55 L10.95,10.65 M6.8,8.7 H10"),
        ["terminal"] = Outline("M2.4,2 H9.6 Q11,2 11,3.4 V8.6 Q11,10 9.6,10 H2.4 Q1,10 1,8.6 V3.4 Q1,2 2.4,2 Z M2.85,4.3 L4.5,6 L2.85,7.7 M6,7.7 H8.7"),
        ["macwindow"] = Outline("M2.4,2 H9.6 Q11,2 11,3.4 V8.6 Q11,10 9.6,10 H2.4 Q1,10 1,8.6 V3.4 Q1,2 2.4,2 Z M2.55,3.8 H2.65 M4.2,3.8 H4.3 M5.85,3.8 H5.95"),
        ["slider.horizontal.below.rectangle"] = Outline("M2.2,1.5 H9.8 Q11,1.5 11,2.7 V6 Q11,7.2 9.8,7.2 H2.2 Q1,7.2 1,6 V2.7 Q1,1.5 2.2,1.5 Z M1,9.65 H3 M5,9.65 H11 M4,8.7 A.95,.95 0 1 1 4,10.6 A.95,.95 0 1 1 4,8.7 Z"),
        ["rectangle.inset.filled"] = Outline("M2.3,1.8 H9.7 Q11,1.8 11,3.1 V8.9 Q11,10.2 9.7,10.2 H2.3 Q1,10.2 1,8.9 V3.1 Q1,1.8 2.3,1.8 Z",
            "M2.55,3.35 H9.45 V8.65 H2.55 Z"),
        ["xmark.circle.fill"] = Solid(Circle + """
             M3.45,4.15 L4.15,3.45 L6,5.3 L7.85,3.45 L8.55,4.15 L6.7,6 L8.55,7.85
             L7.85,8.55 L6,6.7 L4.15,8.55 L3.45,7.85 L5.3,6 Z
            """),
        ["plus"] = Outline("M6,2.45 V9.55 M2.45,6 H9.55"),
        ["minus"] = Outline("M2.45,6 H9.55"),
        ["magnifyingglass"] = Outline("M4.85,1.55 A3.3,3.3 0 1 1 4.85,8.15 A3.3,3.3 0 1 1 4.85,1.55 Z M7.25,7.25 L10.45,10.45"),
        ["checkmark"] = Outline("M2.1,6.15 L4.7,8.75 L9.9,3.35"),
        ["checkmark.circle"] = Outline(Circle + " M3.75,6.1 L5.3,7.65 L8.35,4.45"),
        ["folder"] = Outline("""
            M.9,3.1 Q.9,2.1 1.9,2.1 H4.35 Q4.7,2.1 5,2.45 L5.55,3.05 H10.1 Q11.1,3.05 11.1,4.05
            V8.7 Q11.1,9.7 10.1,9.7 H1.9 Q.9,9.7 .9,8.7 Z M1,4.35 H11
            """),
        ["gearshape"] = Outline("""
            M4.49,2.35 L5.04,2.17 5.31,1.10 6.69,1.10 6.96,2.17
            7.51,2.35 8.03,2.61 8.98,2.05 9.95,3.02 9.39,3.97
            9.65,4.49 9.83,5.04 10.90,5.31 10.90,6.69 9.83,6.96
            9.65,7.51 9.39,8.03 9.95,8.98 8.98,9.95 8.03,9.39
            7.51,9.65 6.96,9.83 6.69,10.90 5.31,10.90 5.04,9.83
            4.49,9.65 3.97,9.39 3.02,9.95 2.05,8.98 2.61,8.03
            2.35,7.51 2.17,6.96 1.10,6.69 1.10,5.31 2.17,5.04
            2.35,4.49 2.61,3.97 2.05,3.02 3.02,2.05 3.97,2.61 Z
            M6,4.35 A1.65,1.65 0 1 1 6,7.65 A1.65,1.65 0 1 1 6,4.35 Z
            """),
        ["bookmark"] = Outline("M3.9,1.4 H8.1 Q8.9,1.4 8.9,2.2 V10.5 L6,8.35 L3.1,10.5 V2.2 Q3.1,1.4 3.9,1.4 Z"),
        ["book"] = Outline("""
            M6,2.9 C4.7,1.65 2.6,1.6 1.15,2.05 V9.65 C2.85,9.15 4.7,9.35 6,10.45
            C7.3,9.35 9.15,9.15 10.85,9.65 V2.05 C9.4,1.6 7.3,1.65 6,2.9 V10.45
            """),
        ["arrow.down.circle"] = Outline(Circle + " M6,3.6 V8.3 M4.1,6.45 L6,8.35 L7.9,6.45"),
        ["puzzlepiece.extension"] = Outline("""
            M1.2,2.35 H7.1 Q8,2.35 8,3.25 V4.45 H9.55 A1.55,1.55 0 0 1 9.55,7.55 H8 V8.75
            Q8,9.65 7.1,9.65 H1.2 V7.55 H2.05 A1.55,1.55 0 0 0 2.05,4.45 H1.2 Z
            """),
        ["person.crop.circle"] = Outline(Circle + """
             M6,3.35 A1.4,1.4 0 1 1 6,6.15 A1.4,1.4 0 1 1 6,3.35 Z
             M2.95,9.6 C3.1,7.9 4.3,7.2 6,7.2 C7.7,7.2 8.9,7.9 9.05,9.6
            """),
        ["circle"] = Outline(Circle),
        ["clock.arrow.circlepath"] = Outline("M2,4 A4.5,4.5 0 1 1 1.8,8 M2,1.5 V4 H4.5 M6,3.5 V6 L8,7"),
        ["clock"] = Outline(Circle + " M6,3.35 V6 L7.85,7.05"),
        ["sparkle"] = Solid("""
            M6,1.1 Q6.35,1.1 6.43,1.65 C6.76,4.25 7.75,5.24 10.35,5.57 Q10.9,5.65 10.9,6
            Q10.9,6.35 10.35,6.43 C7.75,6.76 6.76,7.75 6.43,10.35 Q6.35,10.9 6,10.9
            Q5.65,10.9 5.57,10.35 C5.24,7.75 4.25,6.76 1.65,6.43 Q1.1,6.35 1.1,6
            Q1.1,5.65 1.65,5.57 C4.25,5.24 5.24,4.25 5.57,1.65 Q5.65,1.1 6,1.1 Z
            """),
        ["paintbrush"] = Outline("""
            M4.05,7.95 C4.48,6.75 5.25,5.65 6.2,4.67 L9.45,1.55 Q10.05,1 10.6,1.55 Q11.15,2.1 10.6,2.7
            L7.48,6.05 C6.6,7.02 5.6,7.8 4.4,8.25 M5.03,6.22 L6.03,7.22
            M4.33,7.96 C3.38,7.22 2.45,7.7 2.14,8.88 Q1.87,9.9 1.25,10.6
            C3.57,10.8 5.3,10.1 4.68,8.5 Q4.56,8.19 4.33,7.96 Z
            """),
        ["photo.artframe"] = Outline("""
            M2.35,1.85 H9.65 Q10.75,1.85 10.75,2.95 V9.05 Q10.75,10.15 9.65,10.15 H2.35
            Q1.25,10.15 1.25,9.05 V2.95 Q1.25,1.85 2.35,1.85 Z
            M1.6,8.85 L4.45,6.15 Q4.8,5.8 5.15,6.15 L6.65,7.55 L7.65,6.6 Q8.05,6.2 8.45,6.6 L10.4,8.45
            """, "M7.5,3.35 A.85,.85 0 1 1 7.5,5.05 A.85,.85 0 1 1 7.5,3.35 Z"),
        ["square.on.square"] = Outline("""
            M2.5,4.05 H7.1 Q8,4.05 8,4.95 V9.55 Q8,10.45 7.1,10.45 H2.5 Q1.6,10.45 1.6,9.55 V4.95 Q1.6,4.05 2.5,4.05 Z
            M4.05,4.05 V2.45 Q4.05,1.55 4.95,1.55 H9.55 Q10.45,1.55 10.45,2.45 V7.05 Q10.45,7.95 9.55,7.95 H8
            """),
        ["globe"] = Outline(Circle + """
             M1.2,6 H10.8 M6,1.2 C4.4,2.55 3.8,4.35 3.8,6 C3.8,7.65 4.4,9.45 6,10.8
             C7.6,9.45 8.2,7.65 8.2,6 C8.2,4.35 7.6,2.55 6,1.2 Z
            """),
        ["square.stack"] = Outline("""
            M3.35,1.35 H8.65 Q9.55,1.35 9.55,2.25 V7.55 Q9.55,8.45 8.65,8.45 H3.35 Q2.45,8.45 2.45,7.55 V2.25 Q2.45,1.35 3.35,1.35 Z
            M1.3,8.8 V9.2 Q1.3,10.65 2.75,10.65 H9.25 Q10.7,10.65 10.7,9.2 V8.8
            """),
        ["key"] = Outline("""
            M7.1,1.55 A3.25,3.25 0 0 1 7.8,7.98 Q7.15,8.12 6.6,7.9 L3.97,10.55 H1.45 V8.48 L4.52,5.41
            A3.25,3.25 0 0 1 7.1,1.55 Z
            """, "M8.25,3.1 A.85,.85 0 1 1 8.25,4.8 A.85,.85 0 1 1 8.25,3.1 Z"),
        ["hand.raised"] = Outline("""
            M3.37,7.05 L2.4,5.7 Q1.93,5.08 1.41,5.5 Q.93,5.91 1.29,6.53 L2.72,9.17
            Q3.63,10.77 5.65,10.77 H7.25 Q9.67,10.77 10.08,8.45 L10.65,4.25
            Q10.75,3.6 10.15,3.48 Q9.53,3.36 9.42,4 L9.12,5.87 L9.03,2.6 Q9,1.93 8.39,1.94
            Q7.76,1.95 7.78,2.62 L7.8,5.25 L7.41,1.63 Q7.33,.96 6.69,1.05 Q6.06,1.14 6.13,1.8 L6.48,5.31
            L5.7,2.47 Q5.53,1.84 4.94,1.99 Q4.32,2.15 4.48,2.77 L5.21,6.16 Q4.22,5.98 3.37,7.05 Z
            """),
        ["keyboard"] = Outline("""
            M2,2.75 H10 Q11.05,2.75 11.05,3.8 V8.2 Q11.05,9.25 10,9.25 H2 Q.95,9.25 .95,8.2 V3.8 Q.95,2.75 2,2.75 Z
            M2.9,4.76 H3.12 M4.9,4.76 H5.12 M6.9,4.76 H7.12 M8.9,4.76 H9.12
            M2.9,6.84 H3.12 M4.9,6.84 H7.12 M8.9,6.84 H9.12
            """),
        ["info.circle.fill"] = Solid(Circle + " M5.4,5.25 H6.6 V8.9 H5.4 Z M6,3 A.7,.7 0 1 1 6,4.4 A.7,.7 0 1 1 6,3 Z"),
        ["info.circle"] = Outline(Circle + " M6,5.6 V8.35", "M6,3.35 A.6,.6 0 1 1 6,4.55 A.6,.6 0 1 1 6,3.35 Z"),
        ["rectangle.split.3x1"] = Outline("""
            M2.2,2.35 H9.8 Q11,2.35 11,3.55 V8.45 Q11,9.65 9.8,9.65 H2.2 Q1,9.65 1,8.45 V3.55 Q1,2.35 2.2,2.35 Z
            M4.35,2.4 V9.6 M7.65,2.4 V9.6
            """),
        ["doc"] = Outline("M3.3,1.35 H6.8 L9.6,4.15 V9.75 Q9.6,10.65 8.7,10.65 H3.3 Q2.4,10.65 2.4,9.75 V2.25 Q2.4,1.35 3.3,1.35 Z M6.8,1.35 V3.4 Q6.8,4.15 7.55,4.15 H9.6"),
        ["link"] = Outline("""
            M4.25,6.4 L2.65,8 A1.5,1.5 0 0 0 4.77,10.12 L7.2,7.7 A1.5,1.5 0 0 0 7.2,5.58
            M7.75,5.6 L9.35,4 A1.5,1.5 0 0 0 7.23,1.88 L4.8,4.3 A1.5,1.5 0 0 0 4.8,6.42
            """),
        ["shield"] = Outline("M6,1.25 Q3.35,2.55 1.85,2.85 V5.25 Q1.85,9 6,10.75 Q10.15,9 10.15,5.25 V2.85 Q8.65,2.55 6,1.25 Z"),
        ["lock"] = Outline("""
            M3.6,5.25 V3.82 A2.4,2.4 0 0 1 8.4,3.82 V5.25
            M3,5.25 H9 Q9.85,5.25 9.85,6.1 V9.65 Q9.85,10.5 9,10.5 H3 Q2.15,10.5 2.15,9.65 V6.1 Q2.15,5.25 3,5.25 Z
            M6,7.45 V8.5
            """),
        ["eye"] = Outline("M.95,6 C2.3,3.85 4.05,2.9 6,2.9 C7.95,2.9 9.7,3.85 11.05,6 C9.7,8.15 7.95,9.1 6,9.1 C4.05,9.1 2.3,8.15 .95,6 Z",
            "M6,4.45 A1.55,1.55 0 1 1 6,7.55 A1.55,1.55 0 1 1 6,4.45 Z"),
        ["speaker.wave.2.fill"] = Outline("M7.7,4.05 A2.7,2.7 0 0 1 7.7,7.95 M9.15,2.5 A4.9,4.9 0 0 1 9.15,9.5", Speaker),
        ["speaker.slash.fill"] = Outline("M1.15,1.55 L10.85,10.45", """
            M3.48,3.72 L5.55,2.1 Q6,1.7 6,2.3 V6.04 Z
            M1,4.4 H2.2 L6,7.88 V9.7 Q6,10.3 5.55,9.9 L3.1,7.6 H1 Q.65,7.6 .65,7.25 V4.75 Q.65,4.4 1,4.4 Z
            """),
    };

    private static readonly IReadOnlyDictionary<string, string> Aliases = new Dictionary<string, string>(StringComparer.Ordinal)
    {
        ["\uE192"] = "key",
        ["\uE70D"] = "chevron.down",
        ["\uE70E"] = "chevron.up",
        ["\uE710"] = "plus",
        ["\uE711"] = "xmark",
        ["\uE713"] = "gearshape",
        ["\uE71B"] = "link",
        ["\uE721"] = "magnifyingglass",
        ["\uE728"] = "bookmark",
        ["\uE72C"] = "arrow.clockwise",
        ["\uE72E"] = "lock",
        ["\uE734"] = "sparkle",
        ["\uE738"] = "minus",
        ["\uE73E"] = "checkmark",
        ["\uE74F"] = "speaker.slash.fill",
        ["\uE765"] = "keyboard",
        ["\uE767"] = "speaker.wave.2.fill",
        ["\uE76B"] = "chevron.left",
        ["\uE76C"] = "chevron.right",
        ["\uE774"] = "globe",
        ["\uE790"] = "paintbrush",
        ["\uE7A7"] = "arrow.uturn.backward",
        ["\uE7C3"] = "doc",
        ["\uE81C"] = "clock",
        ["\uE890"] = "eye",
        ["\uE896"] = "arrow.down.circle",
        ["\uE8B7"] = "folder",
        ["\uE91B"] = "photo.artframe",
        ["\uE946"] = "info.circle",
        ["\uEA18"] = "shield",
        ["\uECA5"] = "square.stack",
    };

    internal static FrameworkElement Draw(string glyph, string brush = "Muted", double size = FaceSize)
    {
        var name = Aliases.GetValueOrDefault(glyph, glyph);
        return Shapes.TryGetValue(name, out var shape) ? new Glyph(shape, brush, size) : Design.Icon(glyph, brush, size);
    }

    private static Shape Outline(string path, string? fill = null) => new(ParsePath(path), fill is null ? null : ParsePath(fill));

    private static Shape Solid(string path) => new(null, ParsePath(path));

    private static Geometry ParsePath(string path)
    {
        var geometry = Geometry.Parse(path);
        geometry.Freeze();
        return geometry;
    }

    private readonly record struct Shape(Geometry? Stroke, Geometry? Fill);

    private sealed class Glyph : FrameworkElement
    {
        private static readonly DependencyProperty ForegroundProperty = TextElement.ForegroundProperty.AddOwner(
            typeof(Glyph), new FrameworkPropertyMetadata(null, FrameworkPropertyMetadataOptions.AffectsRender));
        private readonly Shape shape;
        private readonly double size;

        internal Glyph(Shape shape, string brush, double size)
        {
            this.shape = shape;
            this.size = size;
            Width = Height = size;
            HorizontalAlignment = HorizontalAlignment.Center;
            VerticalAlignment = VerticalAlignment.Center;
            Design.Use(this, ForegroundProperty, brush);
        }

        protected override void OnRender(DrawingContext drawing)
        {
            // Like TextBlock, the full icon box participates in normal WPF hit testing.
            drawing.DrawRectangle(Brushes.Transparent, null, new Rect(RenderSize));
            if (GetValue(ForegroundProperty) is not Brush ink) return;

            var face = Math.Min(size, Math.Min(RenderSize.Width, RenderSize.Height));
            var scale = face / FaceSize;
            drawing.PushTransform(new MatrixTransform(scale, 0, 0, scale,
                (RenderSize.Width - face) / 2, (RenderSize.Height - face) / 2));
            if (shape.Fill is { } fill) drawing.DrawGeometry(ink, null, fill);
            if (shape.Stroke is { } stroke)
            {
                var pen = new Pen(ink, .95)
                {
                    StartLineCap = PenLineCap.Round,
                    EndLineCap = PenLineCap.Round,
                    LineJoin = PenLineJoin.Round
                };
                drawing.DrawGeometry(null, pen, stroke);
            }
            drawing.Pop();
        }
    }
}
