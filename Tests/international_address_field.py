#!/usr/bin/env python3
"""Check the native floating address field in a hidden Search probe.

Build first (`./build.sh`), then run `python3 Tests/international_address_field.py`.
The reserved .invalid domain keeps the test independent of a live site.
"""
import time

import split_view as sv


sv.use("international-address-field")

VISIBLE = "https://пример.invalid:9/%D0%BF%D1%83%D1%82%D1%8C?q=a%2Fb"
CANONICAL = "https://xn--e1afmkfd.invalid:9/%D0%BF%D1%83%D1%82%D1%8C?q=a%2Fb"


def main():
    try:
        sv.setup()
        sv.launch()
        tab = sv.sp("open", url=VISIBLE)["resultID"]
        sv.sp("select", id=tab)
        for _ in range(50):
            state = next(row for row in sv.cmd({"do": "tabs"})["tabs"] if row["id"] == tab)
            if state["url"] == CANONICAL and not state["loading"]:
                break
            time.sleep(0.2)
        else:
            raise AssertionError(state)

        field = sv.cmd({"do": "suggest", "action": "edit", "floating": True})
        assert field["editing"], field
        assert field["field"] == VISIBLE, field
        assert field["copied"] == CANONICAL, field
        print("International address field passed.")
    finally:
        sv.finish()


if __name__ == "__main__":
    main()
