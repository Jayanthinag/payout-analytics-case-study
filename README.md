# Payout Performance & Revenue Analytics

**Jayanthi N | Independent case study using simulated data**

This is not Cashfree work and uses no Cashfree data. The sample has a bank fault deliberately built in, to show that the method can find it.

Open the GitHub Pages link for this repository to read the case study.

## Question
Why did payout success fall from 96.15% to 93.83% in November 2026?

## Findings
- About 97% of the drop comes from IMPS payouts.
- IMPS timeouts at Banks C and D rose from about 2% to about 24%.
- At an assumed 10 million attempts a month, up to Rs 17 lakh in monthly fees is exposed (before retries).

## Recommendations
Rail and bank alerts, bank-health routing with duplicate-payment safeguards, and an A/B test before rollout.

## Files
| File | Contents |
|---|---|
| `payout_analysis.sql` | SQLite queries |
| `payout_transactions.csv` | Simulated payouts |
| `payout_merchants.csv` | Simulated merchants |

## How to run
In the `sqlite3` shell:

```
CREATE TABLE transactions(transaction_id TEXT,merchant_id TEXT,transaction_date TEXT,payment_rail TEXT,beneficiary_bank TEXT,transaction_amount REAL,transaction_status TEXT,failure_reason TEXT,transaction_fee REAL,api_response_time_ms INTEGER);
CREATE TABLE merchants(merchant_id TEXT PRIMARY KEY,merchant_segment TEXT,onboarded_date TEXT,bav_enabled INTEGER);
.mode csv
.import --skip 1 payout_transactions.csv transactions
.import --skip 1 payout_merchants.csv merchants
UPDATE transactions SET failure_reason = NULL WHERE failure_reason = '';
.mode column
.headers on
.read payout_analysis.sql
```
