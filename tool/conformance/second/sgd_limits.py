"""Scalar domains transcribed from P1134473-11EN Rev A, by PDF page.

These exercise the advertised union of values. They do not assert that any
particular model can apply a value or that a network port is unused.
"""

NUMERIC = {
    (0, 10000): (624, 631, 633, 1367),
    (1, 3000): (650,),
    (0, 4294967295): (665, 910, 915, 920, 928, 929, 943, 987),
    (0, 65535): (692, 1044, 1051, 1053, 1211, 1278, 1280, 1289, 1293, 1314, 1323, 1344, 1345, 1449),
    (10000, 400000): (788,),
    (0, 8191): (802,),
    (0, 255): (815, 822, 874, 875),
    (-120, 120): (824,),
    (0, 50): (868,),
    (2, 9): (878,),
    (0, 300): (879,),
    (2, 12): (884,),
    (0, 402653183): (916,),
    (0, 65000): (942,),
    (0, 127): (948,),
    (180, 65535): (957,),
    (1, 99999): (1046,),
    (0, 900): (1059, 1301),
    (1, 32000): (1090,),
    (-9999, 9999): (1093,),
    (0, 30): (1133, 1151, 1186, 1234, 1422),
    (1, 65535): (1142, 1209, 1321, 1324, 1447),
    (1, 3600): (1145, 1214, 1452),
    (1, 10): (1202, 1256, 1439),
    (2, 30): (1255, 1438),
    (0, 60): (1257, 1440),
    (0, 100): (1294, 1483),
    (1, 100): (1355,),
    (1, 600): (1358,),
    (0, 1800): (1361,),
    (0, 600): (1362,),
    (1, 16): (1404,),
    (5, 300): (1468,),
    (0, 30000): (1487,),
    (10, 500): (1489,),
    (2, 75): (1490,),
    (60, 125): (1493,),
    (1, 75): (1494,),
}
LENGTH = {
    10: (1109,),
    20: (793, 794, 1244, 1299, 1305),
    31: (912,),
    32: (1173, 1175, 1176, 1180, 1393, 1395, 1469, 1471, 1473, 1475, 1476),
    50: (1291, 1300),
    63: (706, 1115, 1270),
    64: (872, 885, 904, 973, 974, 1472),
    109: (1200,),
    127: (1223, 1461),
    128: (688, 729),
    255: (1048, 1054, 1058),
}


def domain(page, name):
    # Both sections share their first page with unrelated operations.
    if page == 957 and name != "power.energy_star.timeout":
        return
    if page == 1270 and name != "ip.hostname":
        return
    for (low, high), pages in NUMERIC.items():
        if page in pages:
            for value in dict.fromkeys([low - 1, low, low + 1, high - 1, high, high + 1]):
                yield str(value), low <= value <= high
    for length, pages in LENGTH.items():
        if page in pages:
            for size in (length - 1, length, length + 1):
                # The 127-character limit is for a domain, not one label.
                if page in (1223, 1461):
                    yield "a" * 62 + "." + "b" * 61 + "." + "c" * (size - 125), size <= length
                else:
                    yield "a" * size, size <= length
    if page in (873, 876, 877):
        low, high = (10, 60) if page == 873 else (3, 1023)
        for value in (-1, 0, 1, low - 1, low, high, high + 1):
            yield str(value), value == 0 or low <= value <= high
    for p, valid, invalid in [
        (809, ["0000", "9999"], ["00000", "12a3"]),
        (814, ["1.0", "39.0", "14.3"], ["0.9", "39.1", "14.31"]),
        (971, ["0.0", "30.0", "+0.1", "+30.0", "-30.0"], ["30.1", "-30.1", "+30.1"]),
        (904, ["a"], ["", "a b", "+", "#", "/", "$"]),
        (1270, ["aa", "a-b"], ["a", "a_b", "a b"]),
    ]:
        if page == p:
            yield from ((v, True) for v in valid)
            yield from ((v, False) for v in invalid)
