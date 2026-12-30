# Tariffs

The electricity price, the feed-in price and the grid fee of SOLECTRUS ([#4832](https://github.com/solectrus/solectrus/issues/4832), [#6250](https://github.com/solectrus/solectrus/issues/6250)). An electricity price can have up to three price tiers per day, such as HT and NT. It can also be dynamic, with a price for each quarter hour from the spot market, like the one of Tibber or aWATTar ([#2150](https://github.com/solectrus/solectrus/issues/2150)). The feed-in price has one tier, or it is dynamic under direct marketing ([#4947](https://github.com/solectrus/solectrus/issues/4947)). The grid fee is an optional layer with up to three tiers of its own on top of the electricity price, and it can have a flat reduction per year. A [bonus of the supplier](#bonus-of-the-supplier) lowers the costs in its period. The interface says "Preisstufe" in German and "price tier" in English.

## Price entries

A price entry is valid from its start date until the start date of the next entry of the same name. The entry has an amount per kWh, an optional base fee per month and a note. Only the electricity price has a base fee. It can be negative. The grid fee can have a [flat reduction](#the-flat-reduction) per year. The start date lies between January 1, 2000 and two years after today. The name of an entry stays as it was created, because the summaries and the charging sessions hold their energy and their cost by the name of the price.

An electricity price or a grid fee has one tier or up to three tiers. Each tier has an amount and an optional label. The amount of tier 1 is the column `value`, which an older version reads alone. The amounts of tier 2 and up follow in order in the list `tier_amounts`, so the number of tiers is one more than the length of the list. Each of these tiers needs its amount.

The limit of three comes from the summaries, not from the tariffs. Each tier above 1 has an aggregation of its own (see below), and an enum value cannot be removed once it is released. Three tiers cover the HT and NT of a supplier, and the three tiers of §14a EnWG module 3 in the grid fee. A tariff whose price depends on a color of the day that the grid operator sets each day, like the French Tempo, has no fixed time plan. It belongs to the dynamic prices.

An electricity price entry or a feed-in price entry can be dynamic. A dynamic entry has no amount per kWh, no tiers and no seasons. It keeps its base fee. Its amount is nil, never zero, because zero is a real spot price.

## The grid fee

The grid fee is a layer of tiers on top of the electricity price, like the time-variable grid fee of §14a EnWG module 3. It has entries of its own, with their own start dates, windows and holidays. A grid operator changes its fees on January 1, and a supplier changes its prices on other dates. So each of the two changes without the other.

Tier 1 of the grid fee is the standard grid fee. The electricity price holds it already, so tier 1 adds nothing. Each other tier changes the electricity price by its difference to tier 1. The admin enters each tier of the grid fee as the price sheet of the grid operator gives it, so the cheap tier is a lower amount and not a negative one. The form says that the amounts are gross. A dynamic electricity price takes the layer in the same way, because its spot price holds the standard grid fee, like a fixed price does.

Without an entry, the electricity price stands alone. The admin can delete the last entry of the grid fee, but not the last entry of the electricity price or of the feed-in price.

The costs are linear in the energy, so the summaries store the energy per tier of each price on its own. No combination of a tier of the electricity price with a tier of the grid fee is necessary. In one list of tiers, the HT and NT of a supplier with the three tiers of module 3 need six combinations, and the admin calculates the amount of each. That is the reason for the layer.

Tier 2 and up have time windows. A window has a type of day, a start, an end and optional months:

- The type of day is Monday to Friday, Saturday, or Sunday. A holiday counts as a Sunday.
- The start and the end are local wall-clock times in steps of 15 minutes. The end can be 24:00. A day with a change of the daylight saving time has 23 or 25 hours.
- A window lies within one calendar day. A tier from 22:00 to 06:00 is two windows: 00:00 to 06:00 and 22:00 to 24:00.
- Without months, a window applies all year. Many grid operators use the windows of §14a EnWG module 3 in some quarters only.

Tier 1 applies outside of all windows. Each tier above 1 needs at least one window. Two windows of the same type of day must not overlap in a month that both have. Fewer tiers in the form drop the amounts, the labels, the windows and the amounts of some months of the other tiers.

### The flat reduction

The grid operator lowers the grid fee by a flat amount per year for a controllable consumer (§14a EnWG module 1). The admin enters this amount in an entry of the grid fee, in `reduction_per_year`. It lowers the base fee of each day by its part of the year, because the grid operator bills the reduction by the day ([BK8-22/010-A](https://www.bundesnetzagentur.de/DE/Beschlusskammern/1_GZ/BK8-GZ/2022/2022_4-Steller/BK8-22-0010/BK8-22-0010-A_Festlegung_DL_BF.html), no. 100). The base fee can fall below zero, also in a tariff without a base fee.

- The amount belongs to the grid fee and not to the electricity price. The grid operator sets it, often for January 1, and a new supplier does not change it.
- The amount is gross, like the prices. The price sheet of a grid operator often gives it without VAT, so the form asks for the gross amount.
- The entry applies to the time in which the reduction is valid. The day on which the supplier refunds it does not count.
- An entry with the reduction alone needs no amount per kWh. Only tiers need one. With module 1 and module 3, one entry holds both.
- An amount of zero in a later entry ends the reduction.
- The reduction cannot lower the grid fee below zero, but SOLECTRUS does not check this limit. It does not know the fixed fee of the grid operator, and the amount per kWh is optional. With a very low grid import, the admin enters the amount that the supplier credits.
- The tooltips of the costs show the reduction in a row of its own, and the base fee as the contract states it (`grid_fee_reduction`).
- Like the base fee, the reduction changes neither the savings of the PV system nor the amortization, and the summaries hold no part of it.

## Amounts of some months

A price with tiers can have other amounts in some months, like the winter price of a supplier. The column `season_amounts` holds them by month: `{ "11" => [0.34, nil] }`. Each list has the amount of each tier, and nil keeps the amount of the price. A month without its own amounts uses the amounts of the price. Seasons are whole months and the summaries hold days, so the summaries need no change (see `PriceSeasons`).

A price of one tier has no amounts of some months, because its form has no seasons. The admin enters a new price entry for such a change.

## Holidays

Each electricity price and each grid fee with tiers has its own list of holidays, because each grid operator counts its own days. A holiday has the windows of a Sunday. A price of one tier has no list, because it does not read one.

A holiday is a rule that holds for every year, so the admin does not edit the list each year (see `Price::Holiday`):

- A fixed day is `MM-DD`, like `12-25`.
- A day that moves with Easter is its distance to Easter Sunday, like `easter+1` for Easter Monday.
- `repentance` is the Day of Repentance and Prayer, the Wednesday before November 23.

The form shows a box for each known holiday of the country of the installation, and a text for further fixed days. The variable `COUNTRY` names the country, and `config/holidays.yml` holds the holidays of Germany, Austria and Switzerland. The list has the holidays of each state or canton, and Christmas Eve and New Year's Eve, which some grid operators count. A holiday of a single town is a further day. Without `COUNTRY`, or for another country, the form shows all known holidays. A new price starts with the list of the latest price with tiers of the same name, else of the other name, or with the nationwide holidays of the country. For another country or without `COUNTRY`, these are the nationwide holidays of Germany. A list of a region is not part of the form, because it cannot match each grid operator.

## Dynamic prices

A dynamic price changes every 15 minutes with the spot market. The summaries store energy per tier, not money, and a query multiplies. That works because a day has at most three amounts per price. A dynamic day has 96 amounts. The energy of each quarter hour in PostgreSQL is a load profile, and that was rejected. So on a dynamic day, the build of the summaries calculates the money and stores it (see below). This path comes next to the tiers and does not replace them. A day without a dynamic price stays exactly as the tiers build it.

The spot prices come from InfluxDB. Two kinds of sensors hold them:

- The sensor `public_grid_price` reads the exchange price from the measurement `PublicGrid` and its field `price`. HELIOS sets up the collector of public data that writes it, if the currency is the euro and the country has a single bidding zone. Denmark, Italy and Sweden have more than one zone, and Energy-Charts has none for Cyprus and Malta. The dashboard does not know whether the collector runs, so its form offers the exchange price in each installation with the euro and tells if it has no prices. Energy-Charts quotes the price in euros alone, so with another currency, the form offers the sensors of a supplier alone. Without any price sensor, it then offers no dynamic kind. The sensor has a fixed source and no variable, and a configuration cannot change it. The exchange price is net and suits the customers of any dynamic supplier.
- The sensors `electricity_price_1` to `electricity_price_5` and `feed_in_price_1` to `feed_in_price_5` hold the final price of a supplier. `INFLUX_SENSOR_*` maps them like every other sensor, so any collector works. `solectrus/tibber-collector` writes the gross price of each quarter hour, stamped at its start, for today and tomorrow.

The rules for both kinds:

- A dynamic entry picks the exchange price or one of the five sensors of its price. A new entry starts with the exchange price. So the past can read the exchange price, and the future the price of the supplier. Each sensor is read only over the days of its entries.
- A price holds from its stamp until the next one, at most for the time since the price before it, and from 15 minutes up to one hour. So a collector of hourly prices works, and the last price of a collector of quarter hours holds for its quarter hour alone. A quarter hour without a price shows no price, never the last known one. Its money takes the mean of its day (see below).
- The sensors have no aggregation, and the summaries never store them. A mean of the amounts is not the price that the user paid. That price is the money of a finance sensor divided by its energy.
- A price sensor is never in `depends_on` of a finance sensor. Most installations have no collector, so their finance sensors then disappear.

The sensor holds a spot price, and the entry turns it into the rate of the bill. The rate of a quarter hour is the spot price times the factor of the entry, plus its surcharge per kWh:

- Only the exchange price takes a factor and a surcharge. Any other sensor holds the final price of a supplier, so the save sets the factor to 1 and the surcharge to 0.
- For a net exchange price, a factor of 1.19 adds the VAT. A percentage of the supplier goes into the factor as well. The surcharge holds the other parts of the price per kWh, gross: the grid fee, the levies, the electricity tax and the surcharge of the supplier.
- A feed-in price under direct marketing takes a negative surcharge for the fee of the marketer.
- The factor must be from 0.5 to 2, so a percentage typed as such, like 19 for 1.19, fails. The surcharge is in euros, like the exchange price, and must be from -1 to 1 per kWh, so a surcharge typed in cents, like 20 for 0.20, fails. The surcharge of an electricity price is never negative.

## The form

The form of the electricity price has a switch of its kind: fixed, time-variable or dynamic. The feed-in price has fixed or dynamic. Fixed and time-variable both store an entry that is not dynamic. The number of tiers tells them apart. Time-variable shows two tiers. Fixed hides the tiers above tier 1, and a switch back to time-variable shows them again. The form of the grid fee has no switch. It adds a tier with a button.

The form lists a row for each tier and adds one more with a button, up to three. The electricity price shows the button from two tiers on. A tier above 1 has a button that removes it. The tiers above it then move down one place, with their names, amounts and painted times. The painted times of the removed tier become tier 1. If the last tier above 1 goes, the electricity price is fixed again. A new tier fills the empty labels with the usual names. An electricity price with two tiers gets HT and NT, and its third tier gets no name. A grid fee gets ST and NT, or ST, NT and HT. Tier 1 of the grid fee is the rest of the day, which is the standard tier (ST) of §14a EnWG module 3. The form of the grid fee has no base fee, and a note below the amounts explains tier 1.

The form does not show the windows as a list. It shows a bar of 96 quarter hours for each type of day, with the color of the tier of each quarter hour. A drag over a bar paints the chosen tier. A tap paints the whole hour. A drag that starts on the chosen tier paints tier 1, so the same tier takes back what it painted. Each bar is also a slider for the keyboard: the arrow keys move a mark, Space paints the chosen tier at the mark, and an arrow key with Shift paints along. Because each quarter hour has one tier, two windows cannot overlap.

The bars belong to seasons of months. The first season holds the months that no other season names, so it covers the whole year while it is the only one. Another season starts as a copy of the first one and names its own months. With more than one season, a switch shows one season at a time. Each segment of the switch names the months in short, like "Q1, Q4". The rest of the months comes last. `Price::TierSchedule` turns the bars into windows and back: each run of a tier above 1 is one window.

A season besides the first one also has a field for the amount of each tier in its months. An empty field keeps the amount of the price, which the field shows as its placeholder. Months with amounts of their own stay a season in the form, also when their windows are the same as the ones of the first season.

A dynamic entry offers the exchange price and the configured sensors of the price, also a single one. The form shows the factor and the surcharge only for the exchange price. It refuses a dynamic entry while its price sensor is not configured. A saved sensor that is no longer configured stays the choice, so the error names it. The hint says that days without prices get no costs. A collector of a supplier, like tibber-collector, does not backfill. The exchange price comes with its history, and with a factor and a surcharge it gives the tariff of many suppliers, so the hint offers it for the days before such a collector. The form tells whether the chosen sensor has prices from the start to the end of the period of the entry, for a part of it, or for none of it. The period runs to the next entry, or up to now. The form reads the first and the last price of the sensor alone, so it does not find a gap within the period. A sensor without a price in the last hour has ended. A period that starts in the future is not checked. A saved sensor that is no longer configured names its variable.

## The tariff object

`Price::Schedule` answers which tier and which amount apply on a date or at a time. The amounts come from the month of the date. Each question names the price, and the tiers come from the windows of that price. The feed-in price has no windows, so it is tier 1 at any time. The electricity price at a time is the amount of its tier plus the difference of the tier of the grid fee. A dynamic price takes the rate of the quarter hour in place of the amount of its tier.

Each path asks this object which amount applies at a time: the build of the summaries, the hourly totals, the points of a chart, the charging sessions and the comparisons without PV. No code expects that `amount_per_kwh` always has a value, because a dynamic entry has no fixed amount.

## Energy per tier in the summaries

On a day with windows, the summary stores the energy of tier 2 and up of each price with tiers. The electricity price has the aggregations `sum_tier2` and `sum_tier3`, the grid fee has `sum_grid_fee_tier2` and `sum_grid_fee_tier3`. The tiers are always the ones of the electricity price of the house and of its grid fee. Tier 1 of each price is the daily sum minus its other tiers. While a price has tiers, a day without its windows gets no tier values of it, and the build removes the ones of an earlier build.

Only the sensors that the electricity price applies to get these rows. A finance sensor names them in `electricity_sensors`. These are the grid import, the grid shares of the consumers, the discharge of the battery with its grid share, the grid share of the charge, and the parts of the total consumption.

The energy of a window is the integral over its range, as the daily sum is. For each price, the tier with the most windows of a day is the daily sum minus the other tiers of that price. If tier 1 has as many windows as another tier, tier 1 is the rest. A tier that covers the whole day needs no query.

The integral of a window covers its samples alone. The segment between the last sample before a tier boundary and the first sample after it is not split. It goes to the tier that the build does not read. Midnight is no such boundary, because the daily sums end there as well. An exact split needs the samples around each boundary, and reading them costs more than all windows together. The error is one sample interval at each boundary inside the day.

The house power of InfluxDB holds the consumers that the configuration excludes from the house, but the daily sum of the house does not. Each window takes them away from the house as well. The hourly totals do the same.

The grid shares of the consumers get the correction of the daily sums again for each stored tier (see `SummaryCorrector`). The target is the grid import of the tier plus the grid discharge of the battery in the tier. A consumer whose own energy has no tiers uses its corrected daily sum as the cap. The tiers of a price of a sensor never hold more than its corrected daily sum. If they do, after a meter failure for example, the tiers above 1 shrink by the same factor, so tier 1 is never negative.

The tier values stay useful on a dynamic day. They let stored costs be calculated again after an amount of the grid fee changes, without a new build from InfluxDB.

## Money of a dynamic day in the summaries

On a dynamic day, each sensor whose energy a finance sensor prices gets the money of its energy as a value of its own. For the electricity price, these are the sensors that get the tier values. For the feed-in price, these are the grid export, the generation, and the sensors of the PV shares and of the battery.

The money of a sensor is the energy of each quarter hour times its spot price, summed over the day. It holds no factor and no surcharge. The rate is linear, so the queries apply both later: the money times the factor, plus the energy times the surcharge. A new factor or surcharge thus needs no new build, like a new fixed amount. The money must match the stored energy, which the correction of the daily sums changed. So the 15-minute means give only the shape of the day. The build scales the shape to the corrected daily sum and then multiplies. A window integral per quarter hour adds the error at a tier boundary (see above) 96 times a day.

- If no 15-minute mean is positive but the energy is, the energy spreads evenly over the quarter hours with data. Without any data, it spreads over the whole day.
- A sensor without energy has no money to pay, so its money is zero.
- A quarter hour without a price takes the mean of the prices of its day. So a gap of the collector costs the usual price of the day. Without this rule, a single gap takes the money of the whole day, and its week, month and year leave the day out silently.
- A day without any price gets no money. Its energy stays. The build does not retry, because the prices are there a day ahead unless the collector was down. A later rebuild picks up prices that arrived later.

## Money

The money of a tier stays a calculation at the time of the query. The summaries hold its energy, not its money. The helper in `FinanceBase` prices the energy of each tier at its amount, and adds the difference of each tier of the grid fee to its tier 1:

```
(E - E2 - E3) * p1 + E2 * p2 + E3 * p3 + G2 * (g2 - g1) + G3 * (g3 - g1)
```

`E2` and `E3` are the energy of the tiers of the electricity price, `G2` and `G3` the energy of the tiers of the grid fee. A missing tier, or a day without a grid fee, counts as zero. While a price has amounts of some months, the SQL joins the amounts of the month of each day. Otherwise the SQL stays as it was. The SQL twin is `electricity_cost_sql`, the Ruby twin is `FinanceBase.electricity_cost`. No sensor has a copy of the formula. Without a price with tiers and without a dynamic price, the SQL is the same as before the tiers.

On a dynamic day, the formula reads the stored money with the factor and the surcharge in place of the energy times the amount. The tiers of the grid fee add their differences as before. A PV share is the money of a sensor minus the money of its grid share, where the energy has a PV share. A clamp of the money itself cuts a negative price.

The InfluxDB paths price by time:

- A point of a chart gets the prices of its date, and the amount of the tier at the middle of its bucket with the difference of the tier of the grid fee. If a tier boundary lies inside the bucket, all energy of the bucket gets the tier of its middle. An example is the bucket from 06:00 to 07:00 of the resolution of one hour, with a boundary at 06:30.
- On a dynamic day, a point gets the price of its quarter hour. A bucket longer than 15 minutes gets the mean of the prices of its quarter hours. A quarter hour without a price takes the mean of its day, as in the build. On a day without any price, a point has no value, not zero.
- The hourly totals read the energy of tier 2 and up of both prices in the timeframe. Each tier of the electricity price gets its amount, and tier 1 is the rest of the total. Unlike the summaries, they split the segment between the samples around a tier boundary at the boundary (see `RangeIntegrals`). The value at the boundary is the linear interpolation of the two samples. A timeframe of hours has few boundaries, so the two extra samples per boundary cost little. Each tier of the grid fee adds its difference. A sensor without the electricity price, like the lost feed-in revenue, prices the whole timeframe at once, as the daily sums do. The calculation of the sensor runs for each tier, because it need not be linear (see `FinanceCalculation#tiered_value`). So the same amount in each tier gives the figures of one tier, as in the summaries.
- On a dynamic day, the hourly totals spread the energy of each sensor over the quarter hours by its 15-minute means, as the build does. They run the calculation of the sensor for each quarter hour at its price, as they do for each tier.
- A timeframe of hours can cover a change of the prices: a new entry, or the amounts of another month. The prices change at midnight, so the timeframe then splits at that midnight. Each part reads its own energy and is priced with its own prices, and the money is the sum of the parts (see `PricePeriods`). A timeframe within one set of prices reads nothing more.

The tooltip of the grid import shows the energy of each tier, so a user can compare it with the registers of a bill (see `Price::TierEnergy`). With tiers of both prices, it shows a group for each with a title like "By grid fee", as a bill shows the energy price and the grid fee apart. A timeframe of hours reads the energy of each tier from InfluxDB, with the boundaries split as in the hourly totals. A timeframe can cover more than one price. The tiers of the same name, in any case, then make one row, and the days of a price without tiers make a row of their own. The insights of the grid import show the share of each tier in percent instead, because the kWh matter only for a bill (see `Insights::GridImport::Component`). They show the tiers of one price, as for a consumer.

The tooltip of a consumer and its insights show its energy by source: the PV share first, then the grid share by the tiers of one price. Both show the grid share as one row, with its tiers below it. Two groups each add up to the grid share, which reads as a double count. The price is the electricity price if it has tiers in the timeframe, else the grid fee. A heat pump with a flat energy price and the grid fee of module 3 then shows its energy in NT. The PV share is the energy of the consumer minus its grid share. The grid share of the rest of the house is the grid share of the house minus the grid shares of the consumers inside it.

A charging session of the own wallbox stores its energy in tier 2 and up of both prices, of all of it and of its grid share. The keys are the names of the aggregations, like `sum_grid_fee_tier2`. These are the tiers of the price of the house and of its grid fee, as in the summaries. A session has few tier boundaries, so the segment around each boundary inside the session is split at the boundary, as in the hourly totals. On a dynamic day, the session stores its money beside its energy per tier, with the wallbox as the shape. The grid share pays the electricity price. The PV share earns the feed-in money of all of the energy minus the one of the grid share. A change of an amount, a factor or a surcharge prices the sessions again from these stored values.

The figures without PV of the car and of the heat pump price the energy by its tiers as well, and read the stored money of a dynamic day.

`get_prices` of MCP lists a dynamic entry without a value, with its price sensor, its factor and its surcharge. The price sensors answer `get_current_values` and `get_series`, not `get_totals`.

## Bonus of the supplier

Some suppliers credit a bonus, for example for charging the car at times that the supplier controls ([#6318](https://github.com/solectrus/solectrus/issues/6318)). The rules of these bonuses differ for each supplier and change often, so SOLECTRUS does not calculate them. The admin enters the amount as the bill states it, its period and the kind of the bonus (see `Bonus`):

- A car, the heat pump or the battery. The bonus lowers the costs of this consumer alone, by the same amount for each kWh of grid energy that it took in the period.
- The contract, like a bonus for new customers or for loyalty. The bonus lowers the base fee in the period.

The period has a first and a last day, because not each bill covers a calendar month. It can be a billing from the 12th to the 11th, or a whole year. Two bonuses can overlap. Their parts add up. The period can start in the month of the installation at the earliest, and it must end on the day of the installation or later.

The bonuses have a table of their own, `bonuses`, and are not in `payments`. A payment has the day on which it was paid. A bonus has a period and changes the costs of its days, like a price.

An AI agent with write access can record a bonus as well (see [MCP.md](MCP.md)). The form offers only the consumers of the installation. A wallbox without a configured car counts as a car. A bonus needs no sponsorship, because the Power Splitter runs in every installation. Only the costs of each consumer need one.

### The bonus of a consumer

Which kWh earned the bonus is not known, so a single day or a single charge holds an average. The period is exact. The discount has no limit, so a price below zero is possible.

- If the consumer took no grid energy in the period, each day gets the same part.
- The bonus needs a period that is over, because the grid energy of the coming days is not known yet. The form starts out with the last month.
- The bonus counts while each day of its period has a summary. Otherwise the days that are there share the whole amount. So a page that shows a part of a period with a bonus builds the missing days of the whole period, and a day shows the same costs as in the view of its month.

The bonus always lowers the grid costs and the mean price paid per kWh. The bonus of a car or the heat pump changes neither the savings of the PV system nor the amortization, because it is there without the PV system too. The bonus of the battery raises both, because there is no battery without the PV system.

The bonus counts for whole days alone. The live view, the last hours, the chart of a day and the price of a quarter hour show the tariff without it.

All sensors read the bonus of a day from one place, `Bonus::Daily`. The summaries hold no bonus, so a new bonus builds no day again. The charging sessions store their cost, so the sessions of the period get a new one (see [cars.md](cars.md#a-bonus-of-the-supplier)).

### The bonus of the contract

The amount does not depend on the energy, so it does not change the price per kWh. Each day of the period takes the same part off the base fee. So the house carries the bonus, like the base fee. The fee can fall below zero, also in a tariff without a base fee.

- The form starts out with twelve months, because most suppliers pay a bonus for the first year. The admin can enter any other period, up to several years.
- The start can be today at the latest, and the end can be in the future. The bonus counts for the period, not for the day of its payment.
- The period does not depend on the price entries. A new entry in this time does not end the bonus. If the contract ends early, the admin changes the end.
- A lower base fee in the price entry gives the same costs. But then the admin shares out the amount by hand, ends it with one more entry, and repeats it in each new entry. And the list of the prices no longer shows the tariff.
- The bonus of the contract is for a one-time credit. The flat reduction of the grid fee applies each year, so it has a [field of its own](#the-flat-reduction).
- The tooltips of the costs show the base fee of the tariff and the bonus in a row of its own. The charts show the base fee less the bonus, like the energy costs.
- The bonus changes neither the savings of the PV system nor the amortization, as the base fee.

## The electricity price in the charts

The balance has a chart of the electricity price in the group Finance. A timeframe of hours or a day shows the price of each quarter hour as a bar, with the difference of the tier of the grid fee. The bars take their colors from the cheapest to the most expensive price of the day, and the cheapest and the most expensive quarter hour show their price on a label. A quarter hour without a price is a gap. The live view shows the last hour as a line in steps, in the colors of the whole day.

A week, a month, a year and all years show the price paid per kWh of each day, month or year. The price paid is the energy costs of the grid import divided by its energy. A mean of the amounts counts each quarter hour the same, also one without grid import. A period without grid import has no price paid.

A faint band behind the price paid spans a typical day of the period: from the mean of the lowest prices of its days up to the mean of their highest prices. So one extreme quarter hour, like a negative spot price, does not stretch the band of a whole year. The tooltip also names the lowest and the highest price of the period. A dynamic day takes its lowest and its highest rate from the extremes of the spot prices.

The tooltip of the grid import shows the electricity price. The segment of the grid import in the balance shows it below its energy only if the price changes within a day, by a dynamic price or by tiers, or if a bonus of a consumer lowers it. A fixed price stays in the tooltip. The live view shows the price of now, and a timeframe shows the price paid per kWh. A click on the price in the segment opens the chart.

The charts and the segment show a price in the hundredth part of the currency, like ct/kWh, where it has a common symbol: for the euro, the dollar and the pound. Another currency shows its prices in the currency.

The outlook shows the electricity price of each quarter hour as a low chart of bars below the PV forecast. Its axis starts near the lowest price, not at zero, so the cheap hours stand out. The bars take their colors from the cheapest to the most expensive price of the chart, so the cheap hours show also on an expensive day. The cheapest and the most expensive quarter hour show their price on a label, if the chart is high enough for it. The tooltip names the price and the tiers of the electricity price and of the grid fee. A day with a fixed price shows in the chart only if its tiers give its quarter hours more than one price. The tiers of the grid fee alone are enough. Price tiers show the chart in the outlook of eight days as well.

A dynamic price shows the chart only for today and tomorrow, because the spot prices reach only to tomorrow. If a day of the outlook of eight days has a dynamic price, the chart stays out there. A quarter hour of a dynamic day without a price shows grey, and its tooltip gives the reason: tomorrow, there is no price yet, today, the price is missing.

## Grid energy through the battery

The battery can charge from the grid in a cheap tier and discharge in an expensive tier. `grid_energy_costs` prices that energy when it is bought. The grid costs of the consumers price it when it is used, at the tier of that time.

`battery_savings` therefore adds the grid share of the discharge at the amounts of its tiers and takes away the grid share of the charge at the amounts of its tiers. The costs of the consumers minus this term are then exactly `grid_energy_costs`. With one tier, the term is the amount times the grid energy that the battery lost. This changed `battery_savings` also for installations without tiers.

## Changes to a tariff

- A change of an amount alone, also of an amount of some months, changes nothing in the summaries. The charging sessions of the days of the entry get a new cost from their stored energy per tier. A new factor or surcharge of a dynamic entry does the same.
- A new entry, a deleted entry, a new start date, or a change of the tiers or of the windows can move the tiers of a day. If the entry has tiers, had tiers before, or comes after an entry with tiers, the change deletes the summaries from the start of the entry, before or after the change, to the start of the next entry. A day before that keeps its entry and its tiers. The deleted days build again like the missing days after a reset (see `Price::Invalidation`). The charging sessions of these days get their energy per tier again in the same build.
- A change of the holidays of a price with tiers deletes the summaries of the days that become a holiday or stop being one.
- These rules apply to the electricity price and to the grid fee, each among the entries of its own name.
- A new or deleted dynamic entry, a change to or from a dynamic entry, a new start date, or another sensor deletes the summaries of the affected days of the electricity price or of the feed-in price. The stored money cannot be calculated again from daily values.
- A price sensor that reads another measurement or field deletes all summaries. A price sensor that is added or removed changes nothing.
- A build of the summaries that runs during a change of a price writes nothing for the days that it read with the old tariff. These days build again later.
- While a day of their range has no summary, the amortization and the savings of the car and of the heat pump put no figure into the cache. A cached figure shows the money from before the rebuild.

## Decided

- One window of 15 minutes for a dynamic price, the resolution of the spot market. An hourly window removes the load shifting that a dynamic tariff is for.
- No retry for days without spot prices.
- A gap takes the mean of its day, never the last known price. The last price before a gap can be the highest or the lowest of the day.
- The savings compare with exactly the same consumption at the same time, only without PV. So each kWh costs the price at the time of its use. A load that can move in time, like a water heater or a car, gets no cheaper price, because nobody can measure when it runs without PV. If it runs in the cheap tier without PV, the savings are higher than the real ones (#4850).
- No aggregation of the price sensors, so MCP does not offer `get_totals` for them.
- No rules of a supplier for a bonus, like a minimum energy or a share of the price. The amount and the period say it all, and the admin corrects them when the bill differs.
- No bonus for the whole grid import. A fixed credit for each month is a lower base fee, which can be negative. A discount on each kWh is a lower price.
- The category "compensation" of the cash flows is for special cases, like a payment of the manufacturer for a battery that was switched off. A bonus of the supplier does not belong there, because it lowers the costs of the grid energy or the base fee.
- A price sensor stays as long as an entry names it. A collector can end, like tibber-collector after its contract, but its prices stay in InfluxDB, and so must the mapping. The form refuses a save without the sensor and has no fallback.

## Known limits

- The new aggregations are final once released.
- The grid shares of the Power Splitter are corrected per day, not per quarter hour. So on a dynamic day, the costs of the consumers minus the battery term match `grid_energy_costs` only approximately. The difference is in the size of the correction.
- A collector that stops is found only after the hour that its last price holds.
- The bonus of a car follows its charging sessions on the car page and the grid energy of the wallbox in the balance. With guest charges or more than one car, a single day can differ between the two. The month agrees.
- The build of today on slow hardware is not measured yet.
- To do before the release: HELIOS switches on the collector of the exchange price only if the dashboard runs on the development channel. With a stable version of the dashboard, there is no exchange price, so a dynamic price that uses it gives no costs. So a release of HELIOS that removes this condition must come first.

## Rollback

An older version reads the amount of tier 1 alone and does not know the grid fee. So it prices all energy at tier 1 of the electricity price, in each month. An older version does not know the aggregations of the tiers. If it builds a day again, the old tier values stay and are wrong.

An older version reads a dynamic entry as a price without an amount and shows no money for its days. It also does not keep the stored money true when it builds a day again. It does not know the column `dynamic`, so the entry stays dynamic. If the user gives the entry an amount there, the new version makes it a fixed entry with that amount at its next start. A dynamic entry of the new version never has an amount, so the amount can only come from the older version.

After a downgrade and a new upgrade, the summaries need one reset in the system settings. The release notes say so.

## Plan: a price of its own for the heat pump and the wallbox

This part is a plan, and nothing of it is built yet ([#4850](https://github.com/solectrus/solectrus/issues/4850)). A heat pump or a wallbox can have a meter and an electricity price of its own, for example with the reduced grid fee of §14a EnWG module 2. The work starts after the release of the price tiers and the dynamic prices.

The heat pump and the wallbox each get an optional electricity price next to the one of the house. In the settings, "Tarife" then also lists "Wärmestrom" and "Autostrom", each only if the installation has the consumer. Such a price can be fixed, time-variable or dynamic, and it can have a base fee. Without an entry, the consumer pays the price of the house, as today.

The price belongs to the consumer and not to the meter. The costs are linear in the energy, so the number of meters does not change them. An installation with three meters has two prices of its own. If the heat pump and the wallbox share a meter, the admin enters the same price for both, and the base fee for one of them alone.

### The two kinds of wiring

The price entry has a switch for a separate meter without PV. The entry has a start date, so the days before it keep their wiring.

- Without the switch, the meters are a cascade: the meter of the consumer is behind the main meter. The bill is `(Z1 - Z2) * p_house + Z2 * p_own`, with `Z1` the import of the main meter and `Z2` the energy of the consumer. So the consumer pays its own price for all of its energy, also for its PV share. Each kWh of PV that the installation uses itself saves the price of the house.
- With the switch, the consumer gets no PV. All of its energy is grid import at its own price. The sensor `grid_import_power` must hold the main meter alone, and the form says so. The bill is `Z1 * p_house + Z2 * p_own`, and the total grid import is the sum of both.

### Calculation

- The grid costs are the grid import at the price of the house. For each consumer with its own price, they add its energy at that price. In a cascade, they also take away its energy at the price of the house.
- The tier values of today, like `sum_tier2`, stay the tiers of the price of the house for each sensor. The tiers and the dynamic money of the own price get aggregations of their own, like `sum_own_tier2`. So no derived sensor for a meter is necessary. A prototype must prove this first.
- The costs without PV price the energy of the consumer at its own price, at the time of its use.
- With a separate meter, the grid share of the consumer is all of its energy. The correction of the daily sums then scales the grid shares of the other consumers to the grid import of the main meter.

### What does not change

- No new sensor for the energy is necessary, because `heatpump_power` and `wallbox_power` are the readings of the meters.
- No new environment variable is necessary, so HELIOS stays as it is.
- The Power Splitter stays as it is. It does not know the wiring, so it gives a consumer behind a separate meter a part of the grid import of the others. The sums of a day are right after the correction, but their distribution among the other consumers can differ a little. The chart of a day shows too little grid energy for the house while the consumer runs.

### Not in the first version

A separate meter whose energy is also in `grid_import_power` needs a change of the Power Splitter. Otherwise it books a part of this energy as a grid charge of the battery, which then comes back as grid energy at the discharge. The Power Splitter can read the wiring from PostgreSQL, which it already uses. It must then calculate the days from the start of the entry again. This waits until a user needs it.

### Order of the work

1. A prototype of the formula for the grid costs.
2. The heat pump: the price and its form, the summaries, the costs, the comparison with an oil or a gas heating, and `get_prices` of MCP. This can be a release of its own.
3. The wallbox: the same, and also the charging sessions, the car page and the comparison with a combustion car.

### Open questions

- What does the heat pump page show in a cascade? The costs of a consumer have a grid part and a PV part today, but here both parts pay the same price. The proposal is one sum without the two parts. The energy keeps them.
- Which consumer gets the credit for the PV share of the heat pump in a cascade? The formula of the bill subtracts all of its energy from the import of the main meter, also its PV share. So the grid costs are lower than the sum of the costs of the consumers, by the PV share at the price of the house. Today, the two sums agree, apart from the grid energy through the battery.
- Which price do the segment of the grid import and the chart of the electricity price show? The proposal is the price of the house alone. Otherwise the price paid per kWh mixes two prices.
- Who carries the base fee of the own price, the consumer or the house? The house carries the base fee of today.
- Does the time-variable grid fee of the house apply to a price of its own? The proposal is no, because the own price holds its grid fee already.

## Not here

- Tiers for the feed-in price.
- The market premium of the subsidized direct marketing (#4947). It changes every month with the market value of solar, and it pays nothing in a quarter hour with a negative price. A new entry each month comes close. The hint of a dynamic feed-in price says that it holds no market premium.
- Energy sharing (#5334) splits the grid import and the grid export into a community part with its own price. It waits for a data source. The dynamic path must not prevent that.
- A grid intensity for CO₂ that changes over the day (#3198) has the same shape as a dynamic price: energy per quarter hour times a series.
