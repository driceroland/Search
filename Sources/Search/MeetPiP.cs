namespace Search.Core;

public static class MeetPiP
{
    // An active call may keep using its existing, already-permitted page.
    // Never give an embedded frame or an alternate port that treatment.
    public static bool Applies(Uri? page) => page is
    {
        IsAbsoluteUri: true, Scheme: "https", IsDefaultPort: true, IdnHost: "meet.google.com", UserInfo: ""
    };
}
