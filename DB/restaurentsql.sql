-- =============================================
--  PostgreSQL Restaurant POS & Management Schema
--  Language: Vietnamese comments
--  File: restaurant_pos_postgresql.sql
--  Tested on: PostgreSQL 14+
-- =============================================

-- Khuyến nghị: chạy toàn bộ script này bằng user có quyền tạo schema/role.
-- Tạo schema riêng để cô lập đối tượng.
CREATE SCHEMA IF NOT EXISTS restaurant;
SET search_path TO restaurant, public;

-- =====================
-- 1) ENUM & DOMAINs
-- =====================
DO $$ BEGIN
    CREATE TYPE order_channel AS ENUM ('dine_in','takeaway','delivery');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE order_status AS ENUM ('open','submitted','preparing','ready','served','completed','cancelled','voided');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE payment_status AS ENUM ('unpaid','partial','paid','refunded');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE reservation_status AS ENUM ('pending','confirmed','seated','no_show','cancelled');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE table_status AS ENUM ('available','reserved','occupied','out_of_service');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE line_status AS ENUM ('ordered','preparing','prepared','served','voided','cancelled','comped','returned');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE po_status AS ENUM ('draft','ordered','received','cancelled');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE discount_type AS ENUM ('percent','amount');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE stock_reason AS ENUM ('purchase','consumption','adjustment','waste','transfer','return_to_supplier');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE payment_method AS ENUM ('cash','card','ewallet','bank_transfer');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- =====================
-- 2) MASTER DATA
-- =====================

CREATE TABLE IF NOT EXISTS roles (
    role_id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name            TEXT NOT NULL UNIQUE,
    description     TEXT
);

CREATE TABLE IF NOT EXISTS staff (
    staff_id        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name       TEXT NOT NULL,
    phone           TEXT,
    email           TEXT UNIQUE,
    role_id         BIGINT REFERENCES roles(role_id) ON UPDATE CASCADE,
    hire_date       DATE DEFAULT CURRENT_DATE,
    status          TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active','inactive','terminated')),
    pin_code        TEXT UNIQUE CHECK (pin_code ~ '^[0-9]{4,6}$'),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS customers (
    customer_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_name       TEXT NOT NULL,
    phone           TEXT,
    email           TEXT,
    vip_level       INT DEFAULT 0,
    preferences     JSONB DEFAULT '{}'::jsonb,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_customers_phone ON customers (phone);
CREATE INDEX IF NOT EXISTS idx_customers_email ON customers (email);

CREATE TABLE IF NOT EXISTS dining_areas (
    area_id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name            TEXT NOT NULL UNIQUE,
    display_order   INT DEFAULT 0
);

CREATE TABLE IF NOT EXISTS restaurant_tables (
    table_id        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    area_id         BIGINT REFERENCES dining_areas(area_id) ON UPDATE CASCADE ON DELETE SET NULL,
    code            TEXT NOT NULL UNIQUE,        -- ví dụ: T01, VIP-3
    seats           INT NOT NULL CHECK (seats > 0),
    status          table_status NOT NULL DEFAULT 'available',
    note            TEXT
);

-- =====================
-- 3) NHÂN SỰ & CA LÀM
-- =====================

CREATE TABLE IF NOT EXISTS shifts (
    shift_id        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name            TEXT NOT NULL UNIQUE,        -- Sáng/Trưa/Tối
    starts_at       TIME NOT NULL,
    ends_at         TIME NOT NULL,
    CHECK (starts_at <> ends_at)
);

CREATE TABLE IF NOT EXISTS staff_shift_assignments (
    assignment_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    staff_id        BIGINT NOT NULL REFERENCES staff(staff_id) ON UPDATE CASCADE ON DELETE CASCADE,
    shift_id        BIGINT NOT NULL REFERENCES shifts(shift_id) ON UPDATE CASCADE ON DELETE CASCADE,
    work_date       DATE NOT NULL,
    role_at_shift   TEXT,
    UNIQUE (staff_id, shift_id, work_date)
);

CREATE TABLE IF NOT EXISTS attendance (
    attendance_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    staff_id        BIGINT NOT NULL REFERENCES staff(staff_id) ON UPDATE CASCADE ON DELETE CASCADE,
    clock_in        TIMESTAMPTZ NOT NULL,
    clock_out       TIMESTAMPTZ,
    note            TEXT,
    CHECK (clock_out IS NULL OR clock_out >= clock_in)
);

-- =====================
-- 4) THỰC ĐƠN
-- =====================

