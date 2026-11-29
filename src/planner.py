"""Procedural FEFO allocation. Dates use canonical ISO calendar format."""


def allocate(lines, lots, day):
    by_product = {}
    for lot_id, product_id, expiry, stock in lots:
        if expiry >= day and stock > 0:
            by_product.setdefault(product_id, []).append((expiry, lot_id, stock))
    picks = []
    for product_id, needed in lines:
        for _, lot_id, stock in sorted(by_product.get(product_id, [])):
            count = min(needed, stock)
            picks.append((product_id, lot_id, count))
            needed -= count
            if needed == 0:
                break
        if needed:
            raise ValueError(f"SHORT {product_id} {needed}")
    return picks
