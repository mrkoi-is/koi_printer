"""Manually transcribed paired tables in P1105470-20EN Rev B.

PDFKit interleaves the two columns in these pages. Keep the printed branch
and build separate for page 79, where part of the version is omitted.
"""

MODELS = {
    72: "ZT210 ZT220 ZT230",
    74: "ZD500 ZD500R",
    75: "ZT410 ZT420",
    76: "ZQ510 ZQ520",
    80: "ZT510 ZT610 ZT620",
    81: "ZQ310 ZQ320",
    82: "ZR318 ZR328",
    83: "ZD510",
    84: "ZD410D ZD420C ZD420D ZD420T ZD620D ZD620T",
    85: "ZQ610 ZQ620 ZQ630",
    86: "ZR658 ZR668",
    89: "ZD220 ZD230 ZD888",
    91: "ZQ511 ZQ521",
    92: "ZT411 ZT421",
    93: "ZD421C ZD421D ZD421T ZD621D ZD621T",
    94: "ZE511 ZE521",
    97: "ZT111 ZT211 ZT231",
}
BUILDS = {
    45: {"20.25Z": [72, 80, 81, 82, 83, 85, 86], "21.16Z": [89, 91, 92, 93, 94, 97]},
    54: {"20.24Z": [72, 80, 81, 82, 83, 85, 86], "21.11Z": [89, 91, 92, 93, 94]},
    60: {
        "20.23Z": [72, 74, 80, 81, 82, 83, 84, 85, 86],
        "21.10Z": [89],
        "21.09Z": [91, 92, 93, 94],
    },
    67: {"20.22Z": [72, 74, 76, 80, 81, 82, 83, 84, 85, 86], "21.05Z": [89, 91, 92]},
    70: {"20.21Z": [74, 75, 76, 80, 81, 82, 83, 84, 85, 86], "21.04Z": [89, 92]},
    73: {"20.20Z": [72, 74, 75, 76, 80, 81, 82, 83, 84, 85, 86], "21.03Z": [89, 92]},
    79: {".18": [72, 74, 75, 76, 80, 81, 82, 83, 84, 86, 92], ".19": [85], ".01": [89]},
}


def paired():
    for page, table in BUILDS.items():
        for build, branches in table.items():
            for branch in branches:
                names = MODELS[branch].split()
                if page in (60, 67) and branch == 74:
                    names = ["ZD500"]
                for name in names:
                    version = (
                        f"V{branch} / {build}" if page == 79 else f"V{branch}.{build}"
                    )
                    yield page, name, version
