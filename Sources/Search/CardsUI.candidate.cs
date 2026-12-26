// Generated from Sources/Search/CardsUI.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal record struct CardSaveOffer(Browser.CardOffer offer) : View
{
    public Browser.CardOffer offer { get; init; } = offer;
    public Browser browser;

    private View actions
    {
        get
        {
            return new HStack(spacing: 12, () => buttons);
        }
    }
}

internal struct SavedCardsSettings : View
{
    public SavedCardsSettings() { }

    public Browser browser;

    private List<SavedCard> cards = new List<SavedCard> {  };

    private List<SavedAddress> places = new List<SavedAddress> {  };

    private void reload()
    {
        cards = CardKeeper.shelf.cards();
        places = CardKeeper.shelf.addresses();
    }
}

internal static class CardEditor
{
    private static NSTextField box(string placeholder, string value, double width = 300)
    {
        var field = new NSTextField(frame: new NSRect(x: 0, y: 0, width: width, height: 24));
        field.placeholderString = placeholder;
        field.stringValue = value;
        return field;
    }
}
