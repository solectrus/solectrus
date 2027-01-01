<!--
Release notes for the next release. Add a line in the SAME commit that makes the
change. The release skill takes this file, translates it, and empties it again.

What goes in: a change a user notices without being told where to look. Not
dependency bumps, refactorings, tests, CI, lint fixes. Not small visual polish
either, like a spacing, a shade or a shorter label. Reverted before the release?
Delete the line. A bug that arose after the last release gets no line either,
because no user has seen it. To tell the two apart, run `git tag --contains
<sha>` on the commit that caused the bug. An empty result means that no release
carries it.

How to write it: one line, English, the words of the user interface. One or two
short sentences, three for a big feature. Name what changed for the user, not
how it was built, and leave the details to the app. Extend an existing line
instead of adding a second one on the same topic. Add "(#5886)" when an issue or
a discussion drove the change. Under "Fixes", write what works now, and name in
a few words what went wrong before, so a reader knows the bug.

Keep every section, an empty one included.
-->

## New features

- An electricity price can have up to three price tiers per day, such as HT and NT, with time windows by day of the week, month and holiday. A time-variable grid fee (§ 14a EnWG module 3) can add its own price tiers on top (#4832, #6250)
- The flat reduction of the grid fee (§ 14a EnWG module 1) can be entered per year in the settings of the grid fee. It lowers the base fee, shared out over the days of the year (#6420)
- An electricity price or a feed-in price can be dynamic, with a price for each quarter hour, like the one of Tibber or aWATTar. The price comes from public exchange data or from a sensor. HELIOS sets up the exchange data for the currency euro, except in countries with several bidding zones, like Italy (#2150, #4947)
- The balance offers a chart of the electricity price in the group Finance, from the quarter hours of a day to the mean price paid per kWh of each month or year (#2150)
- With a dynamic price or price tiers, the outlook shows the price of each quarter hour below the PV forecast, from green for cheap to red for expensive (#2150)
- A bonus of the electricity supplier can be entered in the settings, for the car, the heat pump, the battery or the contract. It lowers the costs in its period. An AI agent with write access can enter it too, for example from a screenshot (#6318)
- The admin sees a band when updates are available for PostgreSQL, Redis, InfluxDB or HELIOS.

## Improvements

- The app has a more uniform look, with one set of colors, text sizes and corners. Text and figures are easier to read, also in dark mode.
- The page Forecast is now called Outlook. It shows the temperature as a curve and the expected PV energy below each day, and a hover or a zoom shows the same time in all charts. Old bookmarks keep working.
- Forecasts are now drawn as solid lines instead of dashed ones, and the charts shade the time to come.
- The car overview of a day now shows the state of charge as a large chart, with the drives and the charging sessions above it. Each has its distance or its energy beside it, and a zoom button shows the chart in the whole window.
- The car overview shows the costs beside the charged energy and the distance, and Driving now stands above Charging. On a phone, a tap on either figure opens Charging or Driving.
- The car overview of a day without charging no longer offers to add a charging session if the state of charge only falls.
- The list of the charging sessions now shows the sessions at the wallbox and offsite together, with a filter by car and place.
- The comparisons with a combustion car and with an oil or a gas heating now show how much of the savings the PV system brings, as "Saved by PV".
- The details of a figure on a phone are shorter and follow one order: energy, money, calendar. The grid costs are split into base fee and energy costs, as on a desktop.
- The settings on a desktop list their sections in a column at the side, and the access for AI agents has a page of its own.
- The page More on a phone is shorter. Language, theme, color palette and fullscreen moved to the page Appearance.
- The battery savings no longer count the grid energy that the battery loses (#4832, #6250)
- The base fee of an electricity price can now be negative (#6287)
- The costs of a long timeframe, like a year, now load faster.
- While the daily summaries are calculated, the page now tells the number of days and the reason, like an update or a changed dynamic price.
- Without a login, the state of charge of a car on the balance now ends with the day before yesterday, like the car page. The live view stays visible.
- AI agents can no longer add or change a price of the tariffs, because a wrong price changes every cost from its start.

## Fixes

- The daily summaries now also contain the grid shares of the consumers when the sponsor features are locked. Before, they were missing for these days after a later sponsorship. A reset of the summaries in the system settings adds them to past days.
- The costs and the revenue of a timeframe of hours, like the last 24 hours, now use the right prices when a new price starts within it. Before, the prices of today applied throughout.
- A new car now gets the wallbox charges of its whole period of use. Before, charges from the time before it was added could stay unassigned (#6256)
- The charts of the last hour now show a consumer like a wallbox in full when its source sends a value only on a change, like Home Assistant. Before, it showed only as short peaks (#6260)
- The car overview now keeps the split into PV and grid while a car is charging. Before, the split could disappear for a while.
- The chart of the fuel prices now changes at the date of the new price. Before, it did so a week too early, for gas a month.
- The live view now updates at the rate of the measurements. Before, other requests, like one of an AI agent, could slow it down to one update per minute.
- The live charts now stop a curve when its source goes offline while another one still delivers. Before, the old values continued for up to 15 minutes, until a reload of the page.
- The PV forecast now shows its range only on the days that have one. Before, a wide strip could cover the days in between.
- The balance, the outlook and the single values now fit a phone in landscape. Before, parts were cut off and the charts of the forecast were flat lines.
- The tables of the house consumption and of the generation now scroll in a short window. Before, their lower part was cut off, like on a tablet in landscape (#6254)
- The appearance and the notifications on a phone now open as often as needed. Before, the second visit could leave every page empty until a restart of the app.
- The list of the charging sessions on a phone now shows the full start time. Before, it was cut off.
- The details of the grid power now show the amount of the costs or the feed-in beside a short bar. Before, it was white on white.
- The values in the tooltip of a chart now stay in one column beside a long label. Before, one could stand out to the right (#6289)
- The form of an entry, like a price, now keeps its save button when the window gets narrow. Before, the button disappeared (#6356)
- The button to discard the changes of a form now also works after an error. Before, it did nothing.
- The date "Effective from" of a price now rejects a typo like the year 202027. Before, it was saved and the price never applied.
- The menu entry of HELIOS now stays when HELIOS does not answer for a moment. Before, it could disappear for a day.
- The day of a car now names the goal of a drive also when the car reported its position a moment after the distance. Before, the goal could be missing.
- The day of a car now puts a drive on the right side of a charge, and two drives no longer overlap. Before, a few kilometres after a charge could show as a drive of some seconds before it.
- The state of charge and the range of a car now keep their last value when the car is offline and its source sends 0. Before, the 0 could assign a charge to the wrong car and distort the costs per 100 km.
- The map of the car now tells when it could not be loaded. Before, the box stayed empty.
- The pages with the data of today now open reliably with the odometer of a car. Before, they could show an error now and then.
- The app is now easier to use with a keyboard and a screen reader, and shows less motion when the system asks for it. Before, the keyboard focus was often invisible and some names were missing.
- An AI agent can now confirm a proposed charging session when it names the session by its id. Before, this gave an error (#6384)
- An AI agent no longer gets a ranking of the maximum house consumption when it is calculated without a consumer like the heat pump. Before, the answer was the maximum with this consumer.
- An AI agent now recognizes a charging session that was entered before, by its day, energy and cost. Before, an invoice without the times could add it twice.
- An AI agent with an outdated list of tools can now tell how to refresh it. Before, a call of a removed tool gave an error without a reason.
- A charging session can now have an address that is not found, like a station at a motorway without a street. The address stays as text, and a hint says so, in the form and for an AI agent. Before, this gave an error (#6407)
- A proposed charging session now stays when another one within an hour of it is confirmed or dismissed. Before, it disappeared (#6408)
- The way back to a comparison or to the list of the charging sessions now shows the page alone. Before, the timeframe selection could still cover it and not close.
- A ranking of the lowest months or of monthly averages now counts the last month in full. Before, its last day could be missing.
- The live view and the day of a car now fit the window of a small laptop. Before, the page scrolled without need.

## Maintenance

- After a downgrade to an older version and a new upgrade, the summaries need one reset in the system settings (#2150, #4832, #4947, #6250)
