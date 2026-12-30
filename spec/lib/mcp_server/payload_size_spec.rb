# Measures the serialized size of every MCP tool response against one fixed,
# deterministic scenario.
#
# The MCP server's consumer is a language model, not a chart client, so every
# byte is paid twice: once in the model's context window and once in latency.
# Keeping the measurement inside the suite is what makes a future regression
# fail loudly instead of merely being plausible.
#
# The subject is the serialized output of all tools together, not one class.
describe 'MCP payload size' do # rubocop:disable RSpec/DescribeClass
  # A fixed instant, so bucket grids, timeframes and the seeded values line up
  # identically on every run - byte counts are only comparable if the scenario
  # is.
  def now = Time.zone.local(2024, 6, 15, 12, 0, 0)

  def series_day = Date.new(2024, 6, 14)

  def summary_days = 120

  # The sensors of the get_series benchmarks. All measured (not derived), so
  # the seeded Influx points reach them unchanged.
  def series_sensors
    %w[house_power grid_import_power grid_export_power battery_soc heatpump_power]
  end

  # A cross-section for get_totals: energies, percentages, money, CO2, a
  # temperature and a unitless ratio - one sensor per unit whose precision the
  # response has to commit to.
  def totals_sensors
    %w[
      inverter_power
      house_power
      grid_import_power
      grid_export_power
      autarky
      self_consumption_quote
      grid_quote
      savings
      total_costs
      co2_reduction
      outdoor_temp
      heatpump_cop
    ]
  end

  def ranking_sensors = %w[inverter_power house_power grid_import_power]

  # Upper bound per call, in bytes. Not a measurement but a contract, and it
  # runs in both directions. A change that pushes a response past its ceiling
  # has to be seen and the ceiling raised on purpose. A change that makes a
  # response smaller has to bring its ceiling down with it, or the saving
  # leaks back one field at a time.
  #
  # Set ~15 % above what is measured today, so ordinary noise does not trip
  # them. Why any single number moved is in `git log` for this file, not here:
  # a ceiling explains what it guards, and the trail of what it used to be
  # outgrew the numbers it annotated.
  def ceilings
    {
      # The entry fee: sent once per session, before a single value is read.
      # It is the one ceiling that buys something elsewhere - the axis a curve
      # and a ranking share is described here instead of being repeated in
      # every response, which is what the two data ceilings below cost now.
      # The `query`/`category` filter of list_sensors costs ~700 bytes here,
      # once per session. It saves 13 KB the first time a client resolves one
      # sensor instead of pulling the whole index, so the ceiling gives way to
      # it rather than the other way round.
      #
      # The core sensor names in the instructions cost ~450 bytes on the same
      # terms. Measurement says what they buy: without them a model spends a
      # list_sensors call before it can ask for the PV generation, or invents
      # a name (pv_production, pv_generation) and pays for the rejection and
      # the recovery on top.
      #
      # The base fee raised this ceiling from 31_000, by ~320 bytes in the
      # description of get_prices. The response gained two fields, and the last
      # sentence of that paragraph is what the bytes buy: the fee is already
      # inside the grid costs, so a model that adds it to a get_totals figure
      # counts it twice. There is no cheaper place to say it.
      #
      # The `top` of get_ranking raised it from 31_400, by ~90 bytes.
      #
      # get_car_costs raised it from 31_600, by ~2_100 bytes, ~400 of them for
      # the rules of the comparison with a combustion car. Only an instance
      # with a car pays them (Tools::Base.available?), and the test
      # configuration has one.
      #
      # list_measurements and get_raw_series raised it from 34_000, by ~3_400
      # bytes, ~530 of them for the timeframe grammar. They replace exporting
      # raw data by hand, which no other tool can do. Only an instance whose
      # admin allows raw data pays them.
      #
      # The lists of single entries raised it from 37_500, by ~3_100 bytes:
      # get_charging_sessions, get_car_payments, and the `id` and `origin` in
      # get_prices and get_cash_flows. They give what get_car_costs only adds
      # up, with the `id` that a check or a correction of an entry needs. Only
      # an instance with a car pays for the two tools. get_heatpump_payments
      # adds ~1_200 bytes where the instance has the settings of the heat
      # pump, which the test configuration lacks.
      #
      # set_price raised it from 40_700, by ~2_300 bytes, ~400 of them in the
      # instructions. It is the first tool that writes, so its description says
      # what it changes and what it keeps, and the instructions say how an agent
      # corrects its own entry. Only an instance whose admin allows writing pays
      # them.
      #
      # set_car_payment and set_cash_flow raised it from 43_100, by ~3_800
      # bytes. The rules that all tools that write share (the answers, the
      # `id`, the number of a document, `exists`) stand once in the
      # instructions, not in each tool. set_heatpump_payment adds ~1_800 bytes
      # where the instance has the settings of the heat pump, which the test
      # configuration lacks.
      #
      # set_offsite_session raised it from 46_900, by ~2_500 bytes. A receipt
      # of a charge has more fields than a payment, and the tool says how it
      # completes a proposal.
      #
      # The rules to check an entry against the instance, to ask when
      # something is unclear and to offer no change in place of a deletion
      # raised it from 49_400, by ~600 bytes. Without them, a model recorded
      # whatever it was told, booked an unclear maintenance on the PV system
      # and offered to set an amount to 0 instead of a deletion.
      #
      # Without set_price it fell from 50_000, by ~1_900 bytes. A price
      # changes once or twice a year, and a wrong one changes every cost from
      # its start, so the admin enters it in the form.
      #
      # The tiers of a tariff in get_prices raised it from 48_100, by
      # ~1_000 bytes, with the grid fee and the rates of some months.
      # Without them, a model reads the amount of tier 1 as the price of every
      # kWh, and adds tier 1 of the grid fee to the electricity price, which
      # holds it already.
      #
      # The age of a live price in get_current_values raised it from 49_200,
      # by ~30 bytes. A price holds for its hour, so without the note a model
      # takes a price of 40 minutes for a source that stopped.
      #
      # set_bonus raised it from 49_300, by ~2_300 bytes. A screenshot of a
      # supplier names a month without a year, and a total beside the part of
      # each consumer. The tool says what to record from it.
      #
      # A receipt without a time raised it from 51_600, by ~300 bytes in
      # set_offsite_session. Without the hint, a model took midnight as the
      # start and added a charge that was there already.
      'tool definitions + instructions' => 52_000,
      'get_current_values (all sensors)' => 13_500,
      # The reduction of the grid fee raised it from 18_000: a finance sensor more,
      # with ~150 bytes for its name and description.
      'list_sensors' => 18_200,
      'get_sensor_details (3 sensors)' => 1_000,
      'get_system_info' => 400,
      # The grid fee is a third price, so the seed of each price raised it
      # from 2_500
      'get_prices' => 3_300,
      # Over the running month, so the response carries the note saying the
      # period is not over - the common case for a "how am I doing" question.
      'get_totals (12 sensors, month)' => 1_750,
      # A curve is the largest thing this server returns, so these two are the
      # ceilings worth watching. A point is a bare value: ~6 bytes, against
      # ~50 while every point carried its own ISO timestamp.
      'get_series (1 sensor, day, 1h)' => 500,
      'get_series (5 sensors, day, 1m)' => 11_000,
      # Ranks over "all" with almost nothing summarized, so it is the one call
      # here that carries a `summary_note`. A real instance answers "all" with
      # the running day pending at most, and pays nothing for it.
      # `top` costs ~50 bytes per sensor.
      'get_ranking (3 sensors, all, day)' => 1_300,
      # A dense year of months: no `indices`, no gaps left out, so this is what
      # the shape costs at its most ordinary - the call behind a chart.
      'get_periods (3 sensors, 2024, month)' => 1_300,
      'get_forecast' => 1_350,
      'get_amortization' => 2_100,
      'get_cash_flows' => 800,
      # The running month, with each entry of the response and the comparison
      # with a combustion car (see seed_car).
      'get_car_costs (all cars, month)' => 1_250,
      # The charges of the month with each state (see seed_car), and the two
      # payments of the car
      'get_charging_sessions (month)' => 1_050,
      'get_car_payments' => 420,
    }
  end

  # Values are deliberately irrational-looking: a benchmark seeded with round
  # numbers would hide exactly the float noise this measurement is about.
  def noisy(base, index)
    base * ((Math.sin(index) / 3.0) + 1)
  end

  def measurement_and_field(sensor_name)
    name = sensor_name.to_sym
    [Sensor::Config.measurement(name), Sensor::Config.field(name)]
  end

  # One point per configured raw sensor, timestamped just before `now` so it is
  # inside 15 minutes and get_current_values reports a live value.
  def seed_live_values
    influx_batch do
      Sensor::Config.sensors.reject(&:calculated?).each_with_index do |sensor, index|
        next if sensor.forecast?

        name, field = measurement_and_field(sensor.name)
        next unless name && field

        add_influx_point(name:, fields: { field => live_value(sensor, index) }, time: now - 30.seconds)
      end
    end
  end

  def live_value(sensor, index)
    case sensor.unit
    when :percent then noisy(60, index).clamp(0, 100)
    when :celsius then noisy(12, index)
    when :boolean then index.even?
    when :string then 'ok'
    else noisy(800, index)
    end
  end

  # A full day of 1-minute samples for the series sensors, so a fine-grained
  # request measures the cost of values rather than the cost of nulls.
  def seed_series_day
    influx_batch do
      series_sensors.each_with_index do |sensor_name, sensor_index|
        name, field = measurement_and_field(sensor_name)

        1440.times do |minute|
          add_influx_point(
            name:,
            fields: {
              field => noisy((sensor_index * 100) + 700, minute),
            },
            time: series_day.beginning_of_day + minute.minutes,
          )
        end
      end
    end
  end

  # The horizon get_forecast scans, in days. Seeding the whole of it - rather
  # than the few days a fixture would casually cover - is what makes the
  # measurement the tool's own upper bound instead of the fixture's.
  def forecast_horizon_days = 10

  # 15-minute forecast samples across the full horizon. 96 per day, so every
  # day clears the >= 2 samples over >= 8 h that Day#valid? demands and none
  # is dropped as a partial day.
  def seed_forecast
    influx_batch do
      (0..((forecast_horizon_days + 1) * 96)).each do |step|
        time = now.beginning_of_day + (step * 15).minutes

        add_forecast_point(:inverter_power_forecast, generation_value(time, step), time)
        add_forecast_point(:outdoor_temp_forecast, noisy(14, step), time)
      end
    end
  end

  def add_forecast_point(sensor_name, value, time)
    name, field = measurement_and_field(sensor_name)
    add_influx_point(name:, fields: { field => value }, time:)
  end

  # A diurnal bell, zero outside daylight. Not cosmetic: Sensor::Forecast::Day
  # counts a day as complete only when its first sample is near zero, so a flat
  # round-the-clock curve - 2.5 kW at 3 a.m. - yields no generation days at
  # all, and the ceiling ends up measuring the temperature section alone.
  def generation_value(time, step)
    daylight = Math.sin((time.hour + (time.min / 60.0) - 5) / 16.0 * Math::PI)
    return 0.0 if daylight <= 0

    noisy(daylight * 2500, step)
  end

  # get_prices caps its history at `limit` (10 by default), so seeding MORE
  # than the cap is what pins the measurement to the tool's own bound: the
  # response then measures the largest a default call can ever be, and stays
  # there no matter how much history an instance accumulates.
  def seed_prices
    Price.names.each_key do |price_name|
      12.times do |index|
        Price.create!(
          name: price_name,
          starts_at: Date.new(2021, 7, 1) + (index * 3).months,
          amount_per_kwh: noisy(price_name == 'electricity' ? 0.30 : 0.08, index).round(5),
          note: "Tariff adjustment #{index + 1}",
        )
      end
    end
  end

  # Daily summaries backing get_totals (month) and get_ranking (all).
  def seed_summaries
    summary_days.times do |offset|
      create_summary(date: series_day - offset, values: summary_values(offset))
    end
  end

  def summary_values(index)
    [
      [:inverter_power, :sum, noisy(28_000, index)],
      [:inverter_power, :max, noisy(7_000, index)],
      [:house_power, :sum, noisy(11_000, index)],
      [:grid_import_power, :sum, noisy(6_000, index)],
      [:grid_export_power, :sum, noisy(9_000, index)],
      [:heatpump_power, :sum, noisy(4_000, index)],
      [:heatpump_heating_power, :sum, noisy(12_000, index)],
      [:wallbox_power, :sum, noisy(3_000, index)],
      [:battery_charging_power, :sum, noisy(5_000, index)],
      [:battery_discharging_power, :sum, noisy(4_500, index)],
      [:battery_soc, :avg, noisy(55, index).clamp(0, 100)],
      [:outdoor_temp, :avg, noisy(9, index)],
    ]
  end

  def seed_cash_flows
    CashFlow.create!(date: Date.new(2020, 11, 27), amount: -24_500, category: 'investment', note: 'PV system')
    CashFlow.create!(date: Date.new(2021, 3, 1), amount: 2_000, category: 'subsidy', note: 'Grant')
    CashFlow.create!(date: Date.new(2022, 5, 1), amount: -180.55, category: 'operating_cost', note: 'Insurance')
    CashFlow.create!(date: Date.new(2023, 9, 1), amount: 420.75, category: 'compensation', note: 'Feed-in')
  end

  # A car with each entry get_car_costs can carry: a split wallbox session,
  # an offsite one, one of no car, and one of a guest without a price. A car
  # session without a price would leave its window without a cost rate and
  # the comparison without a distance. The comparison has two payments.
  # The report reads whole years around the month, so the past days of that
  # reach get a summary, an empty one where seed_summaries has none.
  def seed_car
    car = Car.create!(id: 1, name: 'Benchmark', fuel_type: 'petrol', fuel_consumption: 7.4, combustion_tax: 212)
    car.payments.create!(category: :insurance, date: Date.new(2024, 3, 1), amount: 480.5)
    car.payments.create!(category: :ghg_quota, date: Date.new(2024, 4, 15), amount: 85)
    seed_fuel_prices
    past = Car::Report.reach(Timeframe.new('month')).select { it < now.to_date } - Summary.pluck(:date)
    Summary.insert_all!(past.map { { date: it, created_at: now, updated_at: now } })
    (1..10).each { |day| SummaryValue.create!(date: Date.new(2024, 6, day), field: 'car_odometer_1', aggregation: 'sum', value: noisy(40, day)) }

    car_session(2, kwh: 11.37, kwh_grid: 3.21, cost: 1.73, cost_grid: 1.12, car_id: 1)
    car_session(3, kind: :offsite, origin: :user, kwh: 23.6, cost: 11.87, car_id: 1)
    car_session(4, kwh: 6.41, kwh_grid: 1.03, guest: true)
    car_session(5, kwh: 4.18, kwh_grid: 0.77)
    car_session(6, kwh: 7.92, kwh_grid: 2.4, cost: 1.31, cost_grid: 0.84, car_id: 1)
  end

  def seed_fuel_prices
    prices = instance_double(Car::FuelPrices, any?: true)
    allow(Car::FuelPrices).to receive(:new).and_return(prices)
    allow(prices).to receive(:at) { |date| (date.day / 100.0) + 1.7 }
  end

  def car_session(day, kind: :wallbox, origin: :detection, **attributes)
    started_at = Time.zone.local(2024, 6, day, 12)
    ChargingSession.create!(kind:, origin:, started_at:, ended_at: started_at + 2.hours, **attributes)
  end

  def payload(tool, **args)
    response = tool.call(server_context: nil, **args)
    if response.error?
      raise ArgumentError, "#{tool.tool_name} failed: #{response.content.first[:text]}"
    end

    response.content.first[:text]
  end

  # Every tool's name, description, input schema and annotations, as the client
  # receives them in `tools/list`. Not a response but the entry fee: it is sent
  # before a single measurement is read, so it belongs in the same benchmark.
  def tool_definitions
    # The largest list, with the raw data tools and the tools that write,
    # which the admin can allow
    Setting.mcp_raw_data = true
    Setting.mcp_write = true
    server = McpServer::Server.build
    definitions = server.tools.values.map { it.to_h.to_json }

    (definitions + [server.instructions.to_s]).join
  end

  # The benchmark set: the calls a model realistically makes in one session.
  def benchmarks
    {
      'tool definitions + instructions' => -> { tool_definitions },
      'get_current_values (all sensors)' => -> { payload(McpServer::Tools::CurrentValues) },
      'list_sensors' => -> { payload(McpServer::Tools::ListSensors) },
      'get_sensor_details (3 sensors)' => lambda {
        payload(McpServer::Tools::SensorDetails, sensors: %w[house_power savings battery_soc])
      },
      'get_system_info' => -> { payload(McpServer::Tools::SystemInfo) },
      'get_prices' => -> { payload(McpServer::Tools::Prices) },
      'get_totals (12 sensors, month)' => lambda {
        payload(McpServer::Tools::Totals, timeframe: 'month', sensors: totals_sensors)
      },
      'get_series (1 sensor, day, 1h)' => lambda {
        payload(
          McpServer::Tools::Series,
          sensors: [series_sensors.first],
          timeframe: series_day.to_s,
          resolution: '1h',
        )
      },
      'get_series (5 sensors, day, 1m)' => lambda {
        payload(McpServer::Tools::Series, sensors: series_sensors, timeframe: series_day.to_s, resolution: '1m')
      },
      'get_forecast' => -> { payload(McpServer::Tools::Forecast) },
      'get_amortization' => -> { payload(McpServer::Tools::Amortization) },
      'get_cash_flows' => -> { payload(McpServer::Tools::CashFlows) },
    }.merge(summary_benchmarks, car_benchmark)
  end

  def car_benchmark
    {
      'get_car_costs (all cars, month)' => -> { payload(McpServer::Tools::CarCosts, timeframe: 'month') },
      'get_charging_sessions (month)' => -> { payload(McpServer::Tools::ChargingSessions, from: '2024-06-01') },
      'get_car_payments' => -> { payload(McpServer::Tools::CarPayments) },
    }
  end

  # The two tools that read the PostgreSQL summaries, over the same sensors:
  # they answer the same periods and differ only in how many come back and in
  # what order, so measuring them side by side is what shows the shape's cost.
  def summary_benchmarks
    {
      'get_ranking (3 sensors, all, day)' => lambda {
        payload(McpServer::Tools::Ranking, sensors: ranking_sensors, timeframe: 'all')
      },
      'get_periods (3 sensors, 2024, month)' => lambda {
        payload(
          McpServer::Tools::Periods,
          sensors: ranking_sensors,
          timeframe: '2024',
          period: 'month',
        )
      },
    }
  end

  before do
    travel_to now
    Summary.delete_all
    Price.delete_all
    seed_summaries
    seed_cash_flows
    seed_prices
    seed_live_values
    seed_series_day
    seed_forecast
    seed_car
  end

  it 'keeps every benchmark call within its size ceiling' do
    oversized =
      benchmarks.filter_map do |label, call|
        bytes = call.call.bytesize
        ceiling = ceilings[label]

        "#{label}: #{bytes} bytes, ceiling #{ceiling}" if bytes > ceiling
      end

    expect(oversized).to be_empty, -> { "Over the size ceiling:\n#{oversized.join("\n")}" }
  end

  # A ceiling only guards what the scenario actually reaches. get_prices and
  # get_forecast grow with the data behind them, and both were once seeded so
  # thinly that their ceilings sat below what a real instance already returns -
  # a guard that could not have caught anything. So the scenario has to be
  # pinned at each tool's own bound, not merely at "some data present".
  it 'drives the size-dependent responses to their upper bound' do
    prices = JSON.parse(payload(McpServer::Tools::Prices), symbolize_names: true)
    forecast = JSON.parse(payload(McpServer::Tools::Forecast), symbolize_names: true)

    # The history is capped by `limit`, so saturating it is the largest a
    # default call can be, however long an instance keeps changing tariffs.
    expect(prices[:prices].map { _1[:history].size }).to all(eq(prices[:limit]))

    # Generation counts the days AFTER today, temperature includes today.
    expect(forecast[:generation][:days].size).to eq(forecast_horizon_days)
    expect(forecast[:temperature][:days].size).to eq(forecast_horizon_days + 1)
  end
end
