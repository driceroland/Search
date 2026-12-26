// Generated from Tests/SearchTests/CertificateExceptionTests.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.SearchTests;

public sealed class CertificateExceptionTests
{
    private static readonly string a = "MIIC5jCCAc6gAwIBAgIUbuxM26bvdL39hvj7S2X7U7iMtpMwDQYJKoZIhvcNAQELBQAwEzERMA8GA1UEAwwIYmFkLnRlc3QwHhcNMjYxMTIyMTcyNzE3WhcNMzYxMTE5MTcyNzE3WjATMREwDwYDVQQDDAhiYWQudGVzdDCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAK1G8j+VgqiywQ1fe+uPh9Xh13gm9WbSDg7OfUmhEvynvPz4+Nm6JKiuxdaZThYX4S7BzVxgrDHdC9d9yPqWXwzqrLS4Dlr8dyFrGD7AKHAkfn6aesXpmUtsn0o0zSrgGZ+XS4eFV/Uk3jGnH9PGQ9zmigExKhlkiGZqbJkwBFE2XcpQ3ftOnVSy5NvzHaA9pCWchd7X5+9gmmOqpY1lzTCPkyIdKWXWrzQHGIsmoVtBJl14KInmGuO9Etxw9jo1zGLnr6aFE4/6HVx0zj8iTvv3/XQj+HUR3NePoB5JOA3DFTVxUYDlaPASuyiKN6iz62oQnMrT81Bkt+B9ikb73RMCAwEAAaMyMDAwHQYDVR0OBBYEFMQucsvD/17FWXsCdRjzdnOqQbj2MA8GA1UdEwEB/wQFMAMBAf8wDQYJKoZIhvcNAQELBQADggEBAIh5TC9xgzjG48zl9hKEUj+vdF6U4vW6qcS8Xhcfd04hxyFQXm1FEKP6xSio7nBQ0GT1yKElxLOlh4anIkke6YQLq513sOFXw7jkKfu4EHvT9I+vBXZ5xhgaqnLPQWCfgKhHfrpTDX5RXNfsv5NSNF+Z5QEmCqKJHhzEpo9Hft/aRDFmgx+YQFcTVQb7rl/tFcdJM1D4Z1wBDhJMrvvo1nT5jDGXU6pec2VmkF6RK1B8Vrsa+mo0/OGbOCaBFhCNHxn8SeHv67cCmvvRkMZNDW+wB0b9yTgAzvByTkZrNISimKFZBG/+z3RKPApeNB3u+0VKIO0bC/+x1hjZSK9yFEU=";

    private static readonly string b = "MIIC5jCCAc6gAwIBAgIUSCSIb4fctgr82TqPQ//FFXayNUQwDQYJKoZIhvcNAQELBQAwEzERMA8GA1UEAwwIYmFkLnRlc3QwHhcNMjYxMTIyMTcyNzE3WhcNMzYxMTE5MTcyNzE3WjATMREwDwYDVQQDDAhiYWQudGVzdDCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAIym0KJT4032T95Nd3PZVjZQ86fTcjbEW/fC2GFd0cZQXFj/EJYpezZ8rt5hh+U/1LPahfTDgTaPdUBN8WDZkOuUjVArOBXDJ/P+nt3E8Y092Ce1cYFLQ5//7cV4IC7ZA7j+N9J1HY0sW06+jB71gjsx+pugZyoL665OPXZkfNjxPw5q8aMdudATiOVpNEwGgeIZ/imu6fKxsiS3LdNPCTXq34LtpJUY12pnW+vWSWiiymDoxYkYQCmxyfVjlU9ujNQDfrlJZAti0/4DLiyhsqaGZLKmcSZWx+ulIBKoptlBGvUDK+jPkLdtPQ1t5frotCR5kJNVkFLpDIegq7d7jkkCAwEAAaMyMDAwHQYDVR0OBBYEFMVIvOqiyh5o2ty0j7BJ+dEBTyMgMA8GA1UdEwEB/wQFMAMBAf8wDQYJKoZIhvcNAQELBQADggEBADfa1SZEE+6W85LyX9ZtJcIQbWpqyLbhEglL9k+ZirSEhxdws+xwhq9CW+xRdBxhrqI5wKYNBGDw1j+Z+Wkv5SxMIKSogaXQ7pde3715q8vj0n1SvuH3YjI+5fY1sfhgPsakdSAI4zB9qAvjXzVAJNMHhKp+I0dRHNHpJv721jJyZPX6obABMCaotYEPA69ckUII59hWplGIp6Ex6EkuMOuD5srKRA4F1VfiBYW6PzVBJ70CcEaHDxuwklt5Yz8+StrL8hcQtNUyB0sY8bywlpijcza7PwBT0XoysdD3KY7FeUesnL10SO5IQu22OW4cgYxunMQty9d45Ltol5y7fOw=";

    [global::Xunit.Fact]
    public async Task testContinuingPastAWarningDoesNotAuthorizeAMessageCode()
    {
        var server = trust(Self.a);
        var excuse = Dialogs.excuse("bad.test", server);
        var saved = Dialogs.excused;
        try
        {
            Dialogs.excused.insert(excuse);
            var trusted = await MessageCodeTarget.trusts(server, host: "bad.test");
            global::Xunit.Assert.False(trusted);
        }
        finally
        {
            Dialogs.excused = saved;
        }
    }
}