CREATE TABLE IF NOT EXISTS taxes (
    tax_id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name            TEXT NOT NULL UNIQUE,
    rate            NUMERIC(5,2) NOT NULL CHECK (rate >= 0),  -- %
    inclusive       BOOLEAN NOT NULL DEFAULT FALSE             -- Thuế đã bao gồm trong giá
);

CREATE TABLE IF NOT EXISTS menu_categories (
    category_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name            TEXT NOT NULL UNIQUE,
    parent_id       BIGINT REFERENCES menu_categories(category_id) ON UPDATE CASCADE ON DELETE SET NULL
);

CREATE TABLE IF NOT EXISTS menu_items (
    item_id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    category_id     BIGINT REFERENCES menu_categories(category_id) ON UPDATE CASCADE ON DELETE SET NULL,
    name            TEXT NOT NULL,
    sku             TEXT UNIQUE,
    description     TEXT,
    price           NUMERIC(12,2) NOT NULL CHECK (price >= 0),
    tax_id          BIGINT REFERENCES taxes(tax_id) ON UPDATE CASCADE,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    kitchen_station TEXT,                      -- ví dụ: Grill, Bar, Sushi
    prep_time_min   INT DEFAULT 0 CHECK (prep_time_min >= 0),
    can_discount    BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_menu_items_name ON menu_items (name);

-- Nhóm tuỳ chọn (modifiers) & item trong nhóm
CREATE TABLE IF NOT EXISTS option_groups (
    group_id        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name            TEXT NOT NULL,
    required        BOOLEAN NOT NULL DEFAULT FALSE,
    min_select      INT NOT NULL DEFAULT 0,
    max_select      INT NOT NULL DEFAULT 1,
    UNIQUE(name)
);

CREATE TABLE IF NOT EXISTS option_items (
    option_id       BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    group_id        BIGINT NOT NULL REFERENCES option_groups(group_id) ON UPDATE CASCADE ON DELETE CASCADE,
    name            TEXT NOT NULL,
    price_delta     NUMERIC(12,2) NOT NULL DEFAULT 0,
    is_default      BOOLEAN NOT NULL DEFAULT FALSE
);

-- Ánh xạ item -> nhóm tuỳ chọn
CREATE TABLE IF NOT EXISTS menu_item_option_groups (
    item_id         BIGINT NOT NULL REFERENCES menu_items(item_id) ON UPDATE CASCADE ON DELETE CASCADE,
    group_id        BIGINT NOT NULL REFERENCES option_groups(group_id) ON UPDATE CASCADE ON DELETE CASCADE,
    PRIMARY KEY (item_id, group_id)
);

-- Khuyến mại/giảm giá
CREATE TABLE IF NOT EXISTS discounts (
    discount_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name            TEXT NOT NULL,
    d_type          discount_type NOT NULL,
    value           NUMERIC(12,2) NOT NULL CHECK (value >= 0),
    start_date      DATE,
    end_date        DATE,
    min_order_total NUMERIC(12,2) DEFAULT 0,
    auto_apply      BOOLEAN NOT NULL DEFAULT FALSE,
    code            TEXT UNIQUE
);

-- =====================
-- 5) ĐẶT BÀN
-- =====================

CREATE TABLE IF NOT EXISTS reservations (
    reservation_id  BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id     BIGINT REFERENCES customers(customer_id) ON UPDATE CASCADE ON DELETE SET NULL,
    table_id        BIGINT REFERENCES restaurant_tables(table_id) ON UPDATE CASCADE ON DELETE SET NULL,
    reserved_for    TIMESTAMPTZ NOT NULL,
    party_size      INT NOT NULL CHECK (party_size > 0),
    status          reservation_status NOT NULL DEFAULT 'pending',
    note            TEXT,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_reservations_reserved_for ON reservations (reserved_for);

-- =====================
-- 6) ORDER & THANH TOÁN
-- =====================

