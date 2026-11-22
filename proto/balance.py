"""Queue model of the demand: every destination receives pins, served by cars of houses of its
colour (2 per house), driving along the roads built by the automatic player, without any
congestion (best case). Returns the day the game is lost."""
import sys, math, heapq
sys.path.insert(0, '.')
import gen
from gen import *

def road_dist(m, src):
    dist = {src: 0.0}; pq = [(0.0, src)]
    while pq:
        d, c = heapq.heappop(pq)
        if d > dist[c]: continue
        for n in m.roads.get(c, ()):
            nd = d + (70.7 if n[0] != c[0] and n[1] != c[1] else 50.0)
            if nd < dist.get(n, 1e18): dist[n] = nd; heapq.heappush(pq, (nd, n))
    return dist

def play(m, seed, rate=0.6, growth=0.04, cap=1.5, cars=2, overflow=8, delay=60, speed=8.0, overhead=14.0, days=49):
    r = RNG(seed * 7919 + 1)
    D = len(m.dests)
    # Road distance from each destination entrance to every cell.
    dd = [road_dist(m, d.point) for d in m.dests]
    nH = len(m.houses)
    away = [0] * nH          # cars away per house
    returns = []             # (time, house)
    next_pin = [m.dtimes[i] + 20 for i in range(D)]
    waiting = [0] * D
    since = [None] * D
    t = 0.0
    while t < days * 120:
        t += 1.0
        day = int(t / 120) + 1
        g = min(cap, 1 + growth * (day - 1))
        while returns and returns[0][0] <= t:
            _, h = heapq.heappop(returns); away[h] -= 1
        for i, d in enumerate(m.dests):
            if m.dtimes[i] > t: continue
            houses = [h for h in range(nH) if m.htimes[h] <= t and m.houses[h][1] == d.color and m.houses[h][0] in dd[i]]
            sib = [j for j in range(D) if m.dests[j].color == d.color and m.dtimes[j] <= t]
            share = 0.0
            for h in houses:
                k = sum(1 for j in sib if m.houses[h][0] in dd[j])
                share += 1 / max(k, 1)
            allh = [h for h in range(nH) if m.htimes[h] <= t and m.houses[h][1] == d.color]
            if not allh: next_pin[i] = t + 10; continue
            counted = max(share, min(len(allh), 2) / len(sib))
            if t >= next_pin[i]:
                waiting[i] += 1
                per_min = rate * counted * g
                next_pin[i] = t + 60 / max(per_min, 0.01) * (0.7 + 0.6 * r.unit())
            # dispatch: nearest house (straight line) with a car at home and a road
            while waiting[i] > 0:
                best = None; bd = 1e18
                for h in houses:
                    if away[h] >= cars: continue
                    c = m.houses[h][0]; sd = math.hypot(c[0]-d.point[0], c[1]-d.point[1])
                    if sd < bd: bd, best = sd, h
                if best is None: break
                L = dd[i][m.houses[best][0]]
                trip = overhead + L / speed
                away[best] += 1; waiting[i] -= 1
                heapq.heappush(returns, (t + 2 * trip + 4, best))
            if waiting[i] >= overflow:
                if since[i] is None: since[i] = t
                if t - since[i] >= delay: return day, i
            else:
                since[i] = None
    return None, None

if __name__ == '__main__':
    import itertools
    seeds = range(1, 21)
    games = []
    for s in seeds:
        m, st, tl = simulate(s, days=49, player=True)
        games.append((s, m))
    # typical distances
    import statistics
    ds = []
    for s, m in games:
        dd = [road_dist(m, d.point) for d in m.dests]
        for (c, col) in m.houses:
            best = min((dd[i].get(c, 1e9) for i, d in enumerate(m.dests) if d.color == col), default=1e9)
            if best < 1e9: ds.append(best)
    print('distance par la route maison -> destination (m): médiane %.0f, 80e centile %.0f' % (statistics.median(ds), sorted(ds)[int(len(ds)*0.8)]))
    configs = {
        '0.7.4 (0,6/min, +4 %/j plafond 1,5, 2 voitures)': dict(),
        'demande 0,45, plafond 1,4': dict(rate=0.45, cap=1.4),
        'demande 0,4, plafond 1,5': dict(rate=0.4, cap=1.5),
        '3 voitures, demande 0,6': dict(cars=3),
        '3 voitures, demande 0,45 plafond 1,4': dict(cars=3, rate=0.45, cap=1.4),
    }
    for name, cfg in configs.items():
        res = [play(m, s, **cfg)[0] for s, m in games]
        lost = [d for d in res if d]
        print('%-45s perdues %2d/%d  jour médian %s' % (name, len(lost), len(res), sorted(lost)[len(lost)//2] if lost else '-'))
