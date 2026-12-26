// Generated from Sources/Search/LiveRate.swift. Review behavior and platform APIs before adopting.
#nullable enable
using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Search.Translated.Search;

internal static class LiveRate
{
    public static readonly string script = "(function () {\n  var proto = HTMLMediaElement.prototype;\n  var plain = Object.getOwnPropertyDescriptor(proto, 'playbackRate');\n  if (!plain || !plain.get || !plain.set) return;\n  // Off 1 by this much at most: a player catching up, not a choice.\n  var nudge = 0.1, beside = 1.0001;\n  // YouTube's hold for 2x drops straight back to 1 on release: any speed starts it there.\n  var anySpeed = typeof location !== 'undefined' && /(^|[.])youtube(-nocookie)?[.]com$/.test(location.hostname);\n  var nudged = new WeakSet(), asked = new WeakMap();\n  var smooth = {\n    get playbackRate() {\n      var now = plain.get.call(this), was = asked.get(this);\n      // Changed some other way since — the video's own controls, an\n      // extension: then what it is now is the answer.\n      return was && Math.abs(now - was.played) < 1e-9 ? was.asked : now;\n    },\n    set playbackRate(value) {\n      var rate = +value;\n      var played = rate === 1 && nudged.has(this) ? beside : rate;\n      // Refused (not a number, out of range): thrown, and nothing kept.\n      plain.set.call(this, played);\n      if (rate !== 1 && (anySpeed || Math.abs(rate - 1) <= nudge)) nudged.add(this);\n      if (played !== rate) asked.set(this, { asked: rate, played: played });\n      else asked.delete(this);\n    }\n  };\n  var made = Object.getOwnPropertyDescriptor(smooth, 'playbackRate');\n  try {\n    Object.defineProperty(proto, 'playbackRate', {\n      get: made.get, set: made.set, enumerable: plain.enumerable, configurable: true\n    });\n  } catch (e) {}\n})();";
}
