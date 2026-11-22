import sys; sys.path.insert(0, '.')
import gen
from balance import play
gen.SEED_MIN, gen.SEED_MAX = 3, 7
games = [(s, gen.simulate(s, days=49, player=True)[0]) for s in range(1, 21)]
def show(name, **cfg):
    for label, speed in (('fluide', 8.0), ('ralenti -20 %', 6.4)):
        res = [play(m, s, speed=speed, **cfg)[0] for s, m in games]
        lost = sorted(d for d in res if d)
        print(f'   {name:46s} {label:14s} perdues {len(lost):2d}/20  jour médian {lost[len(lost)//2] if lost else "-":>3}  premier {lost[0] if lost else "-"}')
print('quartiers à 3-7 cases')
show('0.7.4 : 0,6/min, +4 %/j ≤1,5, 2 voitures')
show('0,3/min, +3 %/j ≤1,5, 3 voitures', rate=0.3, growth=0.03, cap=1.5, cars=3)
show('0,3/min, +4 %/j ≤1,6, 3 voitures', rate=0.3, growth=0.04, cap=1.6, cars=3)
show('0,25/min, +4 %/j ≤1,8, 3 voitures', rate=0.25, growth=0.04, cap=1.8, cars=3)
show('0,35/min, +3 %/j ≤1,4, 3 voitures', rate=0.35, growth=0.03, cap=1.4, cars=3)