CREATE TABLE IF NOT EXISTS orders (
    order_id        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code            TEXT UNIQUE,
    opened_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    closed_at       TIMESTAMPTZ,
    status          order_status NOT NULL DEFAULT 'open',
    channel         order_channel NOT NULL DEFAULT 'dine_in',
    table_id        BIGINT REFERENCES restaurant_tables(table_id) ON UPDATE CASCADE ON DELETE SET NULL,
    customer_id     BIGINT REFERENCES customers(customer_id) ON UPDATE CASCADE ON DELETE SET NULL,
    staff_id        BIGINT REFERENCES staff(staff_id) ON UPDATE CASCADE ON DELETE SET NULL, -- NV phục vụ
    tax_mode_inclusive BOOLEAN NOT NULL DEFAULT FALSE,
    subtotal        NUMERIC(12,2) NOT NULL DEFAULT 0,
    tax_total       NUMERIC(12,2) NOT NULL DEFAULT 0,
    discount_total  NUMERIC(12,2) NOT NULL DEFAULT 0,
    service_charge_total NUMERIC(12,2) NOT NULL DEFAULT 0,
    total_due       NUMERIC(12,2) NOT NULL DEFAULT 0,
    payment_status  payment_status NOT NULL DEFAULT 'unpaid',
    notes           TEXT
);

CREATE INDEX IF NOT EXISTS idx_orders_status ON orders (status);
CREATE INDEX IF NOT EXISTS idx_orders_opened_at ON orders (opened_at);

CREATE TABLE IF NOT EXISTS order_items (
    order_item_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id        BIGINT NOT NULL REFERENCES orders(order_id) ON UPDATE CASCADE ON DELETE CASCADE,
    item_id         BIGINT NOT NULL REFERENCES menu_items(item_id) ON UPDATE CASCADE,
    qty             NUMERIC(12,3) NOT NULL CHECK (qty > 0),
    unit_price      NUMERIC(12,2) NOT NULL CHECK (unit_price >= 0),
    line_total      NUMERIC(12,2) NOT NULL CHECK (line_total >= 0),
    status          line_status NOT NULL DEFAULT 'ordered',
    notes           TEXT
);

CREATE INDEX IF NOT EXISTS idx_order_items_order ON order_items (order_id);

CREATE TABLE IF NOT EXISTS order_item_modifiers (
    order_item_modifier_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_item_id   BIGINT NOT NULL REFERENCES order_items(order_item_id) ON UPDATE CASCADE ON DELETE CASCADE,
    option_id       BIGINT NOT NULL REFERENCES option_items(option_id) ON UPDATE CASCADE,
    price_delta     NUMERIC(12,2) NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS order_discounts (
    order_discount_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id        BIGINT NOT NULL REFERENCES orders(order_id) ON UPDATE CASCADE ON DELETE CASCADE,
    discount_id     BIGINT NOT NULL REFERENCES discounts(discount_id) ON UPDATE CASCADE,
    amount          NUMERIC(12,2) NOT NULL CHECK (amount >= 0)
);

CREATE TABLE IF NOT EXISTS payments (
    payment_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id        BIGINT NOT NULL REFERENCES orders(order_id) ON UPDATE CASCADE ON DELETE CASCADE,
    method          payment_method NOT NULL,
    amount          NUMERIC(12,2) NOT NULL CHECK (amount >= 0),
    paid_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    ref_code        TEXT,
    staff_id        BIGINT REFERENCES staff(staff_id) ON UPDATE CASCADE,
    is_change       BOOLEAN NOT NULL DEFAULT FALSE -- tiền thừa trả khách
);

-- =====================
-- 7) KITCHEN DISPLAY (KDS)
-- =====================

CREATE TABLE IF NOT EXISTS kitchen_tickets (
    ticket_id       BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id        BIGINT NOT NULL REFERENCES orders(order_id) ON UPDATE CASCADE ON DELETE CASCADE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    station         TEXT,      -- bếp/bar
    status          TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','in_progress','ready','delivered','voided'))
);

CREATE TABLE IF NOT EXISTS kitchen_ticket_items (
    kt_item_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    ticket_id       BIGINT NOT NULL REFERENCES kitchen_tickets(ticket_id) ON UPDATE CASCADE ON DELETE CASCADE,
    order_item_id   BIGINT NOT NULL REFERENCES order_items(order_item_id) ON UPDATE CASCADE ON DELETE CASCADE,
    status          TEXT NOT NULL DEFAULT 'queued' CHECK (status IN ('queued','preparing','ready','served','voided'))
);

-- =====================
-- 8) KHO & NGUYÊN LIỆU
-- =====================

