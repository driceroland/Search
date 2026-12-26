using System.Runtime.InteropServices;
using System.Text;

namespace Search.Core;

public static class InternationalDomain
{
    // Use the ICU API distributed with Windows, and fall back to the ASCII host if unavailable.
    [StructLayout(LayoutKind.Sequential)]
    private struct IdnaInfo
    {
        public short Size;
        public byte TransitionalDifference;
        public byte Reserved;
        public uint Errors;
        public int Reserved2, Reserved3;
    }

    private const string Icu = "icu.dll";
    private const uint Std3BidiContextNontransitional = 0x02 | 0x04 | 0x08 | 0x10 | 0x20 | 0x40;

    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    [DllImport(Icu, CallingConvention = CallingConvention.Cdecl, ExactSpelling = true)]
    private static extern nint uidna_openUTS46(uint flags, ref int error);
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    [DllImport(Icu, CallingConvention = CallingConvention.Cdecl, ExactSpelling = true)]
    private static extern int uidna_nameToASCII_UTF8(nint idna, byte[] input, int length, [Out] byte[] output,
        int capacity, ref IdnaInfo info, ref int error);
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    [DllImport(Icu, CallingConvention = CallingConvention.Cdecl, ExactSpelling = true)]
    private static extern int uidna_nameToUnicodeUTF8(nint idna, byte[] input, int length, [Out] byte[] output,
        int capacity, ref IdnaInfo info, ref int error);
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    [DllImport(Icu, CallingConvention = CallingConvention.Cdecl, ExactSpelling = true)]
    private static extern nint uspoof_open(ref int error);
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    [DllImport(Icu, CallingConvention = CallingConvention.Cdecl, ExactSpelling = true)]
    private static extern int uspoof_checkUTF8(nint checker, byte[] input, int length, nint position, ref int error);
    [DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
    [DllImport(Icu, CallingConvention = CallingConvention.Cdecl, ExactSpelling = true)]
    private static extern int uspoof_getSkeletonUTF8(nint checker, uint flags, byte[] input, int length,
        [Out] byte[] output, int capacity, ref int error);

    private static readonly nint Converter;
    private static readonly nint Checker;
    internal static bool CanConvert => Converter != 0;
    public static bool CanCheckDisplay => CanConvert && Checker != 0;

    static InternationalDomain()
    {
        if (!OperatingSystem.IsWindows()) return;
        try
        {
            var error = 0;
            var idna = uidna_openUTS46(Std3BidiContextNontransitional, ref error);
            if (error > 0) return;
            Converter = idna;
            var checker = uspoof_open(ref error);
            if (error <= 0) Checker = checker;
        }
        catch (Exception error) when (error is DllNotFoundException or EntryPointNotFoundException) { }
    }

    public static bool IsInternational(string host) => !Ascii.IsValid(host) ||
        host.Split('.').Any(label => label.StartsWith("xn--", StringComparison.OrdinalIgnoreCase));

    public static string? ToAscii(string name) => ConvertName(name, ascii: true);

    private static string? ConvertName(string name, bool ascii)
    {
        if (Converter == 0 || name.Length >= 1024) return null;
        var input = Encoding.UTF8.GetBytes(name);
        if (input.Length >= 1024) return null;
        var output = new byte[1024];
        var info = new IdnaInfo { Size = (short)Marshal.SizeOf<IdnaInfo>() };
        var error = 0;
        try
        {
            var length = ascii
                ? uidna_nameToASCII_UTF8(Converter, input, input.Length, output, output.Length, ref info, ref error)
                : uidna_nameToUnicodeUTF8(Converter, input, input.Length, output, output.Length, ref info, ref error);
            return error <= 0 && info.Errors == 0 && length > 0 && length < output.Length
                ? Encoding.UTF8.GetString(output, 0, length) : null;
        }
        catch (EntryPointNotFoundException) { return null; }
    }

    public static string? Displayed(string host)
    {
        if (!CanCheckDisplay || !host.Contains("xn--", StringComparison.OrdinalIgnoreCase)) return null;
        var ascii = host.ToLowerInvariant();
        if (ConvertName(ascii, ascii: false) is not { } unicode || unicode == ascii || ToAscii(unicode) != ascii) return null;
        var labels = unicode.Split('.').Where(label => !Ascii.IsValid(label)).ToArray();
        return labels.Length > 0 && labels.All(label => ScriptsAllowed(label) && Safe(label)) ? unicode : null;
    }

    private enum Script { None, Latin, Cjk, Hangul, Arabic, Hebrew, Thai, Devanagari }

    public static bool ScriptsAllowed(string label)
    {
        var latin = false;
        var strokes = false;
        var other = Script.None;
        foreach (var rune in label.EnumerateRunes())
        {
            var v = rune.Value;
            if (v is >= '0' and <= '9' or '-') continue;
            if (v is 0xf0 or 0xfe or 0x131 or 0x138 or 0x13f or 0x140 or 0x149 or 0x17f) return false;
            if (v is 0x30fc or 0x30ce or 0x4e00 or 0x4e28 or 0x4e36 or 0x30fd or 0x30fe) strokes = true;
            var script = v switch
            {
                >= 'a' and <= 'z' or >= 0xdf and <= 0xf6 or >= 0xf8 and <= 0x17f => Script.Latin,
                >= 0x3041 and <= 0x3096 or >= 0x309d and <= 0x309f or >= 0x30a1 and <= 0x30fa or
                    >= 0x30fc and <= 0x30ff or >= 0x3400 and <= 0x4dbf or >= 0x4e00 and <= 0x9fff => Script.Cjk,
                >= 0xac00 and <= 0xd7a3 => Script.Hangul,
                >= 0x620 and <= 0x64a or >= 0x660 and <= 0x669 or >= 0x671 and <= 0x6d3 or
                    >= 0x6f0 and <= 0x6ff => Script.Arabic,
                >= 0x5d0 and <= 0x5ea => Script.Hebrew,
                >= 0xe01 and <= 0xe3a or >= 0xe40 and <= 0xe4e or >= 0xe50 and <= 0xe59 => Script.Thai,
                >= 0x901 and <= 0x939 or >= 0x93c and <= 0x94d or 0x950 or >= 0x966 and <= 0x96f => Script.Devanagari,
                _ => Script.None
            };
            if (script == Script.None) return false;
            if (script == Script.Latin) latin = true;
            else if (other != Script.None && other != script) return false;
            else other = script;
        }
        return !latin || !strokes && other is Script.None or Script.Cjk or Script.Hangul;
    }

    private static bool Safe(string label)
    {
        var bytes = Encoding.UTF8.GetBytes(label);
        var error = 0;
        try
        {
            if (uspoof_checkUTF8(Checker, bytes, bytes.Length, 0, ref error) != 0 || error > 0) return false;
            var result = new byte[1024];
            var length = uspoof_getSkeletonUTF8(Checker, 0, bytes, bytes.Length, result, result.Length, ref error);
            return error <= 0 && length > 0 && length < result.Length &&
                !Ascii.IsValid(Encoding.UTF8.GetString(result, 0, length).Replace("\u0323", ""));
        }
        catch (EntryPointNotFoundException) { return false; }
    }
}
