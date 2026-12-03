"""Paired comparison of two balance-probe runs, seed by seed.

CLAUDE.md's rule is that a balance change is read from a paired test over the
per-seed stop depths, never off a table. `bench_balance.gd` prints one
`STOP <class> <seed> <depth>` line per descent; this pairs two runs on
(class, seed) and reports, per class, the mean change, better/worse/unchanged,
a sign-flip permutation p, a Wilcoxon signed-rank p (normal approximation with
tie correction) and an exact two-sided sign test.

    python tools/paired_stops.py before.txt after.txt

Standard library only, and deterministic: the permutation test uses a fixed
seed so the same two files always print the same p.
"""

import math
import random
import statistics
import sys
from collections import defaultdict


def read_stops(path):
    stops = defaultdict(dict)
    # The probe's output goes through PowerShell's `*>`, which writes UTF-16.
    raw = open(path, "rb").read()
    text = raw.decode("utf-16") if raw[:2] in (b"\xff\xfe", b"\xfe\xff") else raw.decode("utf-8", "replace")
    for line in text.splitlines():
        parts = line.split()
        if len(parts) == 4 and parts[0] == "STOP":
            stops[parts[1]][int(parts[2])] = int(parts[3])
    return stops


def permutation_p(diffs, rounds=200_000):
    rng = random.Random(20261015)
    observed = abs(sum(diffs))
    hits = 0
    for _ in range(rounds):
        total = sum(d if rng.random() < 0.5 else -d for d in diffs)
        if abs(total) >= observed - 1e-9:
            hits += 1
    return (hits + 1) / (rounds + 1)


def wilcoxon_p(diffs):
    nonzero = [d for d in diffs if d != 0]
    n = len(nonzero)
    if n == 0:
        return 1.0
    ordered = sorted(nonzero, key=abs)
    ranks = [0.0] * n
    tie_term = 0.0
    i = 0
    while i < n:
        j = i
        while j + 1 < n and abs(ordered[j + 1]) == abs(ordered[i]):
            j += 1
        mean_rank = (i + j) / 2.0 + 1.0
        for k in range(i, j + 1):
            ranks[k] = mean_rank
        t = j - i + 1
        tie_term += t ** 3 - t
        i = j + 1
    w_plus = sum(r for r, d in zip(ranks, ordered) if d > 0)
    mean = n * (n + 1) / 4.0
    var = n * (n + 1) * (2 * n + 1) / 24.0 - tie_term / 48.0
    if var <= 0:
        return 1.0
    z = (abs(w_plus - mean) - 0.5) / math.sqrt(var)
    return math.erfc(max(z, 0.0) / math.sqrt(2.0))


def sign_p(better, worse):
    n = better + worse
    if n == 0:
        return 1.0
    k = min(better, worse)
    tail = sum(math.comb(n, i) for i in range(k + 1)) / 2 ** n
    return min(1.0, 2 * tail)


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(2)
    before, after = read_stops(sys.argv[1]), read_stops(sys.argv[2])
    print("class         seeds  median  ->  median   mean change  b/w/=      perm p  wilcoxon p  sign p")
    for cls in sorted(set(before) & set(after)):
        seeds = sorted(set(before[cls]) & set(after[cls]))
        a = [before[cls][s] for s in seeds]
        b = [after[cls][s] for s in seeds]
        diffs = [y - x for x, y in zip(a, b)]
        better = sum(1 for d in diffs if d > 0)
        worse = sum(1 for d in diffs if d < 0)
        same = len(diffs) - better - worse
        print("%-12s  %5d  %6.1f  ->  %6.1f   %+8.2f fl  %2d/%2d/%2d  %8.4f  %10.4f  %6.4f" % (
            cls, len(seeds), statistics.median(a), statistics.median(b),
            statistics.mean(diffs), better, worse, same,
            permutation_p(diffs), wilcoxon_p(diffs), sign_p(better, worse)))


if __name__ == "__main__":
    main()
