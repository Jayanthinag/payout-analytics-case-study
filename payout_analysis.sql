-- 1 Data quality
SELECT COUNT(*) AS total_rows, COUNT(*)-COUNT(DISTINCT transaction_id) AS duplicate_ids,
 SUM(CASE WHEN transaction_status='FAILED' AND failure_reason IS NULL THEN 1 ELSE 0 END) AS failed_no_reason,
 SUM(CASE WHEN transaction_amount<=0 THEN 1 ELSE 0 END) AS bad_amounts,
 SUM(CASE WHEN m.merchant_id IS NULL THEN 1 ELSE 0 END) AS orphan_rows
FROM transactions t LEFT JOIN merchants m ON m.merchant_id=t.merchant_id;
-- 2 Monthly KPIs
SELECT substr(transaction_date,1,7) AS month, COUNT(*) AS attempts, SUM(transaction_status='SUCCESS') AS successes,
 ROUND(100.0*SUM(transaction_status='SUCCESS')/COUNT(*),2) AS success_rate,
 ROUND(SUM(CASE WHEN transaction_status='SUCCESS' THEN transaction_amount ELSE 0 END)/1e7,2) AS value_cr,
 SUM(transaction_fee) AS revenue, ROUND(1.0*SUM(transaction_fee)/SUM(transaction_status='SUCCESS'),3) AS rev_per_success,
 COUNT(DISTINCT merchant_id) AS active_merchants, ROUND(1.0*SUM(transaction_status='SUCCESS')/COUNT(DISTINCT merchant_id),1) AS frequency
FROM transactions GROUP BY 1;
-- 3 Weekly trend with anomaly flag
WITH d AS (SELECT transaction_date AS day, 100.0*SUM(transaction_status='SUCCESS')/COUNT(*) AS sr FROM transactions GROUP BY 1),
b AS (SELECT day, sr, AVG(sr) OVER (ORDER BY day ROWS BETWEEN 14 PRECEDING AND 1 PRECEDING) AS base FROM d)
SELECT day, ROUND(sr,2) AS sr, ROUND(base,2) AS trailing_14d, CASE WHEN sr<base-1.5 THEN 'ANOMALY' END AS flag FROM b WHERE sr<base-1.5 ORDER BY day LIMIT 5;
WITH w AS (SELECT strftime('%W',transaction_date) wk, MIN(transaction_date) wk_start, COUNT(*) n, 100.0*SUM(transaction_status='SUCCESS')/COUNT(*) sr FROM transactions WHERE transaction_date>='2026-10-05' AND transaction_date<'2026-11-30' GROUP BY 1)
SELECT wk_start,n,ROUND(sr,2) sr, ROUND(sr-LAG(sr) OVER (ORDER BY wk),2) wow FROM w;
-- 4 Rail decomposition
WITH r AS (SELECT payment_rail, substr(transaction_date,1,7) m, COUNT(*) n, 1.0*SUM(transaction_status='SUCCESS')/COUNT(*) sr, SUM(transaction_fee) rev FROM transactions WHERE transaction_date>='2026-10-01' GROUP BY 1,2)
SELECT o.payment_rail, ROUND(100.0*n.n/SUM(n.n) OVER (),1) AS nov_share, ROUND(100*o.sr,2) AS oct_sr, ROUND(100*n.sr,2) AS nov_sr,
 ROUND(100*(o.sr-n.sr)*n.n/SUM(n.n) OVER (),2) AS rate_effect_pts, o.rev AS oct_rev, n.rev AS nov_rev
FROM r o JOIN r n ON o.payment_rail=n.payment_rail AND o.m='2026-10' AND n.m='2026-11';
-- 5 Failure reasons, IMPS
SELECT failure_reason, ROUND(100.0*SUM(substr(transaction_date,1,7)='2026-10' AND transaction_status='FAILED')/(SELECT COUNT(*) FROM transactions WHERE payment_rail='IMPS' AND substr(transaction_date,1,7)='2026-10'),2) AS oct_pct,
 ROUND(100.0*SUM(substr(transaction_date,1,7)='2026-11' AND transaction_status='FAILED')/(SELECT COUNT(*) FROM transactions WHERE payment_rail='IMPS' AND substr(transaction_date,1,7)='2026-11'),2) AS nov_pct
FROM transactions WHERE payment_rail='IMPS' AND transaction_status='FAILED' GROUP BY 1 ORDER BY nov_pct DESC;
-- 6 IMPS by bank
SELECT beneficiary_bank, ROUND(100.0*SUM(CASE WHEN transaction_date LIKE '2026-10%' THEN failure_reason='BANK_TIMEOUT' END)/SUM(transaction_date LIKE '2026-10%'),2) AS oct_timeout_pct,
 ROUND(100.0*SUM(CASE WHEN transaction_date LIKE '2026-11%' THEN IFNULL(failure_reason,'')='BANK_TIMEOUT' END)/SUM(transaction_date LIKE '2026-11%'),2) AS nov_timeout_pct
