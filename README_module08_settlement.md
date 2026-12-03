# Module 08 – Streaming Settlement Report

## How to run

1. Open `module08_settlement_mysql_fixed.sql` in MySQL Workbench (database: `plsql_capstone`, MySQL 8.0+).
2. Press **Ctrl+Shift+Enter** to run the whole script (not a single selected line).
3. Check the Output panel: every line should show a green tick.
4. Compare each result tab with the "expect" comment above its query.

The file is standalone and safe to re-run.

---

**Goal:** produce a settlement report (gross, discount, net) for orders, using the customer tier.

**Oracle to MySQL:** `PIPELINED` function and object type become a **VIEW** plus a **stored procedure**.

**What it creates**
- Function `fn_tier_discount`: PLATINUM = 15%, GOLD = 8%, anything else = 0%.
- View `v_settlement`: order, customer, status, gross, discount and net amounts.
- Procedure `sp_stream_settlement_rpt(p_status)`: returns the report rows for one status.
- Test data: customers 801 (PLATINUM), 802 (GOLD), 803 (SILVER) and orders 901 to 905.

**Tests and expected results**

| Test | What it checks | Expected |
|------|----------------|----------|
| Q1 | All READY orders | 4 rows: 901 = 1000.00 / 150.00 / 850.00, 902 = 2000.00 / 160.00 / 1840.00, 903 = 500.00 / 0.00 / 500.00, 905 = 1234.56 / 98.76 / 1135.80 |
| Q2 | Totals from the view | 4 rows / 4734.56 / 408.76 / 4325.80 |
| Q3 | Stop early with LIMIT 2 | Exactly 2 rows |
| Q4 | Join report to customers | 801 = 850.00, 802 = 2975.80, 803 = 500.00 |
| Q5 | HOLD status | Order 904: 300.00 / 45.00 / 255.00 |

Note: Q1 and Q2 totals are exact only if no other READY orders exist from other modules.

---

## Troubleshooting

| Error | Cause | Fix |
|-------|-------|-----|
| 1364 `Field 'credit_limit' doesn't have a default value` | An older `customers_tier` table already exists with no default on that column | Already handled: the inserts now fill `credit_limit` and `current_exposure` |
| 1364 or 1054 on another column | Old `orders_hdr` or `customers_tier` has extra or different columns | Un-comment the two `DROP TABLE` lines near the top of the file, run once, then comment them again |
| 1451 / 1452 foreign key error | Child rows (orders) left for a customer being deleted or inserted | Already handled: orders are deleted before customers |
| 1175 safe update mode | A single line was run instead of the whole script | Run the full script with Ctrl+Shift+Enter |
| 1418 function not deterministic | A different version of the function is being run | Re-run the file so the functions are re-created |
| Event never runs | Scheduler is off | `SET GLOBAL event_scheduler = ON;` (admin rights needed) |
