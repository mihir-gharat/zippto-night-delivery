# Zippto night delivery analysis

Is midnight-to-4 AM delivery worth it, and should night delivery stay free?

**Finding:** night orders lose Rs 21.52 each (day: +Rs 97.17). Free night delivery lowers
night margin by Rs 24.60 per order, and its order lift fell from 37% to 0% in 8 weeks.

## Files
- `zippto_analysis.ipynb`: cleaning, unit economics, 12 answers, experiment readout, Power BI export
- `zippto_queries.sql`: the 12 business questions in MySQL 8

## How to run
1. Put the raw data files of the case study in the same folder as the notebook (not included here).
2. `pip install pandas numpy scipy jupyter`, then run all cells.
3. In MySQL, load into database `zippto`: `orders_clean.csv` as `orders`, the raw `orders.csv` as `orders_raw`,
   `experiment_assignment.csv`, `stores.csv`, `cost_rider_by_hour.csv`, and `cost_sheet.json` as `cost_sheet`.
4. Run `zippto_queries.sql`.

Built with AI assistance (Gemini, Claude).
