# Tariffs

The electricity price, the feed-in price and the grid fee of SOLECTRUS ([#4832](https://github.com/solectrus/solectrus/issues/4832), [#6250](https://github.com/solectrus/solectrus/issues/6250)). An electricity price can have up to three price tiers per day, such as HT and NT. The grid fee is an optional layer with up to three tiers of its own on top of the electricity price. The feed-in price has one tier. The interface says "Preisstufe" in German and "price tier" in English.

## Price entries

A price entry is valid from its start date until the start date of the next entry of the same name. The entry has an amount per kWh, an optional base fee per month and a note. Only the electricity price has a base fee. The start date lies between January 1, 2000 and two years after today. The name of an entry stays as it was created, because the summaries and the charging sessions hold their energy and their cost by the name of the price.

An electricity price or a grid fee has one tier or up to three tiers. Each tier has an amount and an optional label. The amount of tier 1 is the column `value`, which an older version reads alone. The amounts of tier 2 and up follow in order in the list `tier_amounts`, so the number of tiers is one more than the length of the list. Each of these tiers needs its amount.

The limit of three comes from the summaries, not from the tariffs. Each tier above 1 has an aggregation of its own (see below), and an enum value cannot be removed once it is released. Three tiers cover the HT and NT of a supplier, and the three tiers of §14a EnWG module 3 in the grid fee. A tariff whose price depends on a color of the day that the grid operator sets each day, like the French Tempo, has no fixed time plan. It belongs to the dynamic prices.

## The grid fee

The grid fee is a layer of tiers on top of the electricity price, like the time-variable grid fee of §14a EnWG module 3. It has entries of its own, with their own start dates, windows and holidays. A grid operator changes its fees on January 1, and a supplier changes its prices on other dates. So each of the two changes without the other.

Tier 1 of the grid fee is the standard grid fee. The electricity price holds it already, so tier 1 adds nothing. Each other tier changes the electricity price by its difference to tier 1. The admin enters each tier of the grid fee as the price sheet of the grid operator gives it, so the cheap tier is a lower amount and not a negative one. The form says that the amounts are gross.

Without an entry, the electricity price stands alone. The admin can delete the last entry of the grid fee, but not the last entry of the electricity price or of the feed-in price.

The costs are linear in the energy, so the summaries store the energy per tier of each price on its own. No combination of a tier of the electricity price with a tier of the grid fee is necessary. In one list of tiers, the HT and NT of a supplier with the three tiers of module 3 need six combinations, and the admin calculates the amount of each. That is the reason for the layer.

Tier 2 and up have time windows. A window has a type of day, a start, an end and optional months:

- The type of day is Monday to Friday, Saturday, or Sunday. A holiday counts as a Sunday.
- The start and the end are local wall-clock times in steps of 15 minutes. The end can be 24:00. A day with a change of the daylight saving time has 23 or 25 hours.
- A window lies within one calendar day. A tier from 22:00 to 06:00 is two windows: 00:00 to 06:00 and 22:00 to 24:00.
- Without months, a window applies all year. Many grid operators use the windows of §14a EnWG module 3 in some quarters only.

Tier 1 applies outside of all windows. Each tier above 1 needs at least one window. Two windows of the same type of day must not overlap in a month that both have. Fewer tiers in the form drop the amounts, the labels, the windows and the amounts of some months of the other tiers.

## Amounts of some months

A price with tiers can have other amounts in some months, like the winter price of a supplier. The column `season_amounts` holds them by month: `{ "11" => [0.34, nil] }`. Each list has the amount of each tier, and nil keeps the amount of the price. A month without its own amounts uses the amounts of the price. Seasons are whole months and the summaries hold days, so the summaries need no change (see `PriceSeasons`).

A price of one tier has no amounts of some months, because its form has no seasons. The admin enters a new price entry for such a change.

## The form

The form does not show the windows as a list. It shows a bar of 96 quarter hours for each type of day, with the color of the tier of each quarter hour. A drag over a bar paints the chosen tier. A tap paints the whole hour. A drag that starts on the chosen tier paints tier 1, so the same tier takes back what it painted. Each bar is also a slider for the keyboard: the arrow keys move a mark, Space paints the chosen tier at the mark, and an arrow key with Shift paints along. Because each quarter hour has one tier, two windows cannot overlap.

The bars belong to seasons of months. The first season holds the months that no other season names, so it covers the whole year while it is the only one. Another season starts as a copy of the first one and names its own months. With more than one season, a switch shows one season at a time. Each segment of the switch names the months in short, like "Q1, Q4". The rest of the months comes last. `Price::TierSchedule` turns the bars into windows and back: each run of a tier above 1 is one window.

A season besides the first one also has a field for the amount of each tier in its months. An empty field keeps the amount of the price, which the field shows as its placeholder. Months with amounts of their own stay a season in the form, also when their windows are the same as the ones of the first season.

The form lists a row for each tier and adds one more with a button. A tier above 1 has a button that removes it. The tiers above it then move down one place, with their names, amounts and painted times. The painted times of the removed tier become tier 1. The second and the third tier fill the empty labels with the usual names. An electricity price with two tiers gets HT and NT. A grid fee gets ST and NT, or ST, NT and HT. Tier 1 of the grid fee is the rest of the day, which is the standard tier (ST) of §14a EnWG module 3. The form of the grid fee has no base fee, and a note below the amounts explains tier 1.

## Holidays

Each electricity price and each grid fee with tiers has its own list of holidays, because each grid operator counts its own days. A holiday has the windows of a Sunday. A price of one tier has no list, because it does not read one.

A holiday is a rule that holds for every year, so the admin does not edit the list each year (see `Price::Holiday`):

- A fixed day is `MM-DD`, like `12-25`.
- A day that moves with Easter is its distance to Easter Sunday, like `easter+1` for Easter Monday.
- `repentance` is the Day of Repentance and Prayer, the Wednesday before November 23.

The form shows a box for each known holiday of the country of the installation, and a text for further fixed days. The variable `COUNTRY` names the country, and `config/holidays.yml` holds the holidays of Germany, Austria and Switzerland. The list has the holidays of each state or canton, and Christmas Eve and New Year's Eve, which some grid operators count. A holiday of a single town is a further day. Without `COUNTRY`, or for another country, the form shows all known holidays. A new price starts with the list of the latest price with tiers of the same name, else of the other name, or with the nationwide holidays of the country. For another country or without `COUNTRY`, these are the nationwide holidays of Germany. A list of a region is not part of the form, because it cannot match each grid operator.

## The tariff object

`Price::Schedule` answers which tier and which amount apply on a date or at a time. The amounts come from the month of the date. The build of the summaries, the hourly totals, the charts and the charging sessions ask this object. Each question names the price, and the tiers come from the windows of that price. The feed-in price has no windows, so it is tier 1 at any time. The electricity price at a time is the amount of its tier plus the difference of the tier of the grid fee.

## Energy per tier in the summaries

On a day with windows, the summary stores the energy of tier 2 and up of each price with tiers. The electricity price has the aggregations `sum_tier2` and `sum_tier3`, the grid fee has `sum_grid_fee_tier2` and `sum_grid_fee_tier3`. A tier of a sensor is a tier of the tariff that bills the energy of the sensor. At the moment, this is always the electricity price with its grid fee. Tier 1 of each price is the daily sum minus its other tiers. While a price has tiers, a day without its windows gets no tier values of it, and the build removes the ones of an earlier build.

Only the sensors that the electricity price applies to get these rows. A finance sensor names them in `electricity_sensors`. These are the grid import, the grid shares of the consumers, the discharge of the battery with its grid share, the grid share of the charge, and the parts of the total consumption.

The energy of a window is the integral over its range, as the daily sum is. For each price, the tier with the most windows of a day is the daily sum minus the other tiers of that price. If tier 1 has as many windows as another tier, tier 1 is the rest. A tier that covers the whole day needs no query.

The integral of a window covers its samples alone. The segment between the last sample before a tier boundary and the first sample after it is not split. It goes to the tier that the build does not read. Midnight is no such boundary, because the daily sums end there as well. An exact split needs the samples around each boundary, and reading them costs more than all windows together. The error is one sample interval at each boundary inside the day.

The house power of InfluxDB holds the consumers that the configuration excludes from the house, but the daily sum of the house does not. Each window takes them away from the house as well. The hourly totals do the same.

The grid shares of the consumers get the correction of the daily sums again for each stored tier (see `SummaryCorrector`). The target is the grid import of the tier plus the grid discharge of the battery in the tier. A consumer whose own energy has no tiers uses its corrected daily sum as the cap. The tiers of a price of a sensor never hold more than its corrected daily sum. If they do, after a meter failure for example, the tiers above 1 shrink by the same factor, so tier 1 is never negative.

## Money

The money stays a calculation at the time of the query. The summaries hold energy, not money. The helper in `FinanceBase` prices the energy of each tier at its amount, and adds the difference of each tier of the grid fee to its tier 1:

```
(E - E2 - E3) * p1 + E2 * p2 + E3 * p3 + G2 * (g2 - g1) + G3 * (g3 - g1)
```

`E2` and `E3` are the energy of the tiers of the electricity price, `G2` and `G3` the energy of the tiers of the grid fee. A missing tier, or a day without a grid fee, counts as zero. While a price has amounts of some months, the SQL joins the amounts of the month of each day. Otherwise the SQL stays as it was. The SQL twin is `electricity_cost_sql`, the Ruby twin is `FinanceBase.electricity_cost`. No sensor has a copy of the formula. Without a price with tiers, the SQL is the same as before the tiers.

The InfluxDB paths price by time:

- A point of a chart gets the prices of its date, and the amount of the tier at the middle of its bucket with the difference of the tier of the grid fee. If a tier boundary lies inside the bucket, all energy of the bucket gets the tier of its middle. An example is the bucket from 06:00 to 07:00 of the resolution of one hour, with a boundary at 06:30.
- The hourly totals read the energy of tier 2 and up of both prices in the timeframe. Each tier of the electricity price gets its amount, and tier 1 is the rest of the total. Unlike the summaries, they split the segment between the samples around a tier boundary at the boundary (see `RangeIntegrals`). The value at the boundary is the linear interpolation of the two samples. A timeframe of hours has few boundaries, so the two extra samples per boundary cost little. Each tier of the grid fee adds its difference. A sensor without the electricity price, like the lost feed-in revenue, prices the whole timeframe at once, as the daily sums do.
- A timeframe of hours can cover a change of the prices: a new entry, or the amounts of another month. The prices change at midnight, so the timeframe then splits at that midnight. Each part reads its own energy and is priced with its own prices, and the money is the sum of the parts (see `PricePeriods`). A timeframe within one set of prices reads nothing more.

The tooltip of the grid import shows the energy of each tier, so a user can compare it with the registers of a bill (see `Price::TierEnergy`). With tiers of both prices, it shows a group for each with its name, as a bill shows the energy price and the grid fee apart. A timeframe of hours reads the energy of each tier from InfluxDB, with the boundaries split as in the hourly totals. A timeframe can cover more than one price. The tiers of the same name, in any case, then make one row, and the days of a price without tiers make a row of their own.

The tooltip of a consumer and its insights show its energy by source: the PV share first, then the grid share by the tiers of one price. Both show the grid share as one row, with its tiers below it. Two groups would each add up to the grid share, which reads as a double count. The price is the electricity price if it has tiers in the timeframe, else the grid fee. A heat pump with a flat energy price and the grid fee of module 3 then shows its energy in NT. The PV share is the energy of the consumer minus its grid share. The grid share of the rest of the house is the grid share of the house minus the grid shares of the consumers inside it.

A charging session of the own wallbox stores its energy in tier 2 and up of both prices, of all of it and of its grid share. The keys are the names of the aggregations, like `sum_grid_fee_tier2`. These are the tiers of the tariff that bills the energy of the wallbox, as in the summaries. A session has few tier boundaries, so the segment around each boundary inside the session is split at the boundary, as in the hourly totals. A change of an amount prices the sessions again from these stored values. The figures without PV of the car and of the heat pump price the energy by its tiers as well.

## Grid energy through the battery

The battery can charge from the grid in a cheap tier and discharge in an expensive tier. `grid_energy_costs` prices that energy when it is bought. The grid costs of the consumers price it when it is used, at the tier of that time.

`battery_savings` therefore adds the grid share of the discharge at the amounts of its tiers and takes away the grid share of the charge at the amounts of its tiers. The costs of the consumers minus this term are then exactly `grid_energy_costs`. With one tier, the term is the amount times the grid energy that the battery lost. This changed `battery_savings` also for installations without tiers.

## Changes to a tariff

- A change of an amount alone, also of an amount of some months, changes nothing in the summaries. The charging sessions of the days of the entry get a new cost from their stored energy per tier.
- A new entry, a deleted entry, a new start date, or a change of the tiers or of the windows can move the tiers of a day. If the entry has tiers, had tiers before, or comes after an entry with tiers, the change deletes the summaries from the start of the entry, before or after the change, to the start of the next entry. A day before that keeps its entry and its tiers. The deleted days build again like the missing days after a reset (see `Price::Invalidation`). The charging sessions of these days get their energy per tier again in the same build.
- A change of the holidays of a price with tiers deletes the summaries of the days that become a holiday or stop being one.
- These rules apply to the electricity price and to the grid fee, each among the entries of its own name.
- A build of the summaries that runs during a change of a price writes nothing for the days that it read with the old tariff. These days build again later.
- While a day of their range has no summary, the amortization and the savings of the car and of the heat pump put no figure into the cache. A cached figure would show the money from before the rebuild.

## Rollback

An older version reads the amount of tier 1 alone and does not know the grid fee. So it prices all energy at tier 1 of the electricity price, in each month. An older version does not know the aggregations of the tiers. If it builds a day again, the old tier values stay and are wrong. After a downgrade and a new upgrade, the summaries need one reset in the system settings. The release notes say so.

## Room for dynamic prices

Dynamic prices from the spot market are not part of this work, but it must not block them. A dynamic tariff has 96 prices per day, so it needs costs that the build of the summaries calculates and stores. That path comes next to the tiers and does not replace them. The tier values stay useful: they let stored costs be calculated again after an amount changes, without a new build from InfluxDB. A dynamic energy price can also combine with the layer of the grid fee (§14a EnWG module 3).

Three rules keep this possible:

1. Each path asks one place which amount applies at a time. The build of the summaries, the hourly totals, the charging sessions and the comparisons without PV ask `Price::Schedule`. A point of a chart asks `FinanceCalculation#prices`. A dynamic price takes its amounts from a price sensor and comes in at these places.
2. For stored energy, the tier formula exists only in the helper in `FinanceBase`, in SQL and in Ruby. The hourly totals of InfluxDB price each tier through the calculation of the sensor, because that calculation need not be linear (see `FinanceCalculation#tiered_value`). On both paths, the same amount in each tier gives the figures of one tier.
3. No new code expects that `amount_per_kwh` always has a value. A dynamic entry has no fixed amount.

The same rules keep a separate rule for the savings of a consumer possible ([#4850](https://github.com/solectrus/solectrus/issues/4850)). A load that can move in time, like a water heater or a car, uses PV at noon. Without PV, it runs in the cheap tier. Its savings are then worth the amount of the cheap tier, not the amount of the tier at the time of use. A fixed tier per consumer, like NT all day, changes only the formula in `FinanceBase`. It needs the daily sum of the consumer and no new build of the summaries.

## Room for tariffs per meter

A consumer can also have a tariff of its own, like a heat pump with a meter of its own ([#4850](https://github.com/solectrus/solectrus/issues/4850)). This is not part of this work either. The tariff belongs to the meter, not to the consumer, because the wiring of the meters decides the bill:

- In a cascade, the meter of the heat pump is behind the main meter. The bill is `(Z1 - Z2) * p_house + Z2 * p_heatpump`, with `Z1` the import of the main meter and `Z2` the reading of the meter of the heat pump. So the heat pump pays its own price for all of its energy, also for its PV share. Each kWh of PV that the installation uses itself saves the price of the house.
- With a separate meter, the heat pump does not get PV. All of its energy is grid import at its own price, and the main meter does not count it.

Four rules keep this possible:

1. A tariff belongs to one meter, and each price entry to one tariff. The electricity price of today is the tariff of the main meter.
2. A meter is a sensor that the build of the summaries derives from measured sensors, like the grid import minus the meters of a cascade. An integral is linear, so the build integrates each sensor over the windows of the tariff and subtracts after that.
3. The tier aggregations of a sensor are the tiers of the tariff that bills its energy, with its grid fee. Each meter gets its tiers from the windows of its own tariff, so the limit of three tiers applies to each price of each tariff.
4. Each question to `Price::Schedule` names the price. A second tariff is a further name.

Out of scope: dynamic prices, a separate tariff per consumer or per meter, and tiers for the feed-in price.
