# LLM tests for the MCP server

The specs in `spec/lib/mcp_server/` make sure that the server returns correct
JSON. These tests answer a different question: does a model find the short and
correct way with the tool descriptions that we ship?

One test sends a real question to a real model, gives it our MCP tools, and
records three things:

- The trajectory: which tools the model called, in which order, with which
  arguments.
- The cost: how large the context was, and how many tool calls the answer took.
- The answer: does it carry the correct number, and does it read the
  conventions correctly?

The tests run local and manual. `bin/ci` never starts them.

## Requirements

- The `claude` CLI, with a Claude subscription. The tests go through
  `claude --print`, so they are not billed per token.
- A running InfluxDB. Start it with `bin/influxdb-restart.sh`.
- PostgreSQL. The tests create the database `solectrus_llm_test` on the first run
  and load the current schema into it. The suite of specs is not touched.

The files live under `spec/` because the Docker image excludes that directory.
They are not RSpec files, and `bin/rspec` does not collect them.

## How to run

```sh
bin/llm-test                             # all cases, haiku, 3 runs each, 4 in parallel
bin/llm-test --only totals --verbose     # one case, with every tool call and answer
bin/llm-test --models haiku,sonnet       # a second model
bin/llm-test --runs 5 --jobs 8           # more runs, more of them at a time
bin/llm-test --no-judge                  # mechanical checks alone, no LLM judge
bin/llm-test --judge-model sonnet        # a stronger grader when a verdict looks wrong
bin/llm-test --ablate TIMEFRAME_FORMS    # run without that text, to see what it buys
bin/llm-test --save spec/llm_test/baselines/before.json
bin/llm-test --baseline spec/llm_test/baselines/before.json
```

Haiku alone is the default. It is the cheapest model and the strictest reader
of a description: what confuses Haiku usually confuses the others too. Add
sonnet when a change looks good and you want the second opinion.

Each line reports the number of tool calls, the largest context the model read,
the cost of that run and its duration. The cost is what the `claude` CLI itself
reports for that run, and it covers the judge as well - the judge grades on
Haiku too, so it never costs more than the run it grades. Every run writes a result file to
`spec/llm_test/results/`, with the tool calls, the arguments and the answer of
each single run.

A model name like `haiku` is an alias. The `claude` CLI moves it to the next
version of the model. The report therefore names the version that ran behind
each alias and behind the judge, for example `claude-haiku-5-5`. The result file
keeps these versions too.

## A red case is a finding

Every case has to pass in every run. A case states a rule the server enforces,
and a rule that holds four times out of five is not enforced - so the suite
measures what a description can decide (which tool, which arguments, which
unit) and leaves out what it can only make more likely. A case that turns red
now and then is not a flaky test; it is a description that does not carry.

The checks are strict on purpose. When a case fails, read the tool calls before
you change the case: "called `list_sensors` although the sensor was named in
the question" and "invented the sensor name `pv_production`" are results about
our descriptions, not broken tests. Change a case only when it measures the
fixture instead of the server.

## Why several runs

A model is not deterministic. One run tells you nothing. Three to five runs per
case and model give a pass rate, and the pass rate is what you compare. The
runs go through a pool of threads (`--jobs`, 4 by default), so more runs cost
time in proportion to the pool, not to their number.

## The baseline is the point

A single report says "8 of 10 runs passed". A comparison says what a change to
a description did:

```sh
bin/llm-test --runs 10 --save spec/llm_test/baselines/before.json
# change a tool description
bin/llm-test --baseline spec/llm_test/baselines/before.json
```

`--save` writes the baseline in addition to the result file. The baseline holds
the summary of each case and model, but not the single runs. A diff reads only
the summary, and the repository keeps each baseline. The tool calls and the
answers stay in the result file under `spec/llm_test/results/`.

The diff shows the pass rate, the average number of tool calls and the context
size, for each case and model, before and after. If the baseline ran other model
versions, the diff says so first. Such a diff measures the model, not the
server.

A lower pass rate alone is not a finding. The same code passes a case 2 of 3
times on one day and 3 of 3 times on the next. A full run with 3 runs per case
usually has 1 to 4 such failures, each time in other cases.

The comparison therefore does two things. First, each case with a lower pass
rate than the baseline runs again, until it has 10 runs. `--confirm N` sets this
number, and `--confirm 0` turns the extra runs off. Second, a one-sided Fisher
exact test compares the two pass rates. The test gives the probability that
chance alone causes a drop of this size.