CREATE TABLE IF NOT EXISTS suppliers (
    supplier_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name            TEXT NOT NULL UNIQUE,
    phone           TEXT,
    email           TEXT,
    address         TEXT
);

CREATE TABLE IF NOT EXISTS ingredients (
    ingredient_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name            TEXT NOT NULL UNIQUE,
    unit            TEXT NOT NULL,                 -- đơn vị kho: g, kg, ml, l, pcs...
    current_qty     NUMERIC(14,3) NOT NULL DEFAULT 0, -- tồn kho hiện tại
    avg_cost        NUMERIC(12,4) NOT NULL DEFAULT 0, -- giá vốn bình quân
    min_qty         NUMERIC(14,3) DEFAULT 0,          -- ngưỡng cảnh báo
    is_active       BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE IF NOT EXISTS purchase_orders (
    po_id           BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    supplier_id     BIGINT NOT NULL REFERENCES suppliers(supplier_id) ON UPDATE CASCADE,
    po_date         DATE NOT NULL DEFAULT CURRENT_DATE,
    status          po_status NOT NULL DEFAULT 'draft',
    expected_date   DATE,
    received_at     TIMESTAMPTZ,
    note            TEXT
);

CREATE TABLE IF NOT EXISTS purchase_order_lines (
    po_line_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    po_id           BIGINT NOT NULL REFERENCES purchase_orders(po_id) ON UPDATE CASCADE ON DELETE CASCADE,
    ingredient_id   BIGINT NOT NULL REFERENCES ingredients(ingredient_id) ON UPDATE CASCADE,
    qty             NUMERIC(14,3) NOT NULL CHECK (qty > 0),
    unit_cost       NUMERIC(12,4) NOT NULL CHECK (unit_cost >= 0)
);

CREATE TABLE IF NOT EXISTS inventory_batches (
    batch_id        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    ingredient_id   BIGINT NOT NULL REFERENCES ingredients(ingredient_id) ON UPDATE CASCADE,
    batch_code      TEXT,
    qty             NUMERIC(14,3) NOT NULL CHECK (qty >= 0),
    unit_cost       NUMERIC(12,4) NOT NULL CHECK (unit_cost >= 0),
    received_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expiry_date     DATE
);

CREATE TABLE IF NOT EXISTS stock_movements (
    movement_id     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    ingredient_id   BIGINT NOT NULL REFERENCES ingredients(ingredient_id) ON UPDATE CASCADE,
    qty_change      NUMERIC(14,3) NOT NULL, -- + nhập, - xuất
    reason          stock_reason NOT NULL,
    ref_table       TEXT,
    ref_id          BIGINT,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    note            TEXT
);

CREATE INDEX IF NOT EXISTS idx_stock_movements_ingredient ON stock_movements (ingredient_id, created_at);

-- Công thức món (Recipe / BOM)
CREATE TABLE IF NOT EXISTS recipes (
    recipe_id       BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    item_id         BIGINT NOT NULL UNIQUE REFERENCES menu_items(item_id) ON UPDATE CASCADE ON DELETE CASCADE,
    yield_qty       NUMERIC(14,3) NOT NULL DEFAULT 1,  -- sản lượng 1 suất
    yield_unit      TEXT NOT NULL DEFAULT 'portion'
);

CREATE TABLE IF NOT EXISTS recipe_ingredients (
    recipe_ing_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    recipe_id       BIGINT NOT NULL REFERENCES recipes(recipe_id) ON UPDATE CASCADE ON DELETE CASCADE,
    ingredient_id   BIGINT NOT NULL REFERENCES ingredients(ingredient_id) ON UPDATE CASCADE,
    qty_per_yield   NUMERIC(14,3) NOT NULL CHECK (qty_per_yield >= 0)
);

-- =====================
-- 9) AUDIT đơn giản
-- =====================
CREATE TABLE IF NOT EXISTS audit_log (
    audit_id        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    entity          TEXT NOT NULL,
    entity_id       BIGINT,
    action          TEXT NOT NULL, -- INSERT/UPDATE/DELETE
    changed_by      BIGINT REFERENCES staff(staff_id),
    changed_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    details         JSONB
);

-- =====================
-- 10) HÀM & TRIGGER HỖ TRỢ
-- =====================

-- Cập nhật tồn kho và giá vốn bình quân sau mỗi phát sinh
CREATE OR REPLACE FUNCTION fn_apply_stock_movement() RETURNS TRIGGER AS $$
DECLARE
    new_qty NUMERIC(14,3);
