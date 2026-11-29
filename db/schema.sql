PRAGMA foreign_keys = ON;
CREATE TABLE customer (id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE) STRICT;
CREATE TABLE product (id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE) STRICT;
CREATE TABLE lot (
    id INTEGER PRIMARY KEY,
    product_id INTEGER NOT NULL REFERENCES product,
    expiry TEXT NOT NULL CHECK (date(expiry, '+0 days') IS expiry AND length(expiry)=10),
    boxes INTEGER NOT NULL CHECK (boxes >= 0),
    UNIQUE (id, product_id)
) STRICT;
CREATE INDEX lot_selection ON lot(product_id, expiry, id);
CREATE TABLE sale (
    id INTEGER PRIMARY KEY, customer_id INTEGER NOT NULL REFERENCES customer,
    state TEXT NOT NULL DEFAULT 'OPEN' CHECK (state IN ('OPEN','SHIPPED')),
    shipped_on TEXT,
    CHECK ((state='SHIPPED') = (shipped_on IS NOT NULL))
) STRICT;
CREATE TABLE item (
    sale_id INTEGER NOT NULL REFERENCES sale, product_id INTEGER NOT NULL REFERENCES product,
    boxes INTEGER NOT NULL CHECK (boxes > 0),
    PRIMARY KEY (sale_id, product_id)
) STRICT;
CREATE TABLE pick (
    sale_id INTEGER NOT NULL, product_id INTEGER NOT NULL, lot_id INTEGER NOT NULL,
    boxes INTEGER NOT NULL CHECK (boxes > 0),
    PRIMARY KEY (sale_id, lot_id),
    FOREIGN KEY (sale_id, product_id) REFERENCES item,
    FOREIGN KEY (lot_id, product_id) REFERENCES lot(id, product_id)
) STRICT;
