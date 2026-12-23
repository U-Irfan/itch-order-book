"""Software side: builds ITCH messages and keeps a simple, obviously-correct book."""
import random
import struct

BASE = 1_000_000          # $100.00, must match BASE_PRICE in order_book.sv
TICK, LEVELS, SLOTS = 100, 256, 4096


def frame(body):
    return struct.pack(">H", len(body)) + body


def _head(kind, locate):
    # type, stock locate, tracking number, 6-byte timestamp
    return kind + struct.pack(">HH", locate, 0) + bytes(6)


def add(ref, side, shares, price, locate=1, mpid=False):
    body = _head(b"F" if mpid else b"A", locate)
    body += struct.pack(">Q", ref) + side.encode() + struct.pack(">I", shares)
    body += b"TEST    " + struct.pack(">I", price)
    return frame(body + (b"ABCD" if mpid else b""))


def execute(ref, shares, locate=1):
    return frame(_head(b"E", locate) + struct.pack(">QIQ", ref, shares, 7))


def execute_price(ref, shares, price, locate=1):
    return frame(_head(b"C", locate) + struct.pack(">QIQ", ref, shares, 7)
                 + b"Y" + struct.pack(">I", price))


def cancel(ref, shares, locate=1):
    return frame(_head(b"X", locate) + struct.pack(">QI", ref, shares))


def delete(ref, locate=1):
    return frame(_head(b"D", locate) + struct.pack(">Q", ref))


def replace(old, new, shares, price, locate=1):
    return frame(_head(b"U", locate) + struct.pack(">QQII", old, new, shares, price))


class Book:
    """Recomputes the best prices from the full list of orders every time."""

    def __init__(self):
        self.orders = {}  # ref -> [side, shares, price]

    def add(self, ref, side, shares, price):
        self.orders[ref] = [side, shares, price]

    def reduce(self, ref, shares):
        self.orders[ref][1] -= shares
        if self.orders[ref][1] <= 0:
            del self.orders[ref]

    def delete(self, ref):
        del self.orders[ref]

    def replace(self, old, new, shares, price):
        side = self.orders.pop(old)[0]
        self.add(new, side, shares, price)

    def best(self):
        """(bid price, bid shares, ask price, ask shares), zeros if empty."""
        out = []
        for side, pick in (("B", max), ("S", min)):
            seen = [(p, s) for sd, s, p in self.orders.values()
                    if sd == side and BASE <= p < BASE + LEVELS * TICK]
            top = pick((p for p, _ in seen), default=0)
            out += [top, sum(s for p, s in seen if p == top)]
        return tuple(out)


def random_session(seed, count, max_live=200):
    """Yields (message bytes, expected best) pairs. Expected is None when the
    message is one the book should ignore."""
    rng, book, ref = random.Random(seed), Book(), rng_start(seed)

    def fresh():
        nonlocal ref
        ref += rng.randint(1, 5)
        while any((ref ^ r) % SLOTS == 0 for r in book.orders):
            ref += 1      # avoid slot collisions; they have their own test
        return ref

    def a_price():
        # mostly in the window, sometimes just outside or on the edges
        return BASE + TICK * rng.choice(
            [rng.randint(100, 150)] * 6 + [rng.randint(-5, 260), 0, 255, 256, -1])

    for _ in range(count):
        live = list(book.orders)
        kind = rng.choice("AAAFECXDDUUUN") if live else "A"
        if len(live) >= max_live:
            kind = "D"
        if kind in "AF":
            args = (fresh(), rng.choice("BS"), rng.randint(1, 5000), a_price())
            book.add(*args)
            msg = add(*args, mpid=kind == "F")
        elif kind in "ECX":
            r = rng.choice(live)
            n = rng.choice([rng.randint(1, book.orders[r][1]), book.orders[r][1]])
            book.reduce(r, n)
            msg = {"E": execute(r, n), "C": execute_price(r, n, a_price()),
                   "X": cancel(r, n)}[kind]
        elif kind == "D":
            r = rng.choice(live)
            book.delete(r)
            msg = delete(r)
        elif kind == "U":
            r = rng.choice(live)
            args = (r, fresh(), rng.randint(1, 5000), a_price())
            book.replace(*args)
            msg = replace(*args)
        else:   # another stock, or a system message: must change nothing
            yield rng.choice([add(ref + 1, "B", 100, BASE, locate=2),
                              frame(_head(b"S", 0) + b"O")]), None
            continue
        yield msg, book.best()


def rng_start(seed):
    return random.Random(seed).getrandbits(60)
