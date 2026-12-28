# AI access (Model Context Protocol)

SOLECTRUS can expose its data to AI clients (such as Claude) through a
[Model Context Protocol](https://modelcontextprotocol.io) server, so you can ask
natural-language questions about your PV system ("Which day this year had the
highest solar production?", "How was my self-consumption last month?").

AI access (MCP) is a **sponsor-only feature** and is **disabled by default**.
Sponsors enable it under **Settings → AI access**. The endpoint
is read-only unless the admin allows [writing](#writing). It is protected by
OAuth 2.1 (authorization code + PKCE); the only credential is your existing
**admin password** (`ADMIN_PASSWORD`), and the authorization page accepts ten
attempts per three minutes from one address —
enough for the one time you type it, not enough to guess it. Without an
active sponsorship — or while the toggle is off — the endpoint and the whole
OAuth surface are invisible (respond with 404).

It is served at `POST /mcp` via stateless Streamable HTTP and offers these tools.
`POST` is the only method that carries the protocol: the transport is stateless,
so there is no GET stream and no session to terminate, and `PUT`, `PATCH` and
`DELETE` answer `405` with `Allow: POST`. (A browser opening `/mcp` gets a short
setup guide instead, for the admin alone.)

- `list_sensors` — discover available sensors: a compact index of name,
  description and which tools work for each sensor (`tools`). A sensor no tool
  answers for is left out: the index exists to pick a sensor to call something
  with. A client that knows the sensor name does not call it at all — the data
  tools take the name directly. `query` (a substring of the name, the
  description or the name the operator gave) and `category` narrow the index to
  the sensor a user named, which is what most calls want
- `get_sensor_details` — unit, display name, category and aggregations for a
  handful of named sensors, on the rare occasion the index is not enough
- `get_system_info` — installation date, currency, timezone, installed peak
  power, which subsystems (battery, wallbox, heat pump, forecast) are
  configured, the number and the name of each car, and when data last arrived
  (the cheap "is the system still delivering?" check)
- `get_prices` — electricity tariff and feed-in compensation (time-dependent);
  per price type the value `effective` on the requested date, the change
  `history` up to that date. For a past date, the changes up to today follow
  under `later`. A change after today is scheduled and comes under `upcoming`.
  A tariff with price tiers, like HT and NT, lists each tier with its rate and its
  time windows, and the holidays of each price
- `get_current_values` — current live readings, each with freshness metadata
  (`last_seen_at` and `age_seconds`, on every entry — a reported value carries
  them as much as a null one)
- `get_totals` — aggregated **historical actual** values for a timeframe
- `get_periods` — `get_totals` grouped: one value per day/week/month/year, in
  date order and dense (a period without data comes back as `null`). The series
  behind a chart, and literally the query the web UI plots its bars from
- `get_ranking` — best/worst days/weeks/months for one or more sensors, ordered
  by value
- `get_series` — sub-daily time series (intraday curves) for one or more
  sensors, over a short window only (at most 99 hours). It reads the raw
  InfluxDB samples; anything from a week upwards is a `get_totals` or
  `get_periods` question, answered from the PostgreSQL summaries
- `get_forecast` — forecast for the coming days: expected PV generation (energy
  still to come today and per upcoming day) plus the outdoor temperature
  (daily min/max/avg)
- `get_amortization` — profitability of the whole system: whether and when the
  investment pays off (break-even, NPV, IRR), combining the measured savings
  with the manually kept cash flow register
- `get_cash_flows` — that register itself: the single investments, subsidies,
  costs and revenue with date, category, amount, note, document number and
  origin, filterable by category and date range
- `get_car_costs` — the electric cars over whole days, for all cars or for one:
  the distance, the charging with its sources and cost, and the driving cost
  and consumption per 100 km. With fuel prices it adds the saving against a
  combustion car. Only an installation with a car offers it. It
  stops where more summaries are missing than one call builds, see
  [cars.md](cars.md#mcp)
- `get_charging_sessions` — the single charges of the cars, at the wallbox and
  away from it, with energy, cost, state and origin. A charge over midnight
  comes as one charge, like in the list of the browser. A proposal comes with
  its state, and a dismissed proposal stays out. Only an installation with a
  car offers it
- `get_car_payments` — the single payments of the cars, with their sums by
  category. Only where the settings list them, which needs fuel prices
- `get_heatpump_payments` — the single payments of the heat pump, with their
  sums by category. Only where the settings of the heat pump exist
- `list_measurements` — the raw structure of InfluxDB: the measurements that
  hold data, and the fields and tags of one measurement. See
  [Raw InfluxDB data](#raw-influxdb-data). Only when the admin allows raw data
- `get_raw_series` — the samples of any measurement and its fields, also of a
  field that no sensor reads. Only when the admin allows raw data. See
  [Raw InfluxDB data](#raw-influxdb-data)
- `set_car_payment`, `set_heatpump_payment` and `set_cash_flow` — add or change
  a payment of a car, of the heat pump or of the PV system. Only when the admin
  allows writing. See [Writing](#writing)
- `set_bonus` — adds or changes a bonus of the electricity supplier. Only when
  the admin allows writing. See [Writing](#writing)
- `set_offsite_session` — enters a charge of a car away from the wallbox, or
  completes the proposal of its time. Only when the admin allows writing. See
  [Writing](#writing)

> **Units after aggregation.** Summing a power sensor (unit `watt`) yields an
> _energy_, so in `get_totals`, `get_periods` and `get_ranking` the `value` is in Wh,
> not W (divide by 1000 for kWh) — never read a watt-sum as a power. The same
> holds for `co2_reduction`: unaggregated — a live reading or a `get_series`
> curve — it is a rate (`gram_per_hour`, the CO₂ avoided at the current
> generation), aggregated an amount (`gram`).

The backend (InfluxDB for live/hourly data, PostgreSQL summaries for
day/month/year) is chosen automatically based on the requested timeframe.

Those summaries are built on demand, and a tool call that needs them builds
them first — just as opening the corresponding page does. The running day
matters most here: it has no summary until something asks for one, so without
this a question about today would be answered `null` while the inverter was
feeding in. A call builds at most a month of missing days, and up to two
months in the period of a bonus of the supplier on top; where more are
pending — an instance whose history was never opened in a browser — the answer
carries a `summary_note` saying how many days it is missing, and the summaries
page builds the rest with a progress bar.

### Curves and rankings are an axis plus values

`get_series`, `get_periods` and `get_ranking` return the axis once and then a
bare `values` list — not one dated object per entry:

```json
{
  "sensor": "inverter_power",
  "unit": "watt",
  "start": "2026-08-06T00:05:00+02:00",
  "step_seconds": 300,
  "point_count": 288,
  "peak": { "at": "2026-08-06T13:05:00+02:00", "value": 8447.7 },
  "values": [0.0, 0.0, 12.4, null, 210.7, "…"]
}
```

`values[i]` sits at `start` + i steps — one step being `step_seconds` for a
curve, one `period` for the two summary tools. Two optional fields qualify
that, and each is absent when it has nothing to say:

- `indices` gives the step offset of every value, for the cases where they are
  not consecutive: `include_nulls: false` in `get_series`, which drops the
  empty buckets, and `get_ranking`, which orders by size. Without it,
  `values[i]` is at offset i — always so in `get_periods`, whose list is dense
  by construction.
- `partial_at` **names the steps** the window covers only partly — both edges
  of a rolling window, the period still running. It names them the way `start`
  names its own: an ISO period start in a ranking (`"2026-06-01"`), a bucket
  end in a curve (`"2026-08-06T07:05:00+02:00"`). Never a position in `values`,
  which would be a second index space beside `indices` and disagree with it as
  soon as the two differ. Such a value is smaller for having been cut, not for
  having measured less, so never compare it with an unflagged one.

`get_series` adds `peak`: the highest bucket of the curve, with its time. It is
derivable from the axis, and stated anyway, because deriving it means finding
the index of the maximum in up to 1440 bare numbers and converting that index
to a time. Measurement says what that arithmetic costs: on a curve peaking at
13:01, two runs out of three answered 12:02 and 17:13 — each with the right
value on the wrong clock. `peak` describes the curve as returned, so at a
coarse resolution it names a bucket, not a sample.

`get_ranking` adds `top` for the same reason: the first entry of the order,
with its period. With several entries, `start` is the earliest period, and a
model read it as the period of the first value. It named the right energy on
the wrong day.

A `null` value means "no data", distinct from a measured `0`. `get_series`
states its axis even when `values` is empty — the timeframe and the resolution
fix the grid whether or not a bucket carried anything.

`step_seconds` counts **real** seconds. Add it to the instant `start` names and
convert to local time; do not carry the UTC offset in `start` forward as if it
were fixed. Bucket edges follow the installation's timezone, so across a
daylight-saving switch a calendar day holds 23 or 25 points rather than 24, and
the local hours skip or repeat one. Neither is a gap in the data.

The reason is context, not bandwidth. A point cost about 50 bytes, of which
~33 were an ISO timestamp that `start` and `step_seconds` already determine —
one sensor over one day at `5m` is 288 points, and it fell from 14.8 kB to
1.8 kB. A curve is the largest thing this server returns, and the client pays
for it in its context window.

### Split sensors (`_grid` / `_pv`)

A sensor ending in `_grid` or `_pv` does not measure anything of its own: the
Power Splitter service divides a base sensor by where the energy came from.
Both halves therefore report `calculated: true`.

**A split is an aggregate and nothing else.** The Power Splitter writes one
value per cycle of several minutes, so a split divides a _period_ and never
reads an instant. Pairing it with a base sensor sampled seconds ago mixes two
states of the system, and the difference can then exceed the whole. Every `_pv`
half declares a range of `0..`, so that mix no longer surfaces as an impossible
negative share — it surfaces as a plausible zero, which is the worse failure
and the reason the live reading is withheld rather than repaired.

The condition is that the window is **over**, not that it is long: once a day
has ended, every cycle inside it has been written and the division is as exact
as it is for a year.

So a split carries no `c` — `get_current_values` rejects it and leaves it out
of the default set. Ask for the **base sensor** for live power. It does carry
`s`, but `get_series` answers only over a timeframe that has **ended**, and
never finer than `5m`. Nothing lifts that floor in practice: the shortest
timeframe a split can be asked for is a whole day, and a day already costs `5m`
under the shared point budget. `get_totals` has no such condition, and
`get_periods`/`get_ranking` answer wherever the summaries store the split.

(The SOLECTRUS UI shows the split only from a week upwards. That is a rendering
limit, not a data one: the split is drawn as stacked bars, and shorter
timeframes render as line charts.)

`list_sensors` also omits the splits from its index — they lengthen it without
carrying anything their base sensor and the suffix do not.
`conventions.suffixes.split_bases` names every base that has them, and
`get_sensor_details` answers for a split by name. A filtered call (`query` or
`category`) carries no `split_bases`: the whole `conventions` block is 4.4 KB
against 8.5 KB of sensors, so a filtered response keeps the `tools` letters
alone and names the call that gives the rest.

### A `null` always means "no data"

`get_totals`, `get_periods` and `get_ranking` all read a per-period value, and
all reject a sensor that has none instead of answering `null`. That covers every sensor whose
`aggregations` are empty — a status text, a setpoint, a chart-only composite
such as `power_balance` — and, for `get_totals` alone, a forecast sensor, since
the summaries hold no forecast. (`get_ranking` does answer for one: it ranks
what was _predicted_ for each past period.) No argument would help in either
case, so the error says what the sensor is rather than what to pass — which is
what keeps a `null` value meaning "this timeframe holds no data" and nothing
else. The `t` and `r` letters in each sensor's `tools` mark the same sets, so
the call can be avoided rather than corrected.

Every rejection also says what to ask instead, and reads that off the same
matrix rather than naming a tool from memory — so it can never point at a tool
that rejects the sensor too, and it says plainly where nothing answers at all
(a chart-only composite carries an empty `tools`, which is also why
`list_sensors` leaves it out). Where
one sensor is rejected and another name was merely unknown, the error carries
both, so a typo does not cost a second round trip.

### Actuals vs. forecast

`get_totals` is for **historical, measured** values only.

For the **forecast of the coming days**, use `get_forecast`. It returns the PV
generation as energy sums (Wh) and, when an outdoor temperature forecast is
configured, the daily temperature (°C):

```json
{
  "timezone": "Europe/Berlin",
  "generated_at": "2026-06-26T08:52:00+02:00",
  "generation": {
    "unit": "Wh",
    "today_remaining": 47250.0,
    "days": [
      { "date": "2026-06-27", "expected": 58800.0 },
      { "date": "2026-06-28", "expected": 58800.0 }
    ]
  },
  "temperature": {
    "unit": "°C",
    "days": [
      { "date": "2026-06-26", "min": 12.0, "max": 20.0, "avg": 16.8 },
      { "date": "2026-06-27", "min": 11.5, "max": 21.0, "avg": 17.2 }
    ]
  }
}
```

- `generation.today_remaining` is the energy still expected **after now** —
  already generated energy is excluded, so it never double-counts the current
  day. `generation.days` lists the full expected energy per upcoming day, as far
  as the forecast reaches (typically a few days); days too sparse to integrate
  are omitted.
- `temperature.days` gives daily min/max/avg for today and the upcoming days. It
  is omitted entirely when no outdoor temperature forecast is configured.

Where no forecast has been stored at all — the provider is not set up, has not
been fetched yet, or is failing — `today_remaining` is `null` and a
`forecast_note` says so, next to an empty `days` list:

```json
{
  "timezone": "Europe/Berlin",
  "generated_at": "2026-06-26T08:52:00+02:00",
  "forecast_note": "No forecast data is stored, so this is NOT a forecast of zero: …",
  "generation": { "unit": "Wh", "today_remaining": null, "days": [] }
}
```

A `0` would be a number, and a number reads as a prediction. Report that case as
"no forecast available", never as "no generation expected".

For the predicted power **curve** (intraday shape), use `get_series` on the
forecast sensor instead. To judge whether a whole month/year will be good,
combine `get_forecast` with `get_totals` for the measured part and earlier
years.

### Profitability

For questions about whether the system pays off — break-even, payback,
NPV/IRR — use `get_amortization`. It combines the measured savings with the
manually kept cash flow register (investments, subsidies, operating costs,
revenue) and returns the amortization degree, the net position as of today,
the break-even date and the key financial figures. Two optional parameters
allow what-if scenarios: `period_years` (10–30, default 20) and `interest_rate`
(0–10 % p.a., default 3). Both are clamped into range rather than rejected, and
the response echoes what was applied. The lower bound of `period_years` grows
with the age of the system: a period that has already ended says nothing about
the investment, so a system running for 12 years cannot be evaluated over 10.
If no cash flows are configured yet, the tool reports that there is nothing to
amortize.

The figures aggregate the register, so a question about a single entry ("what
did the battery cost?", "which repairs were there?") is answered by
`get_cash_flows` instead. It returns the entries themselves — date, category,
amount and the note that was typed with them — optionally narrowed by
`categories` and by a `from`/`to` date range, `desc` by date and capped at
`limit` (default 50, at most 200). `total_count`, `sum` and `sum_by_category`
always cover every matching entry, so a limited list still adds up to the
totals above it. The category, not the sign of the amount, decides how an entry
counts: `investment`/`subsidy`/`refund` shape the investment base,
`compensation`/`manual_savings`/`operating_cost`/`repair` the operating cash
flow, and `other` counts nowhere.

### Locations

A location tells where a person was. The cars are the only source of
locations: the coordinates of a car, from the sensors `car_latitude_<n>` and
`car_longitude_<n>`, and the address and the position of an offsite charging
session. In the browser, only the admin sees them.

The server does not offer the locations by default, because the data goes to
the provider of the AI. A series of locations shows the movements of a person,
also of other people who drive the car. The admin turns them on under
Settings → AI access, with "Access to locations too" below the MCP switch.
Then every tool answers for the location sensors, the raw data tools included, and
`get_charging_sessions` and `set_offsite_session` give the address and the
position. The checkbox
shows once MCP is on, and switching MCP off takes the locations back.

### Writing

An AI client can enter data that comes from a document, for example a payment
from a bill. The tools that write are off by default,
because a client can act on content that the admin did not check, like an
e-mail. The admin turns them on under Settings → AI access, with "Allow write
access" below the MCP switch. Without the setting, the server does not offer
the tools and calls itself read-only. Like the other parts of MCP, the setting
holds only while MCP is on.

No tool writes a price of the tariffs. A price changes once or twice a year,
and a wrong price changes every cost from its start. The admin enters it in
the form.

The rules for the tools that write:

- A tool adds and changes entries. No tool deletes an entry, and the server
  asks a client not to offer a change in its place, like an amount of 0.
- The server asks a client to check an entry against the instance first. If
  the user does not say what a payment belongs to, or which car charged, and
  more than one is possible, the client asks instead of recording. It asks
  too when the data contradict the values.
- An entry follows the same rules as in the form. The tool reports what the
  rules reject, and saves nothing.
- An entry that a client wrote carries a mark with a robot in its list, until
  the admin saves it in the form.
- A client reads the same document more than once. The second time, the tool
  finds the entry of the first time and changes nothing.
- Each answer names the `id` of the entry, and so do the lists of
  `get_cash_flows`, `get_car_payments`, `get_heatpump_payments` and
  `get_charging_sessions`. A call with this `id` changes only the values that
  it gives, also the values that find the entry, like its date or its
  category. The other values stay. This works only for an entry that a client
  wrote and the admin has not saved since, so a client can correct its own
  mistake but not an entry that the admin checked. The one exception is an open
  proposal of a charge (see `set_offsite_session` below). Without `id`, or with
  `null`, a call must give the values that find an entry.

Three tools write a payment:

- `set_car_payment` writes a cost or an income of a car, as in Settings >
  Electric vehicles. Like the page of the payments, it needs the fuel prices
  for the comparison with a combustion car.
- `set_heatpump_payment` writes a cost or an income of the heat pump, as in
  Settings > Heat pump. It needs the settings of the heat pump.
- `set_cash_flow` writes a cash flow for the amortization.

A call without `id` gives the date, the category and the amount, and a car
payment gives the number of the car. The date must be an ISO 8601 date. A payment
can also carry the number of its document, like the number of a bill, as
`reference`. Each kind of payment holds a number once. The number finds the
payment again:

- With a number that is known, the tool changes that payment. It keeps the
  note when the call leaves it out.
- With a new number, the tool adds the payment. If a payment without a number
  has the same date, category and amount (and car), the tool adds nothing.
  The answer is `exists` and names that payment. It is probably the same
  payment, entered by hand.
- Without a number, a payment with the same date, category and amount (and
  car) also gives `exists`. To add a second, equal payment, the client gives
  the number of its document.

Without a number, a tool changes a payment only by its `id`, so only an own
payment that the admin has not saved yet. The forms show the number as
"Document number", so the admin can add or correct it.

`set_bonus` writes a bonus of the electricity supplier, as in Settings > Tariffs
(see [tariffs.md](tariffs.md#bonus-of-the-supplier)). The call gives what the
bonus is for, its first and its last day, and the amount. The number of the car
is necessary only with more than one car.

A bill or a screenshot often shows one total for several consumers. The client
then records one bonus for each consumer and not the total. So the number of the
document cannot find a bonus again, and the tool takes none. The consumer and
the period find it. If there is one already, the answer is `exists`, also with
another amount. The client can correct an own bonus by its `id`. The admin
changes the others and adds a second bonus for the same period in the settings.

`set_offsite_session` enters a charge away from the wallbox, for example from
the receipt of a charging provider. The call gives the number of the car and
the start, and mostly the end, the energy and the cost. A time must be in ISO
8601 with its offset, like `2026-03-15T14:05:00+01:00`, because a receipt
can show the local time of another zone. The car and the time find the
session (see [cars.md](cars.md#proposals)):

- A car charges at one station at a time. So a session of the car that counts
  and overlaps the time is the same charge, and the tool changes it.
- Else, a proposal of the car within an hour of the time gets the values of
  the receipt. It keeps its state of charge and counts from then on. The
  answer is `accepted`.
- Else, a session of the car that counts, on the same day with the same energy and
  cost, is the same charge with another time. An invoice of the month often lists
  a charge without its time. The tool adds nothing, and the answer is `exists`.
- Else, the tool adds a session.

The `id` of an open proposal, from `get_charging_sessions`, also finds it. The
answer is `accepted` too. If the call gives another car, or a time more than an
hour away from the proposal, the tool rejects it and saves nothing.

The address of the receipt goes through the same lookup as in the form. If the
lookup finds no street or building, the tool still saves the charge with the
address as text, and a `hint` in the answer says so. The answer gives the
address and the position only when the admin allows [locations](#locations). The
position of a proposal comes from the car, so it stays hidden otherwise.

### Raw InfluxDB data

The sensor tools read only the configured sensors. The same InfluxDB bucket
often holds more measurements and fields than that, written by collectors and
devices that no sensor reads. `list_measurements` and `get_raw_series` read
these too, so a technical diagnosis needs no export from the InfluxDB Data
Explorer.

The two tools are off by default. The admin turns them on under
Settings → AI access, with "Access to raw data too" below the MCP switch.
Then a client can read every measurement in the bucket, also data that SOLECTRUS does not use.
The checkbox shows once MCP is on, and switching MCP off takes the raw data
back. Without the setting, the server does not offer the two tools, and
`list_sensors` does not search the raw data.

`list_measurements` without arguments lists the measurements that hold data
within the lookback (30 days by default, 366 at most). With `measurement`, it
gives each field with its type (float, integer, boolean or string), its newest
value and time, and the values of each tag. A field that a sensor reads
carries the name of the sensor, because the sensor tools give unit and
summaries for it.

`query` searches the names of the measurements and of their fields. One
match gives the fields at once. No match says that the instance holds no such
data, so a client stops searching. If the admin allows raw data, a `list_sensors`
search without a match looks in the raw data as well. It names the
measurements that hold the word, or says that there are none.

`get_raw_series` takes one measurement, up to 10 fields and an optional tag
filter. The window is `start` and `stop` as ISO 8601 timestamps, or a
`timeframe` as in the other tools. Without aggregation, the tool returns
every sample over at most 7 days. With `last`, `mean`, `min`, `max` or `count`, it
returns one value per window of the resolution, over at most 366 days. The
coarsest resolution is 6 hours. The windows align to UTC, because InfluxDB
cannot aggregate windows on the local timezone in its storage engine. It then
reads every sample, and one field over a year takes several seconds. A
boolean aggregates as 0 and 1, so `max` tells if a flag was set in the window.
A string always takes the last value.

With `count`, the tool returns the number of samples per window, for every
type. A window without a sample gives 0 and is not left out. A gap in the
data thus shows, also a gap that is shorter than the window. The field states
the window with the fewest samples as its `min`. One call over a year in
6-hour windows finds the outages of a device.

With `changes`, the tool returns the first sample of the window and every
sample whose value differs from the one before, over at most 31 days. This
gives the times when a flag switched or a mode changed, for example every
start and end of a cycle in one call. A value holds until the next entry.
A gap in the data does not show in this mode. This mode reads every sample,
so the tool first counts the samples in the window. If there are more than
50,000, the call fails before InfluxDB reads them.

Each field has its own time axis: `t[i]` is the time of `values[i]` in
seconds after `start`. Devices write their fields at different moments. A
shared axis would show values side by side that were not measured together.
A client pairs two fields by time, never by position. A number field also
states its highest and lowest value, each with its time.

The limits protect a small computer such as a Raspberry Pi:

- A response holds at most 3000 points. A larger request fails, and the error
  names a resolution or a window that fits. The tool never leaves out points.
- A request reads at most 20 series, which are the distinct combinations of
  tags.
- All queries of one call must finish within 5 seconds together. After that,
  the tool cancels the query. The other limits keep a query far below this
  time.
- An answer from InfluxDB larger than 4 MB stops while it arrives, and the call
  fails.
- One call reads raw data at a time. A second call waits up to 5 seconds, then
  fails with a request to send the calls one after the other.
- A string value is cut after 200 characters.
- A window starts on 1970-01-01 at the earliest.

The access is read-only. The client sends names, not Flux. SOLECTRUS puts
each name into the query as a string literal, and the query uses only read
functions. The fields of a location, like the position of a car, are available
here only when the admin allows locations (see [Locations](#locations)).

## Connecting a client

The server is an OAuth 2.1 authorization server, so most clients need nothing
but the URL. There is no token to copy and no client ID/secret to enter:
registration is dynamic and the client is public (PKCE-protected). On first
connect you are redirected to a SOLECTRUS page asking for your **admin
password**; after that the client holds a short-lived access token (refreshed
automatically).

The only value you ever enter is the MCP URL:

```
https://your-host/mcp
```

The server is provider-agnostic: any AI client works, not just Claude. Remote
clients use an HTTPS callback on their own domain (for example
`https://claude.ai/api/mcp/auth_callback`), native clients a loopback URL
(`http://localhost:<port>/callback`), and a client on your own network its
own address or name (`http://192.168.1.98:8080/callback`,
`http://openwebui.fritz.box/callback`). Any http(s) callback is accepted,
because a self-hosted client on your network rarely has TLS.

Two steps guard this, and neither is the URL. The password page names the
callback host, so you see where access goes before you type your password.
And the code is bound to a PKCE challenge that stays inside the client, so a
code that reaches the wrong host cannot be exchanged for a token.

The host on that page is the one your browser resolves, not the one the
client wrote. A URL can spell its host with a percent escape. It can also
spell it with a letter from another alphabet. Both read as a familiar name,
but they go to a different host. The page decodes the escape. It shows the
other name in its `xn--` form, as the address bar does.

### Ending access

One authorization lasts **90 days**, however often the client refreshes in
between. After that the client asks for the admin password again. There are two
ways to end it sooner, and both drop **every** connected client at once:

- **Change `ADMIN_PASSWORD`.** It is the only credential this flow checks, so
  changing it invalidates every access and refresh token ever issued.
- **Switch AI access off** under Settings → AI access. This rotates the OAuth
  signing secret, so switching it back on does not bring old connections back.

There is no per-client revocation: tokens are stateless and nothing is stored
server-side, which is also why no client list exists to revoke from.

### Where does the client run? (cloud vs. local network)

This distinction decides whether a homelab install works, because the client —
not your browser — is what opens the connection:

- **claude.ai web and the Claude mobile apps** connect from **Anthropic's
  cloud**. They can only reach a **publicly resolvable HTTPS URL**. A
  private LAN address such as `http://192.168.1.42:3000/mcp` is
  invisible to them (wrong network, plain HTTP), so a homelab instance must
  first be exposed to the internet over HTTPS (see below).
- **Claude Desktop** runs **locally on your machine**, inside the
  same network as SOLECTRUS. It reaches a homelab URL directly — no public
  exposure needed, and plain HTTP is fine.
- **ChatGPT** (web _and_ desktop) always connects from **OpenAI's cloud** — even
  the desktop app does not talk to a local server. So, like the claude.ai apps,
  it needs a publicly reachable HTTPS URL; a LAN-only instance is unreachable.

Which path fits you:

- **You already reach SOLECTRUS from outside over HTTPS** (reverse proxy,
  Cloudflare Tunnel, …) — the common setup if you check your PV system while
  away. Then the **claude.ai web app and the mobile apps just work**: add a
  custom connector with that `https://…/mcp` URL. This is the simplest option
  for most users.
- **Your instance is LAN-only** (e.g. `http://192.168.1.42:3000`, reachable only
  at home). Then either expose it over HTTPS first (see below) to use the
  claude.ai apps, or use **Claude Desktop**, which runs on your computer and
  talks to the LAN URL directly.

### claude.ai web and the Claude mobile apps

Add a **custom connector** and paste the URL above. You will be redirected to
SOLECTRUS once to enter your admin password.

This requires a **publicly reachable HTTPS URL**. If your instance only lives in
your homelab,
put a reverse proxy with a valid TLS certificate in front of it (Traefik, Caddy,
nginx + Let's Encrypt) or expose it without opening a port using a
[Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/),
then use that `https://…/mcp` URL.

### Claude Desktop

This bridges the HTTP endpoint via
[`mcp-remote`](https://www.npmjs.com/package/mcp-remote), which performs the
OAuth flow (opening a browser for the password step) automatically:

```json
{
  "mcpServers": {
    "solectrus": {
      "command": "npx",
      "args": ["-y", "mcp-remote", "https://your-host/mcp"]
    }
  }
}
```

**Plain HTTP (homelab):** if you point the client at a plain-HTTP LAN URL,
append `--allow-http`, e.g.:

```json
{
  "mcpServers": {
    "solectrus": {
      "command": "npx",
      "args": [
        "-y",
        "mcp-remote",
        "http://192.168.1.42:3000/mcp",
        "--allow-http"
      ]
    }
  }
}
```

The OAuth callback then uses a local loopback URL
(`http://localhost:<port>/callback`), which the server accepts — so the whole
flow stays inside your network.

### ChatGPT

ChatGPT reaches MCP servers only from OpenAI's cloud (the desktop app included),
so it needs a **publicly reachable HTTPS URL** — there is no local-bridge or
plain-HTTP path like Claude Desktop's.

Custom MCP connectors live behind **Developer mode**, which you enable on the
web (chatgpt.com — not in the desktop app); it is available on the Plus, Pro,
Business, Enterprise and Edu plans:

1. chatgpt.com → **Settings → Apps & Connectors → Advanced settings** → turn on
   **Developer mode**.
2. **Connectors → Create**: give it a name, set the **MCP Server URL** to
   `https://your-host/mcp`, and choose Authentication **OAuth**.
3. Save → you are redirected to SOLECTRUS once to enter your admin password.

On Plus/Pro the connector is read-only, so it cannot use the tools that
[write](#writing).
Once added on the web it also appears in the ChatGPT desktop app.

## Troubleshooting

### Cloudflare blocks ChatGPT ("registration endpoint returned 403")

If SOLECTRUS sits behind Cloudflare — **including via Cloudflare Tunnel** —
Cloudflare's **Bot Fight Mode** can block ChatGPT during connection setup, with
this error:

```
Dynamic client registration failed: registration endpoint returned 403
```

Claude usually passes while ChatGPT does not, so _"Claude works but ChatGPT
doesn't"_ is the typical signature.

The **free** Bot Fight Mode cannot be excepted per path, so either:

- turn **Bot Fight Mode off** (Security → Bots), or
- on Cloudflare **Pro**, use **Super Bot Fight Mode** and add a skip for the
  paths `/mcp`, `/oauth/*` and `/.well-known/oauth*`.
