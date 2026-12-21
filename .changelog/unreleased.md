<!--
Release notes for the next release. Add a line in the SAME commit that makes the
change. The release skill takes this file, translates it, and empties it again.

What goes in: a change a user can see or feel. Not dependency bumps,
refactorings, tests, CI, lint fixes. Reverted before the release? Delete the
line. A bug that arose after the last release gets no line either, because no
user has seen it. To tell the two apart, run `git tag --contains <sha>` on the
commit that caused the bug. An empty result means that no release carries it.

How to write it: one line, English, the words of the user interface. Name what
changed for the user, not how it was built. Add "(#5886)" when an issue or a
discussion drove the change. Under "Fixes", write what works now, and name
what went wrong before, so a reader knows the bug.

Keep every section, an empty one included.
-->

## New features

- An electricity price can have up to three price tiers per day, such as HT and NT, each with its energy price and its time windows by day of the week, months and holidays. A time-variable grid fee, like the one of § 14a EnWG module 3, can add up to three price tiers of its own on top. Every kWh costs the energy price of the price tier in which it came from the grid, with the difference of the price tier of the grid fee. Some months can have other amounts, like a winter price. The tooltip of the grid import shows the energy of each price tier, to compare with the registers of a bill. The tooltip of a consumer shows its energy from PV and from the grid in each price tier (#4832, #6250)
- An electricity price or a feed-in price can be dynamic, with a price for each quarter hour from the spot market, like the one of Tibber or aWATTar. Each kWh costs or earns the price of its quarter hour. An entry takes the exchange price from public data, which HELIOS sets up for the currency euro, except in a country with more than one bidding zone, like Italy or Sweden. A factor adds the VAT, and a surcharge per kWh adds the grid fee, the levies and the surcharge of the supplier, or takes off the fee of a direct marketer. An entry can also take the final price of the supplier from a sensor, like the one of tibber-collector, for example from the start of the contract on. A time-variable grid fee adds its price tiers on top, as with a fixed price (#2150, #4947)
- The balance offers a chart of the electricity price in the group Finance. A day shows the price of each quarter hour as a bar, as the outlook does, from green for a cheap to red for an expensive quarter hour. The live view shows the last hour as a line in steps, in the colors of the whole day. A week, a month, a year and all years show the price paid per kWh of each day, month or year, in a band from the lowest to the highest price of a typical day, in the same colors. For a year and all years, the tooltip adds the lowest and the highest price of the period. The bar of the grid import and its tooltip show the price of now in the live view and the mean price paid per kWh of a timeframe. A click on the price in the bar opens the chart of the price. With the euro, the dollar or the pound, the chart and the bar show the price in cents (#2150)
- With a dynamic electricity price or with price tiers, the outlook shows the price of each quarter hour in a low chart of bars below the PV forecast. They run from green for the cheapest quarter hours to red for the most expensive ones, and the cheapest and the most expensive one show their price. With the euro, the dollar or the pound, the chart shows the prices in cents. The names of the days then stand below this chart, and the energy of each day below the PV forecast. So the cheap hours and the sun show one above the other (#2150)
- The admin sees a band when updates are available for PostgreSQL, Redis or InfluxDB. Without HELIOS, its button leads to HELIOS, which makes such updates easier. With HELIOS, the button opens HELIOS, and the band also reports an outdated HELIOS. After an update, the band goes away when the admin returns to the tab. "Remind me later" hides the band for 14 days.

- A bonus of the electricity supplier can be entered in the settings, below the tariffs. It has a period of its own, like a month, a year or a billing from the 12th to the 11th. With a bonus for the car, the heat pump or the battery, like the one for charging the car at times that the supplier controls, the energy that it took from the grid in the period gets cheaper, so the grid costs, the mean price paid per kWh and the costs of the car or the heat pump fall, also in the comparisons with a combustion car and with an oil or gas heating. The tooltips of the grid import, the costs, the heat pump and the charging of the car show the bonus in a row of its own. A bonus for the battery counts for the savings and the amortization. A bonus for the contract, like one for new customers, lowers the base fee in its period (#6318)
- An AI agent can enter a bonus of the electricity supplier, for example from a screenshot of the supplier's app. If a month shows a bonus for the car and one for the battery, the agent enters both. This needs the write access in the settings of the AI access (#6318)

## Improvements

- The car overview on a phone shows costs beside the charged energy and distance. Tap either figure to open Charging or Driving.
- The car overview on desktop shows charging and driving costs beside their totals. The tooltip of the bar of the charging sources names the energy and the share of each source.
- The car overview on a phone shows the savings against a combustion car in green beside a piggy bank, or in red for a loss, like the savings of the heat pump. On a desktop, the bar now names them "Savings".
- The tooltip of the charging cost now names the cost of charging away from home "Offsite charging", like the tooltip of the charged energy. Before, it read "Price paid".
- The page Forecast is now called Outlook, also in its address /outlook. The old address /forecast leads there, so bookmarks and the installed app keep working.
- With the chart of the price, the outlook now fills the height of the window on a desktop. Before, its charts stopped at a height of 700 pixels. The PV forecast now takes more of the height than the temperature.
- The outlook shows the temperature as a curve over a faint area, without the bar of the lowest and the highest value of each day. The lowest and the highest temperature show their value. Its axis spans the temperatures in round steps instead of starting at zero. A hover over one chart of the outlook shows the same time in all of them. All charts of the outlook shade the hours to come, in place of the dashed line of now. Each axis shows its unit in place of its top number, so the charts get more of the width. Below each day, the PV forecast shows the expected energy in green. A phone in landscape shows the temperature beside the PV forecast.
- Forecasts are now drawn as solid lines, like the PV forecast and the temperature forecast. Before, they were dashed, and the dashes drew the eye more than the measured values. The PV forecast for the rest of today in the balance shows a faint area below its line instead of a hatched one. The shade after now, or the faint color, still marks a forecast.
- The pages look the same everywhere now: one set of colors, text sizes and corners, also in dark mode. Cards, hints and buttons share one style.
- Amber now marks only small signals, like an icon, a dot or the middle step between green and red. Warnings stand on a neutral ground, and the band at the top of the page takes a softer amber. The state without a sponsorship, the tip about the free month, the note that only the admin sees the latest days and the current entry of the top 10 are indigo. Before, all of them were amber, and hints had a ground that looked gray in dark mode.
- The states of charge in the balance and the share of PV of the heat pump and of a charge now set a space before the percent sign, like every other figure. Before, they read "64%" beside "43 %".
- The details of a consumer on a phone and the tooltip of the heat pump name the energy by source in short, "PV" and "Grid", so each row fits on one line.
- The texts of the app no longer address the reader, apart from the sponsoring. They state the fact instead, like "The registration requires the login as an administrator".
- Gray labels are a little darker in light mode, so they are easier to read on a gray ground.
- The charts of the current day in the balance shade the hours to come, as the outlook does. The timeline of the current day on the car page shades them too, in place of the dashed line of now. The chart of the amortization shades the years to come in the same way, with a faint area below the projected balance in place of the dashed line of today and the hatching.
- Green, amber and red figures and the red count of new notifications are a little darker in light mode, and the text on the bars of the balance picks dark or light by the color of the bar. All are easier to read now.
- The access for AI agents has a settings page of its own, and the page System holds the daily summaries alone. The switches of the access take shorter labels, like "Zugriff auch auf Rohdaten", with their explanation in readable size below. A phone shows them in groups like the settings of iOS, with the address and the permissions only while the access is on.
- The switch in the head of a list, like the one of the places, shows its text in the size of the sums beside it. In dark mode, it sits a step deeper than the head of the list.
- The list of the charging sessions now shows the sessions at the wallbox and offsite together. One button filters it by the car and by the place of the charge, and names the current choice. Before, the list showed either the wallbox or the offsite sessions.
- A list of the charging sessions of one car no longer repeats the name of the car in each row, because the filter already names it.
- On a desktop, the button for a new charging session now stands at the right end of the head of the list. Before, it stood in the header of the page.
- On a desktop, the map of the charging sessions and of the places now opens with an icon beside the filter or the switch. Before, a link with text stood beside the sums.
- The switch of the places (Destinations, Visits) shows an icon beside each name.
- An empty list of charging sessions shows the icon of its kind and a short title, with the name of the car below it.
- The settings on a desktop list their sections in a column at the side instead of a row of tabs, with the pages of the current section below it. The buttons Save and Discard stay at the bottom right of a form, dimmed while nothing changed. A button for a new entry stands beside the title of the page.
- The page More on a phone is shorter. Language, theme, color palette and fullscreen moved to a page Appearance of their own, next to the settings. HELIOS moved to the group SOLECTRUS, and the comparison with a combustion car opens from the car page only. The state of the sponsorship no longer looks like a button when it leads nowhere.
- The battery savings now count the grid energy that the battery takes in and gives out again. The grid energy that the battery loses no longer counts as a saving, so the costs of the consumers minus the battery savings match the grid costs (#4832, #6250)
- The base fee of an electricity price can now be negative, like when the flat reduction of the grid fee of § 14a EnWG module 1 is higher than the fixed charges. The costs then show it in green, as a credit, and so grid costs below zero (#6287)
- The costs of a long timeframe, like a year or all years, now load faster, above all with many price entries.
- AI agents can no longer add or change a price of the tariffs. A price is entered in the settings alone, because a wrong price changes every cost from its start.
- In dark mode, the range of the PV forecast shows stronger, in the outlook and in the PV chart of a day.
- The chart of the fuel prices is larger on a desktop and marks the lowest and the highest price on its line, like the temperature of the outlook. With the prices of more fuels, they stay above the chart.
- The comparison with a gas heating shows the gas price in cents, like the electricity price, for example 11.45 ct/kWh. The hint beside it now says that the price is the average of the current contracts of households. Offers for new customers often differ a lot.
- The comparisons with a combustion car and with an oil or a gas heating now show beside the savings how much of them the PV system brings, as "Saved by PV". Before, they showed the savings without PV, which were easy to mistake for the costs without PV.
- The comparison with an oil or a gas heating links the generated heat, the performance factor and the electricity needed of the heat pump to the heat pump page. The fossil heating names its heat "Identical generated heat", so it is clear that both columns make the same heat.
- The details of the grid import on a phone are shorter: first the energy with the mean and the highest day, then the costs with the price. With price tiers, a bar shows the share of each tier.
- The details of a figure on a phone now follow one order: the energy with the mean and the highest day, then the money, then the calendar. Before, the money stood between the figures of the energy. The share of PV stands below the total, and the steps of the costs are closer together, so more fits on the screen.
- The details of an energy or of its costs no longer show the lowest day, because it is close to zero for most of them. A temperature still shows its lowest and its highest day.
- The calendar in the details of a figure shows stronger colors in dark mode, so the days stand out from the background.
- On a phone, the form of a payment of a car or of the heat pump now opens in a sheet over the list, like the form of a price. Before, it opened on a page of its own.

## Fixes

- On a phone, the details of the grid import now split the grid costs of a day, a month or a year into base fee and energy costs, like the tooltip on a desktop. Before, they showed the sum alone.
- On a phone, the appearance and the notifications now open as often as needed. Before, the second visit could leave every page empty until the app was restarted.
- The switches of the theme and of the color palette now slide their marking to the chosen option. Before, the marking faded out and showed again at the new place.
- The date "Effective from" of a price now takes a year of four digits, from 2000 to at most two years ahead. Before, a typo like the year 202027 was saved, so the price never applied.
- The costs and the revenue of a timeframe of hours, like the last 24 hours, and the points of its chart now use the prices of each day when a new price starts within the timeframe. Before, the prices of today applied to the whole timeframe.
- A label in a tooltip that takes two lines now stays left-aligned beside its color square. Before, its lines were centered.
- The tables of the house consumption and of the generation now scroll when they have more rows than fit in the window, and the amortization page now fits in the window. Before, a short window, like a tablet in landscape, cut off their lower part (#6254).
- A new car now gets the wallbox charges of its period of use. Before, a new car without past data got no charges from the time before it was added, so they stayed unassigned (#6256).
- The charts of the forecast now show their curves on a phone in landscape, side by side and with short names of the days. Before, both charts were flat lines there.
- A field of a form on a phone now keeps room for its value, like the running costs of the heat pump comparison. Before, a long label cut off the value.
- The list of the charging sessions on a phone now shows the full start time of each session. Before, the time was cut off, like "12:…".
- The tiles of the single values now keep a gap between the figure and its period on a phone in landscape. Before, both touched each other and the lower edge of the tile.
- The pages with a chart, like the balance, now scroll on a phone in landscape and show the figures and the chart in full. Before, the chart and the lower figures were cut off, and the lower tiles of the single values could not be reached.
- The button of the banner for the registration now keeps its label on one line. Before, a narrow screen broke it in two.
- The charts of the last hour now show a consumer that is taken out of the house consumption, like a wallbox, in full when its source sends a value only on a change, like Home Assistant. Before, the consumer showed only as short peaks every 5 minutes, and the house consumption dropped at the same moments (#6260).
- The page for the access of an AI agent now shows its hints with a tinted ground in dark mode. Before, the hints had no ground there.
- The PV forecast now shows its range only on the days that have one. Before, a range on a later day, like where pvnode expects snow, drew a wide strip across the days in between.
- The switches of the theme and of the color palette and the COP of the heat pump now show the keyboard focus. Before, the keyboard focus on them was invisible.
- The info icons now open their hint with the keyboard, and a screen reader reads the hint. Before, only a mouse or a tap opened it.
- The area below a temperature, like the outdoor temperature, now shows at each height the color of that temperature. Before, its colors were shifted, and the area below 0 °C took the coldest color throughout.
- The entries of a menu now show the keyboard focus, and a screen reader announces the menu as a list of links. Before, the focus on an entry was cut off or invisible, and the screen reader expected keys that the menu did not support.
- A screen reader now reads the full name of a shortened tab on a phone, like "Week" for "W", and names the bottom navigation, the row of tabs and the selects of the chart, the car and the Top 10 in the language of the app. Before, it read the letter alone, some names were English and the selects had no name.
- Buttons and links now show the keyboard focus also in a high contrast mode, like the one of Windows. Before, the focus was invisible there.
- The spinner of a loading part now stands still when the system asks for less motion, and a screen reader announces that the part loads. Before, it kept moving and said nothing.
- The dot for a new version now stops its pulse when the system asks for less motion. Before, it kept pulsing.
- The temperatures and the energy below the days of the forecast are now easier to read in dark mode. Before, they were dark gray on the dark ground.
- The details of the grid power now show the amount beside a short bar of the costs or the feed-in in red or green, and name the balance in English too. Before, that amount was white on white and could not be seen, and the balance was always called "Saldo".
- The fields of a form now sit in the card in dark mode, a step darker than the ground around them. Before, they were pure black and glared.
- The dots of the sensors in the details of a figure on a phone now stand out in dark mode. Before, a dark color like the one of the wallbox sank into the sheet.
- The pages of the settings on a desktop now react to the next click and to the mouse as soon as a page shows. Before, some pages, like the tariffs and the sensors, ignored both for a quarter of a second.
- The comparison of the car with a combustion car now shows the savings per 100 km right below the savings on a phone. Before, an empty gap was left between them while the car without PV was hidden.
- The live view now updates at the rate of the measurements. Before, a request for the current value of a forecast or a price, like one of an AI agent, could slow the updates down to one per minute.
- The tooltip of a chart now keeps every value in one column when a label is long, like the lost feed-in revenue of the heat pump. Before, its value stood out to the right of the others (#6289).
- The menu entry of HELIOS now stays, or returns within an hour, when HELIOS does not answer for a moment, like while it restarts for an update. A click on it then opens HELIOS. Before, the entry could disappear for a day, and a click led to the installation of HELIOS.
- A screen reader now names the x of the banner for the registration, "Remind me later". Before, it read the x as a link without a name.
- The map of the car now tells when it could not be loaded, like after a lost connection. Before, the box stayed empty, also on every other page with a map until a reload.
- With the odometer of a car, a page with the data of today now also opens when the clock of InfluxDB is slightly behind. Before, it could show an error now and then until a reload.
- The chart of the fuel prices, in the comparison with a combustion car and with an oil or a gas heating, now changes to a new price at the date of that price. Before, the line showed each price one week too early, the price of gas one month.
- The car overview now keeps the split into PV and grid while a car is charging. Before, a charge that had just started could show the charged energy and the charging costs of the whole timeframe without the split, until the power splitter caught up.
- The button to discard the changes of a form on a desktop now also works after an error, and brings back the saved values. Before, it did nothing once the form showed an error.
- The form of an entry, like a price or a payment, now keeps its save button when the window gets narrow while the form is open, or when a tablet turns to portrait. Before, the button disappeared until the window was wide again (#6356).
- On a phone, the form of an entry, like a price, no longer jumps to its first field when it shows an error. Before, the keyboard or a picker could open over the message.

## Maintenance

- After a downgrade to an older version and a new upgrade, the summaries need one reset in the system settings, because an older version keeps the energy per price tier and the money of a dynamic price as it was (#2150, #4832, #4947, #6250)
