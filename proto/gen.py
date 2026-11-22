"""Port of the 0.6.0 map generation and building placement (GameMap.swift, GameSession
spawn rules), to check them on many maps and render a preview. Roads: a greedy player."""
import math, heapq

M = (1 << 64) - 1
class RNG:
    def __init__(self, seed): self.s = seed & M
    def next(self):
        self.s = (self.s + 0x9E3779B97F4A7C15) & M
        z = self.s
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M
        return z ^ (z >> 31)
    def unit(self): return (self.next() >> 11) * (1.0 / 9007199254740992.0)
    def index(self, bound):
        if bound <= 0: return 0
        return min(bound - 1, int(self.unit() * bound))

LAND, WATER, MOUNTAIN = 0, 1, 2

def cheb(a, b): return max(abs(a[0]-b[0]), abs(a[1]-b[1]))

class Dest:
    def __init__(s, corner, entrance, color, size=2): s.corner, s.point, s.color, s.size = corner, entrance, color, size
    def covers(s, c): return s.corner[0] <= c[0] < s.corner[0]+s.size and s.corner[1] <= c[1] < s.corner[1]+s.size
    def cells(s): return [(x, y) for y in range(s.corner[1], s.corner[1]+s.size) for x in range(s.corner[0], s.corner[0]+s.size)]
    def dist(s, c):
        dx = max(s.corner[0]-c[0], 0, c[0]-(s.corner[0]+s.size-1)); dy = max(s.corner[1]-c[1], 0, c[1]-(s.corner[1]+s.size-1))
        return max(dx, dy)
    def dist_lot(s, o):
        dx = max(s.corner[0]-(o.corner[0]+o.size-1), 0, o.corner[0]-(s.corner[0]+s.size-1))
        dy = max(s.corner[1]-(o.corner[1]+o.size-1), 0, o.corner[1]-(s.corner[1]+s.size-1))
        return max(dx, dy)

class Map:
    def __init__(s, w, h):
        s.w, s.h = w, h; s.t = [[LAND]*w for _ in range(h)]; s.river = []
        s.houses = []; s.dests = []; s.area = (0, 0, w-1, h-1); s.roads = {}  # cell -> set(neighbours)
    def contains(s, c): return 0 <= c[0] < s.w and 0 <= c[1] < s.h
    def ter(s, c): return s.t[c[1]][c[0]]
    def in_area(s, c): a = s.area; return a[0] <= c[0] <= a[2] and a[1] <= c[1] <= a[3]
    def is_building(s, c): return any(h[0] == c for h in s.houses) or any(d.covers(c) for d in s.dests)
    def degree(s, c): return len(s.roads.get(c, ()))
    def is_free(s, c): return s.contains(c) and s.ter(c) == LAND and not s.is_building(c) and s.degree(c) == 0
    def land_around(s, c):
        n = 0
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                if dx or dy:
                    q = (c[0]+dx, c[1]+dy)
                    if s.contains(q) and s.ter(q) == LAND: n += 1
        return n

def make_river(r, w, h):
    along_w = r.unit() < 0.7 if w >= h else r.unit() < 0.3
    length, across = (w, h) if along_w else (h, w)
    middle = across // 2; spread = max(1, across // 4)
    side = middle - 2 + r.index(5); cells = []
    add = lambda a, sd: cells.append((a, sd) if along_w else (sd, a))
    a = 0
    while a < length:
        run = 3 + r.index(5); st = 0
        while st < run and a < length:
            add(a, side); a += 1; st += 1
        if a >= length: break
        d = -1 if r.unit() < 0.5 else 1
        if side <= middle - spread: d = 1
        if side >= middle + spread: d = -1
        shift = 1 + r.index(3)
        for _ in range(shift):
            n = side + d
            if not (2 <= n <= across - 3): break
            side = n; add(a - 1, side)
    return cells