A `!` marks a drop that chance explains in fewer than 1 of 20 cases
(p < 0.05). A `?` marks a drop that chance can explain. A `?` does not tell you
that the case is intact. It tells you that the runs are too few to show a
change.

Record the baseline with 10 runs per case. Against a baseline with 3 runs, only
a drop to about 2 of 10 is beyond chance. Against 10 of 10, a drop to 6 of 10 is
beyond chance, and a drop to 7 of 10 is not. If the baseline has fewer than 10
runs per case, the diff says so.

## Ablation: does a sentence still earn its bytes?

The suite guards a description in one direction. A case turns red when a rule
stops being carried, and `spec/lib/mcp_server/payload_size_spec.rb` turns red
when the payload grows. Nothing asks the other question: is this sentence still
worth what every session pays for it? So prose can only accumulate.

`--ablate` asks it. The named text is removed from `initialize` and
`tools/list` as they cross the bridge, so the model works with a server that
never said it. The server itself is not touched.

```sh
bin/llm-test --runs 8 --only 'totals|p30d' --ablate TIMEFRAME_FORMS
```

It takes a constant of `McpServer::Facts`, or any literal text. Type a sentence
as one line however the source wraps it - the words are matched with anything
whitespace-like between them, so a re-wrapped description does not break an
ablation. Before the run it reports what it removes and where, and it refuses
an ablation that matches nothing - a run that removed no byte proves nothing,
but reads exactly like one that proved the text worthless.

Everything still green means the text is a candidate for deletion. Read that
carefully:

- **Enough runs.** A rule that holds in 4 of 5 runs looks intact in three. Use
  `--runs 8` or more, and `--only` to keep it cheap.
- **The right cases.** An ablation only measures what a case can reach. Removing
  a fact no case depends on is always green and says nothing.
- **Green can mean redundant, not worthless.** `WATT_SUM_IS_ENERGY` ablated from
  the instructions stayed green, because get_totals says the same thing in its
  own description and every entry carries `unit: watt_hour`. The finding is that
  the fact is stated three times, not that it does not matter.
- **Red can mean a different route, not a wrong answer.** Read the failures
  before you conclude anything. Ablating the sentence that defines
  net_investment turned `amortization_net_investment` red in 5 of 8 runs - and
  every one of those answers carried the right number, reached through
  get_cash_flows instead. What the sentence buys is the route, which this
  fixture is too small to show the cost of.

Two ablations so far, and both ended with the text staying: `TIMEFRAME_FORMS`
(49 of 64 runs, so it earns its four repetitions) and the net_investment
sentence. The value is not the deletion. It is knowing which sentence is load
bearing.

A result file of an ablated run carries the `ablated` key, so it cannot quietly
become the baseline for a server that ships the sentence.

## How a case works

A case is one entry in `spec/llm_test/cases/*.yml`. There are six files:
`core.yml` holds the questions a user asks most, `conventions.yml` one case per
rule in `McpServer::Facts`, `money.yml` the tariffs, the cash flow register and
the amortization, `cars.yml` the cost of the electric car, `raw.yml` the raw
InfluxDB data, and `writing.yml` the tools that write. `--only` matches a case
id as a regular expression, so a subset runs with
`--only 'totals|current|resolve'`.

One case looks like this:

```yaml
- id: totals_yesterday_direct
  prompt: Wie viel Strom hat meine PV-Anlage gestern erzeugt?
  expect_tools: [get_totals]
  forbid_tools: [list_sensors]
  max_tool_calls: 2
  expect_args:
    get_totals:
      sensors: [inverter_power]
  expect_facts: [pv_yesterday_kwh]
  judge: Names the generated energy in kWh or Wh.
```

The keys:

| Key                     | Meaning                                                             |
| ----------------------- | ------------------------------------------------------------------- |
| `prompt`                | The question, in the language a user asks it in.                    |
| `expect_tools`          | Each of these tools must be called at least once.                   |
| `forbid_tools`          | None of these may be called.                                        |
| `max_tool_calls`        | Upper limit for the number of calls.                                |
| `expect_args`           | Arguments the first call of a tool must carry.                      |
| `expect_facts`          | Numbers from `Dataset.facts` that the answer must name.             |
| `answer_must_match`     | Regular expressions the answer must match.                          |
| `answer_must_not_match` | Regular expressions the answer must not match.                      |
| `allow_tool_errors`     | Permits a rejected tool call, which is a failure by default.        |
| `writes`                | The run can change the fixture, so it runs alone (see below).       |
| `expect_records`        | Records the database must hold after the run (see below).           |
| `judge`                 | One criterion for the LLM judge. It runs only if all checks passed. |
| `note`                  | Why this case exists. It is documentation, not a check.             |

