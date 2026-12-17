# What do late deliveries cost an online store?

SQL and Power BI analysis of 96,203 delivered orders from Olist, a Brazilian marketplace (January 2017 to August 2018).

**Late orders were 6.8% of deliveries but received 33% of all 1-2 star reviews.**

![Power BI dashboard, overview page](images/dashboard_overview.png)

![Bad reviews by delay](images/bad_reviews_by_delay.png)

## Findings

| Question | Answer |
|---|---|
| How common is lateness? | 6,531 of 96,203 orders (6.8%) |
| What happens to reviews? | Average score falls from 4.29 on time to 2.27 late |
| When does it get serious? | After 3 days: 1-2 star reviews go from 32% (1-3 days late) to 68% (4-7 days) |
| How many bad reviews are linked to it? | About 3,390 more than the on-time rate would predict |
| When did it happen? | Nov 2017, Feb 2018 and Mar 2018 held 48% of late orders but 22% of all orders |
| Who causes it? | Sellers handed over on time in 72% of late orders; the delay came after that |
| Where? | Ten states with a late rate of 10%+ had 23% of orders but 42% of late ones. Rio de Janeiro alone had 23% of late orders |
| Do late customers come back less? | 1.36% against 1.83% within 180 days, but the gap is not statistically significant (p = 0.08) |

![Late deliveries by month](images/late_by_month.png)

## Dashboard pages

**Where and why orders arrive late**

![Power BI dashboard, where and why page](images/dashboard_where_and_why.png)

**Which sellers and products need attention**

![Power BI dashboard, sellers and products page](images/dashboard_sellers.png)

## Recommendations

1. **Give the ten worst states a more realistic delivery date.** Promising 5 more days there would have cut late orders from 6,531 to 5,637 (14% fewer) with no change in delivery speed. Test it first, since a later date could lose some sales.
2. **Plan carrier capacity for peaks.** Three months produced almost half of all late orders.
3. **Contact customers before day 3 of a delay.** That is the point after which most reviews turn bad.

## How it works

```
Olist CSVs -> PostgreSQL raw tables -> star schema -> 9 analysis queries -> Power BI
```

| File | What it does |
|---|---|
| `sql/01_schema.sql` | Raw tables with keys and checks |
| `sql/02_load.sql` | Loads the CSVs |
| `sql/03_star_schema.sql` | Cleans the data and builds 2 fact and 4 dimension tables |
| `sql/04_analysis.sql` | CTEs, LAG, RANK, NTILE, moving average, what-if |
| `sql/05_export.sql` | Exports the star schema for Power BI |
| `LateDeliveries.pbix` | Power BI dashboard: model, measures and 3 report pages |
| `measures.dax` | All DAX measures in one place |

## Data decisions

- "Late" means delivered on a calendar day after the date promised to the customer.
- 2016 is left out because it has only a few hundred orders with gaps between months.
- 547 orders have more than one review, so only the latest is used.
- `customer_id` changes with every order, so repeat customers are found with `customer_unique_id`.

## Limitations

- The link between lateness and bad reviews is an association, not proof of cause.
- Some reviews may have been written before the parcel arrived.
- The what-if assumes the same orders and delivery times.
- The data covers one marketplace and ends in August 2018.

## Open the dashboard

Download `LateDeliveries.pbix` and open it in Power BI Desktop. The data is already inside.

## Rebuild it from the raw data

Needs PostgreSQL and Power BI Desktop.

```bash
git clone https://github.com/olist/work-at-olist-data
# copy the files from work-at-olist-data/datasets into a folder named data/ in this project
mkdir -p powerbi/data
createdb -U postgres olist
psql -U postgres -d olist -f sql/01_schema.sql -f sql/02_load.sql -f sql/03_star_schema.sql
psql -U postgres -d olist -f sql/04_analysis.sql
psql -U postgres -d olist -f sql/05_export.sql
```

Then open `LateDeliveries.pbix`, set the `DataFolder` parameter to your `powerbi/data` folder and refresh.

Data: [olist/work-at-olist-data](https://github.com/olist/work-at-olist-data), MIT License, copyright 2019 Olist.

## Author

**Shabbir Kagalwala** | [LinkedIn](https://www.linkedin.com/in/shabbir-kagalwala-b24279223) | [GitHub](https://github.com/Shabbir12-cpu)