def gen_terrain(seed, w=32, h=22):
    r = RNG(seed); m = Map(w, h)
    border = lambda c: c[0] == 0 or c[1] == 0 or c[0] == w-1 or c[1] == h-1
    m.river = make_river(r, w, h)
    for c in m.river: m.t[c[1]][c[0]] = WATER
    if r.unit() < 0.6:
        lx = 3 + r.index(w - 6); ly = 2 + r.index(h - 4)
        rx = 1.4 + r.unit()*1.4; ry = 1.1 + r.unit()*1.1
        for y in range(h):
            for x in range(w):
                if border((x, y)): continue
                dx = (x-lx)/rx; dy = (y-ly)/ry; shore = 1 + (r.unit()-0.5)*0.5
                if dx*dx + dy*dy <= shore: m.t[y][x] = WATER
    for _ in range(max(1, w*h // 300)):
        start = None
        for _ in range(200):
            c = (1 + r.index(w-2), 1 + r.index(h-2))
            near = any(m.contains((c[0]+dx, c[1]+dy)) and m.ter((c[0]+dx, c[1]+dy)) == WATER for dy in range(-2, 3) for dx in range(-2, 3))
            if m.ter(c) == LAND and not near: start = c; break
        if start is None: continue
        wk = start
        for _ in range(4 + r.index(4)):
            if m.ter(wk) == LAND and not border(wk): m.t[wk[1]][wk[0]] = MOUNTAIN
            st = [(1,0),(-1,0),(0,1),(0,-1),(1,1),(-1,1)][r.index(6)]
            n = (wk[0]+st[0], wk[1]+st[1])
            if m.contains(n): wk = n
    return m

def entrance(m, lot, r):
    best, bs = None, -1.0
    for c in lot:
        o = 0
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                if not (dx or dy): continue
                q = (c[0]+dx, c[1]+dy)
                if q in lot or not m.in_area(q): continue
                if m.ter(q) == LAND and not m.is_building(q): o += 1
        sc = o + r.unit()*0.9
        if o >= 3 and sc > bs: bs, best = sc, c
    return best

def spot_dest(m, color, r):
    a = m.area; aw = a[2]-a[0]+1; ah = a[3]-a[1]+1
    if aw < 4 or ah < 4: return None
    own = [h[0] for h in m.houses if h[1] == color]
    best = None; bsc = math.inf
    for y in range(a[1]+1, a[3]-1):
        for x in range(a[0]+1, a[2]-1):
            c = (x, y)
            lot = [c, (x+1, y), (x, y+1), (x+1, y+1)]
            if not all(m.is_free(q) for q in lot): continue
            probe = Dest(c, c, color)
            if not all(probe.dist(h[0]) >= 2 for h in m.houses) or not all(probe.dist_lot(d) >= 3 for d in m.dests): continue
            e = entrance(m, lot, r)
            if e is None: continue
            d = Dest(c, e, color)
            sc = r.unit()*3
            if any(d.dist_lot(o) < 5 for o in m.dests): sc += 6
            if own: sc += abs(min(d.dist(h) for h in own) - 6)*0.5
            if sc < bsc: bsc, best = sc, d
    return best

def has_access(m, c, extra):
    for dx, dy in ((1,0),(-1,0),(0,1),(0,-1)):
        q = (c[0]+dx, c[1]+dy)
        if q != extra and m.in_area(q) and m.ter(q) == LAND and not m.is_building(q): return True
    return False

def fits_house(m, c, color):
    if not (m.in_area(c) and m.is_free(c) and m.land_around(c) >= 3): return False
    if not all(d.dist(c) >= 2 for d in m.dests): return False
    nb = []
    for h in m.houses:
        if cheb(h[0], c) <= 1:
            if h[1] != color: return False
            nb.append(h[0])
    if not has_access(m, c, c): return False
    return all(has_access(m, h, c) for h in nb)

def touches_road(m, c):
    return any(m.degree((c[0]+dx, c[1]+dy)) > 0 for dy in (-1,0,1) for dx in (-1,0,1) if dx or dy)

def neighbourhoods(cells):
    allc = set(cells); seen = set(); groups = []
    for st in cells:
        if st in seen: continue
        g = [st]; seen.add(st); i = 0
        while i < len(g):
            cur = g[i]; i += 1
            for dy in (-1,0,1):
                for dx in (-1,0,1):
                    if not (dx or dy): continue
                    n = (cur[0]+dx, cur[1]+dy)
                    if n in allc and n not in seen: seen.add(n); g.append(n)
        groups.append(g)
    return groups

def spot_join(m, groups, color, r):
    best = None; bsc = math.inf; seen = set()
    for g in groups:
        mem = set(g)
        for h in g:
            for dx, dy in ((1,0),(-1,0),(0,1),(0,-1)):
                c = (h[0]+dx, h[1]+dy)
                if c in seen: continue
                seen.add(c)
                if not fits_house(m, c, color): continue
                sc = r.unit()
                if (h[0]-dx, h[1]-dy) in mem: sc -= 1
                t = sum(1 for ex, ey in ((1,0),(-1,0),(0,1),(0,-1)) if (c[0]+ex, c[1]+ey) in mem)
                if t > 1: sc -= 0.3
                if touches_road(m, c): sc -= 0.4
                if sc < bsc: bsc, best = sc, c
    return best

def spot_start(m, color, r):
    anchors = [d for d in m.dests if d.color == color]
    a = m.area; best = None; bsc = math.inf
    for y in range(a[1], a[3]+1):
        for x in range(a[0], a[2]+1):
            c = (x, y); dist = 6
            if anchors:
                dist = min(d.dist(c) for d in anchors)
                if not (SEED_MIN <= dist <= SEED_MAX): continue
            if not all(cheb(h[0], c) >= 3 for h in m.houses) or not fits_house(m, c, color): continue
            sc = abs(dist - 6)*0.3 + r.unit()*1.5
            if sc < bsc: bsc, best = sc, c
    return best

def spot_house(m, color, r, size=6):
    own = sorted([h[0] for h in m.houses if h[1] == color], key=lambda p: (p[1], p[0]))
    groups = neighbourhoods(own)
    grow = [g for g in groups if len(g) < size]
    joins = r.unit() < 0.75
    if joins:
        s = spot_join(m, grow, color, r)
        if s: return s, 'join'
    s = spot_start(m, color, r)
    if s: return s, 'start'
    s = spot_join(m, groups, color, r)
    if s: return s, 'join-any'
    a = m.area
    for _ in range(600):
        c = (a[0]+r.index(a[2]-a[0]+1), a[1]+r.index(a[3]-a[1]+1))
        if fits_house(m, c, color): return c, 'anywhere'
    return None, 'none'

def play_area(week, w, h, sw=20, sh=14, g=2):
    ww = min(max(sw + (week-1)*g, 1), w); hh = min(max(sh + (week-1)*g, 1), h)
    l = (w-ww)//2; t = (h-hh)//2
    return (l, t, l+ww-1, t+hh-1)

# ---- greedy player: connects each new building with the cheapest road ----
def connect(m, start, targets, stats):
    """Dijkstra from start to any target cell; land 1/1.41, water as bridge cells (3)."""
    dist = {start: 0}; prev = {}; pq = [(0, start)]
    goal = None
    while pq:
        d, c = heapq.heappop(pq)
        if d > dist[c]: continue
        if c in targets and c != start: goal = c; break
        for dy in (-1,0,1):
            for dx in (-1,0,1):
                if not (dx or dy): continue
                n = (c[0]+dx, c[1]+dy)
                if not m.in_area(n): continue
                t = m.ter(n)
                if t == MOUNTAIN: continue
                if dx and dy:
                    if t == WATER or m.ter(c) == WATER: continue   # bridges straight only
                    if n in m.roads.get((c[0], n[1]), ()) or (c[0], n[1]) in m.roads.get((n[0], c[1]), set()): continue
                if m.is_building(n) and n not in targets: continue
                if c != start and m.is_building(c) : continue
                step = (1.414 if dx and dy else 1.0) * (3 if t == WATER else 1)
                if n in m.roads.get(c, ()): step *= 0.35   # reuse a road rather than build, but no long detours
                nd = d + step
                if nd < dist.get(n, math.inf): dist[n] = nd; prev[n] = c; heapq.heappush(pq, (nd, n))
    if goal is None: return False
    c = goal; tiles = 0
    while c != start:
        p = prev[c]
        if c not in m.roads.get(p, ()):
            m.roads.setdefault(p, set()).add(c); m.roads.setdefault(c, set()).add(p)
            if m.ter(c) == LAND and m.ter(p) == LAND: tiles += 1
            else: stats['bridgeCells'] += 1
        c = p
    stats['tiles'] += tiles
    return True

def component(m, start):
    seen = {start}; q = [start]
    while q:
        c = q.pop()
        for n in m.roads.get(c, ()):
            if n not in seen: seen.add(n); q.append(n)
    return seen

def targets_for(m, color):
    t = set()
    for d in m.dests:
        if d.color != color: continue
        if m.degree(d.point) == 0: t.add(d.point)
        else:
            for c in component(m, d.point):
                if not m.is_building(c): t.add(c)
    return t

CLOCK = [0.0]
SEED_MIN, SEED_MAX = 3, 10
def simulate(seed, days=49, player=True):
    m = gen_terrain(seed)
    m.htimes = []; m.dtimes = []; CLOCK[0] = 0.0
    m.area = play_area(1, m.w, m.h)
    r = RNG(seed ^ 0x5EED0F6A3E)
    stats = {'tiles': 0, 'bridgeCells': 0, 'kinds': {}, 'failed': 0}
    colors_days = [2, 5, 9, 15, 22]
    started = 0; extra = 0
    def new_dest(color):
        d = spot_dest(m, color, r)
        if d:
            m.dests.append(d); m.dtimes.append(CLOCK[0])
            # The player links a new destination of an existing colour to the roads of its colour.
            if player:
                targets = set()
                for o in m.dests[:-1]:
                    if o.color == color and m.degree(o.point) > 0:
                        targets |= set(c for c in component(m, o.point) if not m.is_building(c))
                if targets: connect(m, d.point, targets, stats)
        return d
    def new_house(color):
        c, kind = spot_house(m, color, r)
        stats['kinds'][kind] = stats['kinds'].get(kind, 0) + 1
        if c:
            m.houses.append((c, color)); m.htimes.append(CLOCK[0])
            if player and not connect(m, c, targets_for(m, color), stats): stats['failed'] += 1
    def start_color():
        nonlocal started
        color = started
        if not new_dest(color): return False
        started += 1
        new_house(color); new_house(color)
        return True
    def quietest():
        best = None; br = math.inf
        for col in range(6):
            nd = sum(1 for d in m.dests if d.color == col)
            if nd == 0: continue
            ratio = sum(1 for h in m.houses if h[1] == col)/nd
            if ratio < br: br, best = ratio, col
        return best
    def busiest():
        best = None; br = -1
        for col in range(6):
            nd = sum(1 for d in m.dests if d.color == col)
            if nd == 0: continue
            ratio = sum(1 for h in m.houses if h[1] == col)/nd
            if ratio > br: br, best = ratio, col
        return best
    start_color()
    t = 0.0; nxt = 45.0; dt = 1.0; week_done = 1; timeline = []; retry = 0.0
    while t < days*120:
        t += dt; CLOCK[0] = t
        day = int(t/120) + 1; week = (day-1)//7 + 1
        due = 1 + sum(1 for d in colors_days if day >= d)
        while started < min(due, 6) and t >= retry:
            if not start_color(): retry = t + 20; stats['retries'] = stats.get('retries', 0) + 1; break
        if day >= 8:
            due_x = 1 + (day-8)//6
            while extra < due_x and t >= retry:
                b = busiest()
                if b is None or not new_dest(b): retry = t + 20; stats['retries'] = stats.get('retries', 0) + 1; break
                extra += 1
        if t >= nxt:
            nxt = t + 45*(0.75 + 0.5*r.unit())
            q = quietest()
            if q is not None: new_house(q)
        if week > week_done:
            week_done = week; m.area = play_area(week, m.w, m.h)
            # roads for unconnected destinations are made when houses connect
        if t % 120 == 0:
            timeline.append((day, len(m.houses), len(m.dests), stats['tiles']))
    return m, stats, timeline

# ---------------- 0.7.0: map kinds and hills ----------------
KINDS = ['river', 'coast', 'bay', 'lakes']

def add_lake(m, r, rx0=1.4, ry0=1.1):
    w, h = m.w, m.h
    lx = 3 + r.index(w - 6); ly = 2 + r.index(h - 4)
    rx = rx0 + r.unit()*1.4; ry = ry0 + r.unit()*1.1
    for y in range(h):
        for x in range(w):
            if x == 0 or y == 0 or x == w-1 or y == h-1: continue
            dx = (x-lx)/rx; dy = (y-ly)/ry; shore = 1 + (r.unit()-0.5)*0.5
            if dx*dx + dy*dy <= shore: m.t[y][x] = WATER

def edge_cells(m, side):
    """(along, across, cell) for a side 0 top, 1 bottom, 2 left, 3 right: across = distance from that edge."""
    w, h = m.w, m.h
    length = w if side < 2 else h
    def cell(a, d):
        return [(a, d), (a, h-1-d), (d, a), (w-1-d, a)][side]
    return length, cell

def add_sea(m, r, side, d_min, d_max):
    length, cell = edge_cells(m, side)
    depth = d_min + r.index(d_max - d_min + 1)
    for a in range(length):
        for d in range(depth):
            c = cell(a, d)
            if m.contains(c): m.t[c[1]][c[0]] = WATER
        step = r.index(3) - 1
        depth = min(d_max, max(d_min, depth + step))

def add_bay(m, r, side):
    length, cell = edge_cells(m, side)
    across = m.h if side < 2 else m.w
    centre = length//3 + r.index(length//3)
    ra = 2.2 + r.unit()*1.6           # half width along the edge
    rd = across*(0.38 + r.unit()*0.12) # depth into the land
    for a in range(length):
        for d in range(across):
            da = (a - centre)/ra; dd = d/rd; shore = 1 + (r.unit()-0.5)*0.35
            if da*da + dd*dd <= shore:
                c = cell(a, d); m.t[c[1]][c[0]] = WATER

def add_hill(m, r, size):
    w, h = m.w, m.h
    start = None
    for _ in range(200):
        c = (2 + r.index(w-4), 2 + r.index(h-4))
        near = any(m.contains((c[0]+dx, c[1]+dy)) and m.ter((c[0]+dx, c[1]+dy)) == WATER for dy in range(-2,3) for dx in range(-2,3))
        if m.ter(c) == LAND and not near: start = c; break
    if start is None: return
    cells = [start]; m.t[start[1]][start[0]] = MOUNTAIN
    while len(cells) < size:
        base = cells[r.index(len(cells))]
        dx, dy = [(1,0),(-1,0),(0,1),(0,-1)][r.index(4)]
        n = (base[0]+dx, base[1]+dy)
        if not (1 <= n[0] < w-1 and 1 <= n[1] < h-1) or m.ter(n) != LAND: 
            if r.unit() < 0.02: break
            continue
        m.t[n[1]][n[0]] = MOUNTAIN; cells.append(n)

def gen_terrain(seed, w=32, h=22):
    r = RNG(seed)
    kind = KINDS[r.index(4)]
    for attempt in range(20):
        m = Map(w, h); m.kind = kind
        if kind == 'river':
            m.river = make_river(r, w, h)
            for c in m.river: m.t[c[1]][c[0]] = WATER
            if r.unit() < 0.6: add_lake(m, r)
            hills = 1
        elif kind == 'coast':
            side = r.index(2) if w >= h else 2 + r.index(2)
            add_sea(m, r, side, 3, 5)
            if r.unit() < 0.5: add_lake(m, r)
            hills = 2
        elif kind == 'bay':
            side = r.index(2) if w >= h else 2 + r.index(2)
            add_sea(m, r, side, 2, 3); add_bay(m, r, side)
            hills = 1
        else:
            for _ in range(3): add_lake(m, r, 1.2, 1.0)
            hills = 2
        for _ in range(hills): add_hill(m, r, 12 + r.index(17))
        # a small range too
        for _ in range(max(1, w*h//600)):
            add_hill(m, r, 3 + r.index(3))
        area = play_area(1, w, h)
        cells = [(x, y) for y in range(area[1], area[3]+1) for x in range(area[0], area[2]+1)]
        land = sum(1 for c in cells if m.ter(c) == LAND)
        if land >= 0.62*len(cells): break
    return m


# ---------------- 0.7.2: reachability ----------------
MIN_ROOM = 12
def building_cells(m):
    cells = set(h[0] for h in m.houses)
    for d in m.dests: cells.update(d.cells())
    return cells

def can_be_reached(m, cell, blocked, occupied, diagonally=False):
    def open_(p): return m.in_area(p) and m.ter(p) == LAND and p not in occupied and p not in blocked
    straight = [(1,0),(-1,0),(0,1),(0,-1)]; alld = straight + [(1,1),(1,-1),(-1,1),(-1,-1)]
    q = []; seen = set()
    for dx, dy in (alld if diagonally else straight):
        p = (cell[0]+dx, cell[1]+dy)
        if open_(p) and p not in seen: seen.add(p); q.append(p)
    i = 0
    while i < len(q):
        c = q[i]; i += 1
        if m.degree(c) > 0 or len(seen) >= MIN_ROOM: return True
        for dx, dy in alld:
            n = (c[0]+dx, c[1]+dy)
            if open_(n) and n not in seen: seen.add(n); q.append(n)
    return False

def fits_house(m, c, color, occupied=None):
    if not (m.in_area(c) and m.is_free(c) and m.land_around(c) >= 3): return False
    if not all(d.dist(c) >= 2 for d in m.dests): return False
    for h in m.houses:
        if cheb(h[0], c) <= 1 and h[1] != color: return False
    occ = occupied if occupied is not None else building_cells(m)
    if not can_be_reached(m, c, {c}, occ): return False
    for h in m.houses:
        if cheb(h[0], c) <= 2 and m.degree(h[0]) == 0 and not can_be_reached(m, h[0], {c}, occ): return False
    return True

_old_spot_dest = spot_dest
def spot_dest(m, color, r):
    a = m.area; aw = a[2]-a[0]+1; ah = a[3]-a[1]+1
    if aw < 4 or ah < 4: return None
    own = [h[0] for h in m.houses if h[1] == color]
    occ = building_cells(m)
    best = None; bsc = math.inf
    for y in range(a[1]+1, a[3]-1):
        for x in range(a[0]+1, a[2]-1):
            c = (x, y)
            lot = [c, (x+1, y), (x, y+1), (x+1, y+1)]
            if not all(m.is_free(q) for q in lot): continue
            probe = Dest(c, c, color)
            if not all(probe.dist(h[0]) >= 2 for h in m.houses) or not all(probe.dist_lot(d) >= 3 for d in m.dests): continue
            e = entrance(m, lot, r)
            if e is None: continue
            lc = set(lot)
            if not can_be_reached(m, e, lc, occ, True): continue
            if not all(probe.dist(h[0]) > 4 or m.degree(h[0]) > 0 or can_be_reached(m, h[0], lc, occ) for h in m.houses): continue
            d = Dest(c, e, color)
            sc = r.unit()*3
            if any(d.dist_lot(o) < 5 for o in m.dests): sc += 6
            if own: sc += abs(min(d.dist(h) for h in own) - 6)*0.5
            if sc < bsc: bsc, best = sc, d
    return best