A case never repeats a number. It names a fact, and `Dataset.facts` computes
the value from the same curves that the fixture was built from.

## A case that writes

The fixture allows the tools that write, and every case sees them. A case with
`writes: true` runs alone: the other runs wait until it is done, so none of
them reads the database while it changes. After the run, the harness puts
back the prices, the cash flows, the payments of the car and the charging
sessions, also after a failed run. Each run of such a case therefore starts
from the same fixture.

A case that writes checks the database with `expect_records`, before the
fixture comes back:

```yaml
expect_records:
  - model: CashFlow
    find: { reference: R-2026-117 }
    attributes:
      { date: '2026-02-12', category: repair, amount: -840, origin: mcp }
```

`find` is a `where` of the model. The records it finds must be `count` many,
one if the entry leaves it out, and the first one must have the `attributes`.
A number may differ by half a cent. A time is a local time of the instance,
like `'2026-09-14 10:55'`. `count: 0` states that the run added nothing.

A question that must not write is a case that writes too, so a model that
writes anyway changes no other run.

## The fixture

`spec/llm_test/harness/dataset.rb` builds a deterministic installation:

- The clock stands at the real time, frozen when the run starts. Therefore
  yesterday is a full day and the running month is not over. It has to be the
  real time for two reasons: Claude Code tells the model what day it is, and
  InfluxDB answers "what is the current value" from its own wall clock. A
  fixture in the past made the model ask for a timeframe wide of the data, and
  a fixture in the future put the live readings where no query finds them.
- Summaries in PostgreSQL, from the start of the month before last.
- Measurements in InfluxDB, one per minute, for yesterday and today.
- One consumer carries an operator name ("Waschmaschine" for
  `custom_power_01`), because only `list_sensors` can resolve such a name.
- An electricity tariff with a history and a rise scheduled two months out, and
  a feed-in price that never moved. The scheduled one is what a client must not
  quote as the current price.
- A cash flow register: two investments that can be told apart by name, a
  subsidy, the yearly insurance, one repair, and the savings of the years
  before SOLECTRUS measured anything. Every entry sits outside the measured
  range, so a manual saving and a measured one cannot count the same day twice.
- One car that drives and charges the same on each day of last month. Its
  report reads the summaries of whole years, so the days before the measured
  range get empty summaries. Without them, get_car_costs stops: it builds at
  most a month of missing days. A combustion car with a fixed petrol price
  gives the comparison. Three proposals of offsite charges wait for a receipt,
  two of them on one day. One receipt of the same month is entered already.
- A pool pump in the same bucket that no sensor reads, yesterday and today.
  It has a field of each type: the water temperature (float), whether the pump
  runs (boolean), its speed (integer) and its mode (string). The temperature
  arrives every five minutes, the pump every minute 30 seconds later. So no
  two of its fields share a timestamp, and an answer that pairs them by
  position is wrong.

One generator feeds both stores, so InfluxDB and the summaries always agree.

What the fixture cannot show: it measures two months while its cash flows reach
back to the installation in 2020, so get_amortization takes its operating start
from the first summary (`MeasuredRange#installation_date`) while `yearly_series`
is labelled from the investment. On a real instance the two are the same day.
A case on the anniversary reading would measure that gap, not the description.

## How the model reaches the server

Claude Code speaks stdio to an MCP server, and stdio means one process per run.
A Rails boot per run is too slow, so the Rails side stays in the harness
process: it opens a UNIX socket, and `spec/llm_test/shim.rb` pipes the traffic of one
run to that socket. What crosses the socket is what `McpController` hands to
the transport. The model therefore reads the tool list and the descriptions
that we ship, byte for byte, without an HTTP server or an OAuth token.

Every run starts with `--tools ""`, so Claude Code brings no tool of its own.
The model has our MCP tools and nothing else.

Claude Code tells the model the path of its working directory. Every run
therefore starts in `/tmp/solectrus-llm-test`, so the name of a worktree cannot
change a result.

One Ruby process answers all the parallel runs, so a tool call waits for the
others. The MCP timeouts of the CLI assume a server per client, and the harness
does not raise them. A busy bridge therefore shows up as a rejected
`list_sensors` - or as a run that starts with no tools at all, because the
handshake timed out. A rejected call carries the reason, which tells the two
apart. If such a failure appears, lower `--jobs` before you read it as a
finding about a description.
