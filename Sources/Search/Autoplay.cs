namespace Search.Core;

public enum AutoplayChoice { Muted, All, Never }

public static class Autoplay
{
    // An older installation can have both keys. A request to wait always wins.
    public static AutoplayChoice Choice(bool waitsForPlay, bool playsSound) =>
        waitsForPlay ? AutoplayChoice.Never : playsSound ? AutoplayChoice.All : AutoplayChoice.Muted;

    public static bool SiteSwitch(AutoplayChoice choice, Uri address, bool isPrivate) =>
        !isPrivate && choice == AutoplayChoice.Muted && address.Scheme is "http" or "https";

    public static AutoplayChoice ForPage(AutoplayChoice choice, Uri address, bool isPrivate, bool allowed) =>
        allowed && SiteSwitch(choice, address, isPrivate) ? AutoplayChoice.All : choice;
}