BEGIN
    -- Cộng dồn vào bảng ingredients.current_qty
    UPDATE ingredients
       SET current_qty = current_qty + NEW.qty_change
     WHERE ingredient_id = NEW.ingredient_id;

    -- Nếu là nhập hàng (purchase) và qty_change > 0: cập nhật avg_cost theo bình quân gia quyền
    IF NEW.reason = 'purchase' AND NEW.qty_change > 0 THEN
        SELECT current_qty INTO new_qty FROM ingredients WHERE ingredient_id = NEW.ingredient_id;
        -- avg_cost = (tồn * giá_cũ + nhập * giá_mới) / (tồn + nhập)
        UPDATE ingredients
           SET avg_cost = CASE 
                            WHEN (new_qty) > 0 
                            THEN ((new_qty - NEW.qty_change) * avg_cost + NEW.qty_change * COALESCE(
                                    (SELECT unit_cost FROM inventory_batches 
                                      WHERE ingredient_id = NEW.ingredient_id 
                                      ORDER BY received_at DESC, batch_id DESC LIMIT 1), 0)
                                 ) / new_qty
                            ELSE avg_cost
                          END
         WHERE ingredient_id = NEW.ingredient_id;
    END IF;
    RETURN NEW;
END; $$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_apply_stock_movement ON stock_movements;
CREATE TRIGGER trg_apply_stock_movement
AFTER INSERT ON stock_movements
FOR EACH ROW EXECUTE FUNCTION fn_apply_stock_movement();

-- Nhận hàng: chuyển PO -> received, tạo batches + stock_movements
CREATE OR REPLACE FUNCTION fn_receive_purchase_order(p_po_id BIGINT) RETURNS VOID AS $$
DECLARE
    r RECORD;
BEGIN
    UPDATE purchase_orders SET status='received', received_at = NOW() WHERE po_id = p_po_id;

    FOR r IN 
        SELECT pol.ingredient_id, pol.qty, pol.unit_cost
          FROM purchase_order_lines pol
         WHERE pol.po_id = p_po_id
    LOOP
        INSERT INTO inventory_batches (ingredient_id, batch_code, qty, unit_cost)
        VALUES (r.ingredient_id, CONCAT('PO', p_po_id, '-DT', to_char(NOW(),'YYYYMMDDHH24MISS')), r.qty, r.unit_cost);

        INSERT INTO stock_movements (ingredient_id, qty_change, reason, ref_table, ref_id, note)
        VALUES (r.ingredient_id, r.qty, 'purchase', 'purchase_orders', p_po_id, 'Nhập hàng từ PO');
    END LOOP;
END; $$ LANGUAGE plpgsql;

-- Tiêu hao NL khi thêm order_item dựa trên recipe
CREATE OR REPLACE FUNCTION fn_consume_ingredients_from_order_item(p_order_item_id BIGINT) RETURNS VOID AS $$
DECLARE
    r RECORD;
    v_qty NUMERIC(14,3);
BEGIN
    -- số lượng suất bán
    SELECT qty INTO v_qty FROM order_items WHERE order_item_id = p_order_item_id;
    -- duyệt nguyên liệu theo recipe
    FOR r IN
        SELECT ri.ingredient_id, ri.qty_per_yield
          FROM recipe_ingredients ri
          JOIN recipes re ON re.recipe_id = ri.recipe_id
          JOIN order_items oi ON oi.item_id = re.item_id
         WHERE oi.order_item_id = p_order_item_id
    LOOP
        INSERT INTO stock_movements (ingredient_id, qty_change, reason, ref_table, ref_id, note)
        VALUES (r.ingredient_id, - (r.qty_per_yield * v_qty), 'consumption', 'order_items', p_order_item_id, 'Tiêu hao theo recipe');
    END LOOP;
END; $$ LANGUAGE plpgsql;

-- Rollback tiêu hao khi xóa order_item
CREATE OR REPLACE FUNCTION fn_rollback_consume_from_order_item(p_order_item_id BIGINT) RETURNS VOID AS $$
BEGIN
    -- Ghi bù lại (dương) đúng tổng đã tiêu hao trước đó
    INSERT INTO stock_movements (ingredient_id, qty_change, reason, ref_table, ref_id, note)
    SELECT ingredient_id, -qty_change AS qty_change, 'adjustment', 'order_items', p_order_item_id, 'Hoàn trả do xóa dòng order'
      FROM stock_movements
     WHERE ref_table = 'order_items' AND ref_id = p_order_item_id AND reason = 'consumption';
