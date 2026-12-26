// Generated from Tests/SearchTests/PasskeyAssertionTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class PasskeyAssertionTests
{
    private Dictionary<string, Any> reply(ASAuthorizationPublicKeyCredentialAssertion from)
    {
        return Passkeys.assertionReply(id: from.credentialID, clientData: from.rawClientDataJSON, authenticatorData: from.rawAuthenticatorData, signature: from.signature, user: from.userID, attachment: "cross-platform");
    }
}

private sealed class Assertion : NSObject, ASAuthorizationPublicKeyCredentialAssertion
{
    public Data rawAuthenticatorData = new Data(new[] { 3 });

    public Data signature = new Data(new[] { 4 });

    public Data userID;

    public static bool supportsSecureCoding
    {
        get
        {
            return true;
        }
    }

    public void encode(NSCoder with)
    {
    }

    public Any copy(NSZone? with = null)
    {
        return this;
    }
}
