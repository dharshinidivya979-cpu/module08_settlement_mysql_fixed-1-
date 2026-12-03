-- =====================================================================
-- MODULE 08 (MySQL 8 / Workbench): STREAMING SETTLEMENT REPORT
-- View + stored procedure replace Oracle PIPELINED functions.
-- Run all: Ctrl+Shift+Enter. Safe to re-run (standalone file).
-- If it fails because orders_hdr / customers_tier came from another module
-- with different columns, un-comment the 2 DROP TABLE lines below, run once,
-- then comment them again.
-- =====================================================================
SET SQL_SAFE_UPDATES = 0;
CREATE DATABASE IF NOT EXISTS plsql_capstone;
USE plsql_capstone;

-- DROP TABLE IF EXISTS orders_hdr;
-- DROP TABLE IF EXISTS customers_tier;

-- ---------- CLEAN UP ----------
DROP PROCEDURE IF EXISTS sp_stream_settlement_rpt;
DROP VIEW IF EXISTS v_settlement;
DROP FUNCTION IF EXISTS fn_tier_discount;
DROP PROCEDURE IF EXISTS sp_add_col_if_missing;

-- ---------- 1. HELPER: add a column only when it is missing ----------
DELIMITER $$
CREATE PROCEDURE sp_add_col_if_missing (IN p_tab VARCHAR(64), IN p_col VARCHAR(64), IN p_def VARCHAR(200))
BEGIN
  DECLARE CONTINUE HANDLER FOR 1060 SET @col_existed = 1;   -- 1060 = duplicate column
  SET @ddl = CONCAT('ALTER TABLE `', p_tab, '` ADD COLUMN `', p_col, '` ', p_def);
  PREPARE s FROM @ddl;
  EXECUTE s;
  DEALLOCATE PREPARE s;
END$$
DELIMITER ;

-- ---------- TABLES ----------
CREATE TABLE IF NOT EXISTS customers_tier (
  customer_id      INT           NOT NULL PRIMARY KEY,
  credit_limit     DECIMAL(14,2) NOT NULL DEFAULT 0,
  current_exposure DECIMAL(14,2) NOT NULL DEFAULT 0
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS orders_hdr (
  order_id     INT           NOT NULL PRIMARY KEY,
  customer_id  INT           NOT NULL,
  total_amount DECIMAL(14,2) NOT NULL DEFAULT 0,
  CONSTRAINT fk_hdr_cust FOREIGN KEY (customer_id) REFERENCES customers_tier(customer_id)
) ENGINE=InnoDB;

CALL sp_add_col_if_missing('customers_tier', 'tier_code',    'VARCHAR(10) NOT NULL DEFAULT ''STANDARD''');
CALL sp_add_col_if_missing('orders_hdr',     'order_status', 'VARCHAR(12) NOT NULL DEFAULT ''NEW''');

-- ---------- FUNCTIONS ----------
DELIMITER $$

CREATE FUNCTION fn_tier_discount (p_tier_code VARCHAR(10)) RETURNS DECIMAL(5,2)
  DETERMINISTIC NO SQL
  RETURN CASE UPPER(p_tier_code)
           WHEN 'PLATINUM' THEN 0.15
           WHEN 'GOLD'     THEN 0.08
           ELSE 0.00
         END$$

DELIMITER ;

-- ---------- 8.1 VIEW + PROCEDURE -------------------------------------
CREATE VIEW v_settlement AS
SELECT o.order_id,
       o.customer_id,
       o.order_status,
       o.total_amount                                                  AS gross_amount,
       ROUND(o.total_amount * fn_tier_discount(c.tier_code), 2)        AS discount_amt,
       ROUND(o.total_amount * (1 - fn_tier_discount(c.tier_code)), 2)  AS net_amount
FROM   orders_hdr o
JOIN   customers_tier c ON c.customer_id = o.customer_id;

DELIMITER $$
CREATE PROCEDURE sp_stream_settlement_rpt (IN p_status VARCHAR(12))
BEGIN
  SELECT order_id, customer_id, gross_amount, discount_amt, net_amount
  FROM   v_settlement
  WHERE  order_status = p_status
  ORDER  BY order_id;
END$$
DELIMITER ;

-- ---------- 8.2 TEST DATA (child rows first, then parent rows) -------
DELETE FROM orders_hdr     WHERE order_id BETWEEN 901 AND 905 OR customer_id BETWEEN 801 AND 803;
DELETE FROM customers_tier WHERE customer_id BETWEEN 801 AND 803;

INSERT INTO customers_tier (customer_id, credit_limit, current_exposure, tier_code) VALUES
  (801, 0, 0, 'PLATINUM'), (802, 0, 0, 'GOLD'), (803, 0, 0, 'SILVER');

INSERT INTO orders_hdr (order_id, customer_id, total_amount, order_status) VALUES
  (901, 801, 1000.00, 'READY'),
  (902, 802, 2000.00, 'READY'),
  (903, 803,  500.00, 'READY'),
  (904, 801,  300.00, 'HOLD'),
  (905, 802, 1234.56, 'READY');

-- ---------- 8.3 TESTS -------------------------------------------------
-- Q1: all READY orders (expect 4 rows)
--   901: 1000.00 / 150.00 / 850.00     902: 2000.00 / 160.00 / 1840.00
--   903:  500.00 /   0.00 / 500.00     905: 1234.56 /  98.76 / 1135.80
CALL sp_stream_settlement_rpt('READY');

-- Q2: aggregate straight from the view (expect 4 / 4734.56 / 408.76 / 4325.80)
-- (exact only if no other READY orders exist from other modules)
SELECT COUNT(*) AS rows_cnt, SUM(gross_amount) AS gross, SUM(discount_amt) AS disc, SUM(net_amount) AS net
FROM v_settlement WHERE order_status = 'READY';

-- Q3: stop early (expect exactly 2 rows)
SELECT * FROM v_settlement WHERE order_status = 'READY' ORDER BY order_id LIMIT 2;

-- Q4: join the report to a table (expect 801 = 850, 802 = 2975.80, 803 = 500)
SELECT s.customer_id, c.tier_code, SUM(s.net_amount) AS net_total
FROM   v_settlement s
JOIN   customers_tier c ON c.customer_id = s.customer_id
WHERE  s.order_status = 'READY'
  AND  s.customer_id BETWEEN 801 AND 803
GROUP  BY s.customer_id, c.tier_code
ORDER  BY s.customer_id;

-- Q5: different status (expect order 904: 300.00 / 45.00 / 255.00)
CALL sp_stream_settlement_rpt('HOLD');