FROM transactions WHERE payment_rail='IMPS' GROUP BY 1;
-- 7 Amount band
SELECT CASE WHEN transaction_amount<=1000 THEN '1: up to 1000' WHEN transaction_amount<=25000 THEN '2: 1001-25000' ELSE '3: above 25000' END AS band,
 ROUND(100.0*SUM(CASE WHEN transaction_date LIKE '2026-10%' THEN transaction_status='SUCCESS' END)/SUM(transaction_date LIKE '2026-10%'),2) oct_sr,
 ROUND(100.0*SUM(CASE WHEN transaction_date LIKE '2026-11%' THEN transaction_status='SUCCESS' END)/SUM(transaction_date LIKE '2026-11%'),2) nov_sr
FROM transactions GROUP BY 1;
-- 8 Latency
SELECT substr(transaction_date,1,7) m, CASE WHEN failure_reason='BANK_TIMEOUT' THEN 'timeout' ELSE 'other' END g, ROUND(AVG(api_response_time_ms)) avg_ms FROM transactions WHERE transaction_date>='2026-10-01' GROUP BY 1,2;
-- 9 Segment
SELECT m.merchant_segment, COUNT(DISTINCT t.merchant_id) merchants,
 ROUND(100.0*SUM(CASE WHEN transaction_date LIKE '2026-11%' THEN 1 ELSE 0 END)/(SELECT COUNT(*) FROM transactions WHERE transaction_date LIKE '2026-11%'),1) nov_vol_share,
 ROUND(100.0*SUM(CASE WHEN transaction_date LIKE '2026-11%' THEN transaction_fee ELSE 0 END)/(SELECT SUM(transaction_fee) FROM transactions WHERE transaction_date LIKE '2026-11%'),1) nov_rev_share,
 ROUND(100.0*SUM(CASE WHEN transaction_date LIKE '2026-10%' THEN transaction_status='SUCCESS' END)/SUM(transaction_date LIKE '2026-10%'),2) oct_sr,
 ROUND(100.0*SUM(CASE WHEN transaction_date LIKE '2026-11%' THEN transaction_status='SUCCESS' END)/SUM(transaction_date LIKE '2026-11%'),2) nov_sr
FROM transactions t JOIN merchants m USING(merchant_id) GROUP BY 1;
-- 10 Retention
WITH a AS (SELECT DISTINCT merchant_id, CAST(substr(transaction_date,6,2) AS INT) mo FROM transactions WHERE transaction_status='SUCCESS')
SELECT m.merchant_segment, p.mo+1 AS into_month, COUNT(*) base, COUNT(n.merchant_id) retained, ROUND(100.0*COUNT(n.merchant_id)/COUNT(*),1) retention
FROM a p JOIN merchants m USING(merchant_id) LEFT JOIN a n ON n.merchant_id=p.merchant_id AND n.mo=p.mo+1 WHERE p.mo IN(9,10) GROUP BY 1,2;
-- 11 Activation within 7 days
WITH f AS (SELECT merchant_id, MIN(transaction_date) first_ok FROM transactions WHERE transaction_status='SUCCESS' GROUP BY 1)
SELECT substr(onboarded_date,1,7) cohort, COUNT(*) onboarded, SUM(IFNULL(julianday(first_ok)-julianday(onboarded_date)<=7,0)) activated,
 ROUND(100.0*SUM(IFNULL(julianday(first_ok)-julianday(onboarded_date)<=7,0))/COUNT(*),1) rate FROM merchants m LEFT JOIN f USING(merchant_id) WHERE onboarded_date>='2026-09-01' GROUP BY 1;
-- 12 BAV cross-sell
SELECT bav_enabled, COUNT(DISTINCT m.merchant_id) merchants, COUNT(*) nov_attempts, ROUND(100.0*SUM(IFNULL(failure_reason,'')='INVALID_BENEFICIARY')/COUNT(*),2) invalid_pct FROM transactions t JOIN merchants m USING(merchant_id) WHERE transaction_date LIKE '2026-11%' GROUP BY 1;
-- 13 Merchant priority list
WITH x AS (SELECT merchant_id, SUM(transaction_fee) rev, 100.0*SUM(transaction_status='SUCCESS')/COUNT(*) sr FROM transactions WHERE transaction_date LIKE '2026-11%' GROUP BY 1),
q AS (SELECT *, NTILE(5) OVER (ORDER BY rev DESC) rev_q FROM x)
SELECT CASE WHEN rev_q=1 AND sr<94 THEN 'Rescue' WHEN rev_q=1 THEN 'Protect' WHEN sr<94 THEN 'Fix' ELSE 'Grow' END tier, COUNT(*) merchants, ROUND(100.0*SUM(rev)/(SELECT SUM(rev) FROM x),1) rev_share, ROUND(AVG(sr),1) avg_sr FROM q GROUP BY 1;