END; $$ LANGUAGE plpgsql;

-- Trigger tự động tiêu hao khi thêm/sửa/xóa order_items
CREATE OR REPLACE FUNCTION trg_order_items_consume_i() RETURNS TRIGGER AS $$
BEGIN
    PERFORM fn_consume_ingredients_from_order_item(NEW.order_item_id);
    RETURN NEW;
END; $$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION trg_order_items_consume_u() RETURNS TRIGGER AS $$
BEGIN
    -- nếu thay đổi qty -> điều chỉnh phần chênh lệch
    IF NEW.qty <> OLD.qty THEN
        -- hoàn trả cũ
        PERFORM fn_rollback_consume_from_order_item(OLD.order_item_id);
        -- tiêu hao mới
        PERFORM fn_consume_ingredients_from_order_item(NEW.order_item_id);
    END IF;
    RETURN NEW;
END; $$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION trg_order_items_consume_d() RETURNS TRIGGER AS $$
BEGIN
    PERFORM fn_rollback_consume_from_order_item(OLD.order_item_id);
    RETURN OLD;
END; $$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS order_items_consume_i ON order_items;
CREATE TRIGGER order_items_consume_i
AFTER INSERT ON order_items
FOR EACH ROW EXECUTE FUNCTION trg_order_items_consume_i();

DROP TRIGGER IF EXISTS order_items_consume_u ON order_items;
CREATE TRIGGER order_items_consume_u
AFTER UPDATE OF qty ON order_items
FOR EACH ROW EXECUTE FUNCTION trg_order_items_consume_u();

DROP TRIGGER IF EXISTS order_items_consume_d ON order_items;
CREATE TRIGGER order_items_consume_d
AFTER DELETE ON order_items
FOR EACH ROW EXECUTE FUNCTION trg_order_items_consume_d();

-- =====================
-- 11) VIEW THỐNG KÊ
-- =====================

CREATE OR REPLACE VIEW vw_sales_summary_by_day AS
SELECT
    date_trunc('day', opened_at)::date AS sale_date,
    COUNT(*) AS orders_count,
    SUM(subtotal) AS subtotal_sum,
    SUM(tax_total) AS tax_sum,
    SUM(discount_total) AS discount_sum,
    SUM(service_charge_total) AS service_sum,
    SUM(total_due) AS revenue_sum
FROM orders
GROUP BY 1
ORDER BY 1;

CREATE OR REPLACE VIEW vw_top_items AS
SELECT
    mi.item_id,
    mi.name,
    SUM(oi.qty) AS total_qty,
    SUM(oi.line_total) AS total_amount
FROM order_items oi
JOIN menu_items mi ON mi.item_id = oi.item_id
GROUP BY mi.item_id, mi.name
ORDER BY total_qty DESC;

-- =====================
-- 12) DỮ LIỆU MẪU TỐI THIỂU
-- =====================

INSERT INTO roles (name, description) VALUES
('Cashier','Thu ngân'),
('Waiter','Phục vụ'),
('Chef','Đầu bếp'),
('Manager','Quản lý')
ON CONFLICT DO NOTHING;

INSERT INTO staff (full_name, phone, email, role_id, pin_code) VALUES
('Nguyen Van A','0900000001','a@example.com',(SELECT role_id FROM roles WHERE name='Manager'),'1234'),
('Tran Thi B','0900000002','b@example.com',(SELECT role_id FROM roles WHERE name='Cashier'),'2222'),
('Le Van C','0900000003','c@example.com',(SELECT role_id FROM roles WHERE name='Chef'),'3333')
ON CONFLICT DO NOTHING;

INSERT INTO dining_areas (name) VALUES ('Tầng 1'),('Tầng 2'),('VIP') ON CONFLICT DO NOTHING;

INSERT INTO restaurant_tables (area_id, code, seats) VALUES
((SELECT area_id FROM dining_areas WHERE name='Tầng 1'),'T01',4),
((SELECT area_id FROM dining_areas WHERE name='Tầng 1'),'T02',4),
((SELECT area_id FROM dining_areas WHERE name='Tầng 2'),'T05',6),
((SELECT area_id FROM dining_areas WHERE name='VIP'),'VIP-1',8)
ON CONFLICT DO NOTHING;

INSERT INTO taxes (name, rate, inclusive) VALUES
('VAT 8%', 8, FALSE)
ON CONFLICT DO NOTHING;

INSERT INTO menu_categories (name) VALUES
('Món chính'),('Đồ uống')
ON CONFLICT DO NOTHING;

INSERT INTO menu_items (category_id, name, price, tax_id, kitchen_station) VALUES
((SELECT category_id FROM menu_categories WHERE name='Món chính'),'Phở bò', 45000, (SELECT tax_id FROM taxes WHERE name='VAT 8%'),'Kitchen'),
((SELECT category_id FROM menu_categories WHERE name='Đồ uống'),'Trà đá', 3000, (SELECT tax_id FROM taxes WHERE name='VAT 8%'),'Bar')
ON CONFLICT DO NOTHING;

INSERT INTO ingredients (name, unit, current_qty, avg_cost) VALUES
('Bánh phở','g', 50000, 0.1),
('Thịt bò','g', 30000, 0.35),
('Hành lá','g', 5000, 0.05),
('Nước dùng','ml', 100000, 0.02),
('Đá viên','g', 20000, 0.005),
('Trà mạn','g', 5000, 0.02)
ON CONFLICT DO NOTHING;

-- Recipe cho Phở bò
INSERT INTO recipes (item_id, yield_qty, yield_unit)
SELECT item_id, 1, 'tô' FROM menu_items WHERE name='Phở bò'
ON CONFLICT DO NOTHING;

INSERT INTO recipe_ingredients (recipe_id, ingredient_id, qty_per_yield)
SELECT r.recipe_id, i.ingredient_id, x.qty FROM recipes r
JOIN menu_items m ON m.item_id = r.item_id AND m.name='Phở bò'
JOIN LATERAL ( VALUES
    ((SELECT ingredient_id FROM ingredients WHERE name='Bánh phở'), 180.0),
    ((SELECT ingredient_id FROM ingredients WHERE name='Thịt bò'), 120.0),
    ((SELECT ingredient_id FROM ingredients WHERE name='Hành lá'), 5.0),
    ((SELECT ingredient_id FROM ingredients WHERE name='Nước dùng'), 350.0)
) AS x(ingredient_id, qty) ON TRUE
JOIN ingredients i ON i.ingredient_id = x.ingredient_id
ON CONFLICT DO NOTHING;

-- =====================
-- 13) RÀNG BUỘC NGHIỆP VỤ BỔ SUNG
-- =====================

-- Giá trị đơn hàng tính toán (có thể do app tính), ở DB đặt CHECK cơ bản
ALTER TABLE orders
    ADD CONSTRAINT chk_totals_nonnegative CHECK (subtotal >= 0 AND tax_total >= 0 AND discount_total >= 0 AND service_charge_total >= 0 AND total_due >= 0);

-- Không cho đóng order khi chưa thanh toán đủ (trigger mẫu)
CREATE OR REPLACE FUNCTION fn_prevent_close_unpaid() RETURNS TRIGGER AS $$
DECLARE
    paid NUMERIC(12,2);
BEGIN
    IF NEW.status IN ('completed','served') THEN
        SELECT COALESCE(SUM(amount),0) INTO paid FROM payments WHERE order_id = NEW.order_id AND is_change = FALSE;
        IF paid < NEW.total_due THEN
            RAISE EXCEPTION 'Không thể hoàn tất đơn hàng: chưa thanh toán đủ. Đã trả: %, Cần: %', paid, NEW.total_due;
        END IF;
    END IF;
    RETURN NEW;
END; $$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_prevent_close_unpaid ON orders;
CREATE TRIGGER trg_prevent_close_unpaid
BEFORE UPDATE OF status ON orders
FOR EACH ROW EXECUTE FUNCTION fn_prevent_close_unpaid();

-- =====================
-- HOÀN TẤT SCHEMA
-- =====================

-- Gợi ý quyền tối thiểu (tuỳ hệ thống phân quyền thực tế)
-- GRANT USAGE ON SCHEMA restaurant TO app_user;
-- GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA restaurant TO app_user;
-- ALTER DEFAULT PRIVILEGES IN SCHEMA restaurant GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO app_user;
