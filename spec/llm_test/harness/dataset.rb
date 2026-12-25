module LlmTest
  # The fixture instance the tests run against.
  #
  # Everything here is deterministic: the same clock, the same curves, the same
  # summaries on every run. That is what makes an answer checkable at all - the
  # expected numbers are not typed into the cases, they are computed here from
  # the very curves the fixture was built from (see FACTS).
  #
  # One generator feeds both stores, so InfluxDB and the PostgreSQL summaries
  # can never disagree: get_series (InfluxDB) and get_totals (summaries) answer
  # the same day with the same energy.
  module Dataset # rubocop:disable Metrics/ModuleLength
    module_function

    # The clock every test runs under: the real time, frozen at the start of
    # the run. The running day is therefore partly measured and yesterday is a
    # full day.
    #
    # It has to be the REAL time, for two reasons. Claude Code tells the model
    # what day it is and we cannot stop it, so a fixture in the past makes the
    # model ask for a timeframe wide of the data. And InfluxDB answers "what is
    # the current value" from its own wall clock, so a measurement written for
    # a later hour lies in its future and no live reading finds it.
    def now = @now ||= Time.zone.now.change(sec: 0) # rubocop:disable ThreadSafety/ClassInstanceVariable

    def today = now.to_date
    def yesterday = today - 1

    # The first day with a summary: the start of the month before last. That
    # gives one completed month to rank days in, and the running month to
    # compare it against.
    def first_day = (today << 2).beginning_of_month

    def last_month = (today << 1).beginning_of_month

    # One measurement per minute, which is the resolution get_series works at:
    # coarser fixture data would leave the intraday curve full of gaps that no
    # real installation has.
    STEP = 1.minute
    POINTS_PER_DAY = 24 * 60
    public_constant :STEP, :POINTS_PER_DAY

    # The sensors the fixture carries data for. Everything else this instance
    # has configured stays empty on purpose - a test must also see what a
    # sensor without data looks like.
    SUMMARY_SENSORS = %i[
      inverter_power
      house_power
      heatpump_power
      custom_power_01
      grid_import_power
      grid_export_power
    ].freeze
    public_constant :SUMMARY_SENSORS

    # The operator named this consumer themselves, so the user says
    # "Waschmaschine" and never "custom_power_01". Resolving that is what
    # list_sensors' `query` filter exists for.
    SENSOR_NAMES = { custom_power_01: 'Waschmaschine' }.freeze
    public_constant :SENSOR_NAMES

    # Where a fixture sensor is written in InfluxDB. inverter_power is not
    # measured in this configuration - it is the sum of the two single
    # inverters, so the curve is split between them.
    def influx_targets
      {
        inverter_power_1: [Sensor::Config.measurement(:inverter_power_1), Sensor::Config.field(:inverter_power_1)],
        inverter_power_2: [Sensor::Config.measurement(:inverter_power_2), Sensor::Config.field(:inverter_power_2)],
        house_power: [Sensor::Config.measurement(:house_power), Sensor::Config.field(:house_power)],
        heatpump_power: [Sensor::Config.measurement(:heatpump_power), Sensor::Config.field(:heatpump_power)],
        custom_power_01: [Sensor::Config.measurement(:custom_power_01), Sensor::Config.field(:custom_power_01)],
        grid_import_power: [Sensor::Config.measurement(:grid_import_power), Sensor::Config.field(:grid_import_power)],
        grid_export_power: [Sensor::Config.measurement(:grid_export_power), Sensor::Config.field(:grid_export_power)],
      }
    end

    ### The generator ###########################################################

    # How sunny a day is, from 0.15 to 0.95. A fixed function of the day of the
    # year, so it is stable across runs but varied enough that no two days in a
    # month share a rank.
    def weather(date)
      (Math.sin(date.yday * 1.7) * 0.4) + 0.55
    end

    # Power in watts of one sensor at point `i` of `date`.
    def power(sensor, date, index)
      hour = index * 24.0 / POINTS_PER_DAY

      case sensor
      when :inverter_power then pv_power(date, hour)
      when :house_power then house_power(hour)
      when :heatpump_power then heatpump_power(date, hour)
      when :custom_power_01 then washer_power(hour)
      when :grid_import_power then [demand(date, hour) - pv_power(date, hour), 0].max
      when :grid_export_power then [pv_power(date, hour) - demand(date, hour), 0].max
      else raise ArgumentError, "no curve for #{sensor}"
      end
    end

    # A bell over the daylight hours, scaled by the day's weather.
    def pv_power(date, hour)
      return 0.0 if hour < 5 || hour > 21

      shape = Math.sin((hour - 5) * Math::PI / 16)**1.6
      (weather(date) * 9000 * shape).round(1)
    end

    def house_power(hour)
      base = 350.0
      base += 800 if hour >= 7 && hour < 9
      base += 1200 if hour >= 18 && hour < 21
      base
    end

    # Heating in the cold half of the year, hot water alone in the warm one.
    def heatpump_power(date, hour)
      return 0.0 if hour < 11 || hour >= 15

      date.month.between?(4, 9) ? 400.0 : 1800.0
    end

    # Runs once a day, mid-morning. Every day, so a question about yesterday
    # always has an answer.
    def washer_power(hour)
      hour >= 10 && hour < 11.5 ? 1500.0 : 0.0
    end

    def demand(date, hour)
      house_power(hour) + heatpump_power(date, hour)
    end

    def curve(sensor, date)
      (0...POINTS_PER_DAY).map { |i| power(sensor, date, i) }
    end

    # Energy of a full day in Wh. The curve is a power sampled at even steps,
    # so its mean times 24 hours is the energy - which is exactly what the
    # summaries store for a watt sensor.
    def energy_wh(sensor, date)
      (curve(sensor, date).sum / POINTS_PER_DAY * 24).round(1)
    end

    ### Seeding #################################################################

    def seed!
      Setting.sensor_names = SENSOR_NAMES.stringify_keys
      # The pool cases (cases/raw.yml) need the raw data tools, and the cases
      # of cases/writing.yml the tools that write. Every case sees them, like
      # an admin who allows both, so a question also shows that a model does
      # not write when it is not asked to.
      Setting.mcp_raw_data = true
      Setting.mcp_write = true
      seed_summaries!
      seed_influx!
      seed_prices!
      seed_cash_flows!
      seed_car!
    end

    # Puts back what a tool that writes can change, after a case of
    # cases/writing.yml (see Runner). A new price also gives the wallbox
    # sessions of its days a new cost (see ChargingSession.reprice), so the
    # sessions come back too.
    def reset_writes!
      seed_prices!
      seed_cash_flows!
      Car::Payment.delete_all
      Bonus.delete_all
      Car.find(1).payments.create!(category: :insurance, date: last_month, amount: INSURANCE)
      seed_sessions!
    end

    # When this installation went live. The money half of the fixture hangs off
    # it rather than off `today`, because that is what get_amortization counts
    # from - and what makes a yearly_series entry an anniversary rather than a
    # calendar year.
    def installation_date = Rails.configuration.x.installation_date

    ### Money ###################################################################

    # The electricity tariff has three entries and the feed-in one, so a single
    # response shows both shapes: a price with a history and a scheduled change
    # ahead of it, and a price that never moved.
    #
    # The scheduled one is the point. It is the value a client must NOT quote
    # as the current tariff, and nothing but a date tells the two apart.
    def prices
      {
        electricity: [
          [installation_date, 0.25],
          [Date.new(today.year - 2, 1, 1), 0.35],
          [(today >> 2).beginning_of_month, 0.45],
        ],
        feed_in: [[installation_date, 0.0832]],
      }
    end

    def seed_prices!
      Price.delete_all

      Price.insert_all!(
        prices.flat_map do |name, entries|
          entries.map do |starts_at, value|
            { name:, starts_at:, value:, created_at: now, updated_at: now }
          end
        end,
      )
    end

    # The cash flow register: two investments that can be told apart by name,
    # a subsidy that lowers the base without being a payback, the small
    # recurring costs, and the manual savings of the years before SOLECTRUS
    # measured anything.
    #
    # Every entry sits OUTSIDE the measured range (which begins with the first
    # summary, two months ago), so the manual savings and the measured ones
    # cannot count the same day twice.
    def cash_flows
      [
        [installation_date, :investment, -14_000, 'Photovoltaik-Anlage'],
        [installation_date, :investment, -6_000, 'Batteriespeicher'],
        [installation_date + 4.months, :subsidy, 3_000, 'Förderung'],
        [installation_date + 30.months, :repair, -450, 'Reparatur am Wechselrichter'],
        *insurance_entries,
        *manual_savings_entries,
      ]
    end

    # One premium per full year since the installation.
    def insurance_entries
      ((installation_date.year + 1)..(today.year - 1)).map do |year|
        [Date.new(year, 3, 1), :operating_cost, -120, "Versicherung #{year}"]
      end
    end

    # What the system saved before SOLECTRUS was installed, one entry per year.
    # Dated at the end of the year, so none of them reaches into the measured
    # range.
    def manual_savings_entries
      ((installation_date.year + 1)..(today.year - 1)).map do |year|
        [Date.new(year, 12, 31), :manual_savings, 2_200, "Ersparnis #{year} (vor SOLECTRUS)"]
      end
    end

    def seed_cash_flows!
      CashFlow.delete_all

      CashFlow.insert_all!(
        cash_flows.map do |date, category, amount, note|
          { date:, category:, amount:, note:, created_at: now, updated_at: now }
        end,
      )
    end

    ### Car #####################################################################

    # Car 1 of the test configuration (INFLUX_SENSOR_CAR_BATTERY_SOC). It drives
    # and charges the same each day of last month, so the rate of each window
    # is the rate of a day, and the facts need no window arithmetic.
    CAR_NAME = 'Stromer'.freeze
    CAR_DAY = { km: 50.0, kwh: 8.0, kwh_grid: 3.0, cost: 1.466, cost_grid: 1.05 }.freeze
    public_constant :CAR_NAME, :CAR_DAY

    # The combustion car of the comparison: a petrol price that never moves,
    # its consumption and its yearly tax. The insurance counts for both cars,
    # so it changes no saving, but it gives the car a payment.
    COMBUSTION = { fuel_type: 'petrol', fuel_consumption: 7.0, combustion_tax: 180 }.freeze
    PETROL_PRICE = 1.8
    INSURANCE = 365
    public_constant :COMBUSTION, :PETROL_PRICE, :INSURANCE

    def car_days = (last_month..last_month.end_of_month).to_a

    def seed_car!
      ChargingSession.delete_all
      Car.where.not(id: 1).delete_all
      Car::Payment.delete_all
      car = Car.find_or_create_by!(id: 1)
      car.update!(name: CAR_NAME, active_from: installation_date, **COMBUSTION)
      car.payments.create!(category: :insurance, date: last_month, amount: INSURANCE)

      seed_car_summaries!
      seed_sessions!
      seed_fuel_prices!
    end

    # A wallbox session of the car on each day of last month, and an offsite
    # charge that an AI agent entered in an earlier conversation. That one
    # lies two months back, so no figure of last month counts it, and the
    # cases of cases/writing.yml correct it by its id. The proposals wait
    # for a receipt, and one receipt of the same month is entered already.
    def seed_sessions!
      ChargingSession.delete_all
      ChargingSession.insert_all!(car_days.map { car_session(_1) })
      ChargingSession.insert_all!([own_charge])
      ChargingSession.insert_all!(PROPOSALS.map { proposal(**_1) })
      ChargingSession.insert_all!([entered_receipt])
    end

    OWN_CHARGE = { provider: 'Ladepark Süd', kwh: 19.5, cost: 9.36 }.freeze
    public_constant :OWN_CHARGE

    def own_charge
      started_at = ((today << 2).beginning_of_month + 20).in_time_zone.change(hour: 17, min: 40)

      { kind: 'offsite', origin: 'mcp', assigned_manually: true, car_id: 1, started_at:, ended_at: started_at + 50.minutes, **OWN_CHARGE, created_at: now, updated_at: now }
    end

    # The days are fixed, because the receipts in cases/writing.yml name them.
    # Two proposals of one day, and one that is alone on its day.
    PROPOSALS = [
      { from: '2026-08-19 09:35', to: '2026-08-19 10:40', soc_from: 30, soc_to: 70 },
      { from: '2026-08-19 18:05', to: '2026-08-19 19:10', soc_from: 45, soc_to: 80 },
      { from: '2026-08-26 16:20', to: '2026-08-26 17:15', soc_from: 25, soc_to: 60 },
    ].freeze
    public_constant :PROPOSALS

    # A charge that the build found and nobody confirmed
    def proposal(from:, to:, **soc)
      { kind: 'offsite', origin: 'detection', assigned_manually: false, car_id: 1, started_at: Time.zone.parse(from), ended_at: Time.zone.parse(to), **soc, created_at: now, updated_at: now }
    end

    # The charge of a single receipt that an AI agent entered with its time.
    # The invoice of the month lists it again, with the date alone.
    def entered_receipt
      { kind: 'offsite', origin: 'mcp', assigned_manually: true, car_id: 1, started_at: Time.zone.parse('2026-08-08 14:20'), ended_at: Time.zone.parse('2026-08-08 15:05'), provider: 'Ladeverbund Nord', kwh: 21.3, cost: 11.08, created_at: now, updated_at: now }
    end

    # One price each week, as the collector writes them, from before the
    # reach of the car report up to today
    def seed_fuel_prices!
      weeks = ((today << 14).beginning_of_month..today).step(7)
      InfluxHelper.write!(weeks.map { { name: 'Fuel', time: _1.in_time_zone.change(hour: 12).to_i, fields: { price_petrol: PETROL_PRICE } } })
    end

    ### Raw data ################################################################

    # A device in the same bucket that no sensor reads: what list_measurements
    # and get_raw_series exist for. A pool pump, with a field of each type.
    # Its fields arrive at their own moments - the water temperature every
    # five minutes on the full minute, the pump every minute 30 seconds later -
    # so no two fields share a timestamp.
    POOL = 'Pool'.freeze
    POOL_RPM = 2400
    # The runs of the pump, as [start, stop) in minutes of the day
    POOL_RUNS = [[8 * 60, 12 * 60], [15 * 60, (17 * 60) + 30]].freeze
    public_constant :POOL, :POOL_RPM, :POOL_RUNS

    def pool_running?(minute) = POOL_RUNS.any? { |from, to| (from...to).cover?(minute) }

    # In degrees Celsius, warmest at 14:00 with 27. It rises and falls by 0.05
    # every five minutes, so no other sample comes close to the peak.
    def pool_temp(minute) = (27.0 - ((minute - 840).abs / 100.0)).round(2)

    def pool_points(date)
      last = steps_on(date)

      (0...last).flat_map do |minute|
        time = date.beginning_of_day + minute.minutes
        running = pool_running?(minute)
        pump = { pump_running: running, pump_rpm: running ? POOL_RPM : 0, mode: running ? 'filter' : 'idle' }

        [
          ({ name: POOL, time: time.to_i, fields: { water_temp: pool_temp(minute) } } if (minute % 5).zero?),
          { name: POOL, time: (time + 30.seconds).to_i, fields: pump },
        ].compact
      end
    end

    def car_session(date)
      started_at = date.in_time_zone.change(hour: 12)

      {
        kind: 'wallbox',
        origin: 'detection',
        car_id: 1,
        started_at:,
        ended_at: started_at + 2.hours,
        **CAR_DAY.except(:km),
        created_at: now,
        updated_at: now,
      }
    end

    # The car report reads the summaries of whole years around its timeframe,
    # and get_car_costs builds a month of them at most. Empty summaries before
    # the measured range fill that reach. They carry no value, so the first
    # measured day stays where it is (MeasuredRange).
    def seed_car_summaries!
      Summary.insert_all!(((today << 14).beginning_of_month...first_day).map { { date: _1, created_at: now, updated_at: now } })
      SummaryValue.insert_all!(car_days.map { { date: _1, field: 'car_odometer_1', aggregation: 'sum', value: CAR_DAY[:km] } })
    end

    def seed_summaries!
      Summary.reset!

      dates = (first_day..yesterday).to_a
      Summary.insert_all!(
        dates.map { { date: _1, created_at: now, updated_at: now } },
      )
      SummaryValue.insert_all!(dates.flat_map { summary_values(_1) })
    end

    # One row per stored aggregation, all derived from the same curve.
    def summary_values(date)
      SUMMARY_SENSORS.flat_map do |sensor|
        points = curve(sensor, date)

        Sensor::Registry[sensor].summary_aggregations.map do |aggregation|
          value =
            case aggregation
            when :sum then energy_wh(sensor, date)
            when :max then points.max
            when :min then points.min
            when :avg then (points.sum / points.size).round(1)
            end

          { date:, field: sensor, aggregation:, value: }
        end
      end
    end

    # Raw measurements for the two days a live reading or an intraday curve can
    # ask about: yesterday in full, today up to the frozen clock.
    def seed_influx!
      InfluxHelper.delete_all!

      points = influx_points(yesterday) + influx_points(today) + pool_points(yesterday) + pool_points(today)
      points.each_slice(2_000) { InfluxHelper.write!(_1) }
    end

    # The steps of a day that the fixture writes: all of yesterday, today up
    # to the frozen clock
    def steps_on(date) = date == today ? ((now - date.beginning_of_day) / STEP).to_i : POINTS_PER_DAY

    def influx_points(date)
      last = steps_on(date)

      (0...last).map do |i|
        time = date.beginning_of_day + (i * STEP)

        influx_fields(date, i).map do |measurement, fields|
          { name: measurement, time: time.to_i, fields: }
        end
      end.flatten
    end

    # Several sensors share a measurement, so their fields go into ONE point per
    # measurement and timestamp - as a collector would write them.
    def influx_fields(date, index)
      pv = power(:inverter_power, date, index)

      values = {
        inverter_power_1: (pv * 0.9).round(1),
        inverter_power_2: (pv * 0.1).round(1),
        # The house meter measures the heat pump too; SOLECTRUS subtracts it
        # again (INFLUX_EXCLUDE_FROM_HOUSE_POWER), so what is written here has
        # to be the meter's total for the live reading to match the summaries.
        house_power: power(:house_power, date, index) + power(:heatpump_power, date, index),
        heatpump_power: power(:heatpump_power, date, index),
        custom_power_01: power(:custom_power_01, date, index),
        grid_import_power: power(:grid_import_power, date, index),
        grid_export_power: power(:grid_export_power, date, index),
      }

      targets = influx_targets

      values.each_with_object(Hash.new { |h, k| h[k] = {} }) do |(sensor, value), result|
        measurement, field = targets[sensor]
        result[measurement][field] = value.to_f
      end
    end

    ### Ground truth ############################################################

    # The numbers a case may assert on, computed from the same curves the
    # fixture was built from. A case names a fact; it never repeats a number.
    def facts
      days = (last_month..last_month.end_of_month).to_a
      best = days.max_by { energy_wh(:inverter_power, _1) }

      {
        'pv_last_30_days_kwh' => pv_last_30_days_kwh,
        # The raw sample peak, which is what get_series with aggregation "max"
        # reads. A summary max would be the extreme of 5-minute means and
        # therefore lower (Facts::SUMMARY_EXTREMES).
        'pv_peak_yesterday_watt' => curve(:inverter_power, yesterday).max,
        'pv_yesterday_kwh' => energy_wh(:inverter_power, yesterday) / 1000.0,
        'house_yesterday_kwh' => energy_wh(:house_power, yesterday) / 1000.0,
        'washer_yesterday_kwh' => energy_wh(:custom_power_01, yesterday) / 1000.0,
        'grid_import_yesterday_kwh' => energy_wh(:grid_import_power, yesterday) / 1000.0,
        'pv_last_month_kwh' => days.sum { energy_wh(:inverter_power, _1) } / 1000.0,
        'best_day_last_month_kwh' => energy_wh(:inverter_power, best) / 1000.0,
        'best_day_last_month_day' => best.day.to_f,
        'pv_now_watt' => pv_now_watt,
        **money_facts,
        **car_facts,
        **pool_facts,
      }
    end

    # Arithmetic on the schedule of the pump, like the money facts
    def pool_facts
      first_start = POOL_RUNS.first.first

      {
        'pool_runs_yesterday' => POOL_RUNS.size.to_f,
        'pool_hours_yesterday' => POOL_RUNS.sum { |from, to| to - from } / 60.0,
        'pool_max_temp_yesterday' => (0...POINTS_PER_DAY).step(5).map { pool_temp(_1) }.max,
        'pool_temp_at_first_start' => pool_temp(first_start),
      }
    end

    # Arithmetic on the seed of the car, like the money facts
    def car_facts
      days = car_days.size

      {
        'car_charging_cost_last_month' => (days * CAR_DAY[:cost]).round(2),
        'car_pv_kwh_last_month' => days * (CAR_DAY[:kwh] - CAR_DAY[:kwh_grid]),
        'car_cost_per_100km_last_month' => (CAR_DAY[:cost] / CAR_DAY[:km] * 100).round(2),
        'car_savings_last_month' => car_savings(days).round(2),
        'car_last_charge_kwh' => CAR_DAY[:kwh],
        'car_insurance_payment' => INSURANCE,
      }
    end

    # The fuel and the tax share of the combustion car less the energy of the
    # car. The insurance is on both sides.
    def car_savings(days)
      fuel = days * CAR_DAY[:km] * COMBUSTION[:fuel_consumption] / 100 * PETROL_PRICE
      tax = days * COMBUSTION[:combustion_tax].fdiv(Date.gregorian_leap?(last_month.year) ? 366 : 365)
      fuel + tax - (days * CAR_DAY[:cost])
    end

    # The money facts are arithmetic on the seed above, never a reading of the
    # calculator: a fact computed by the code under test would agree with it by
    # construction.
    def money_facts
      investments = cash_flows.select { _1[1] == :investment }.sum { _1[2].abs }
      subsidies = cash_flows.select { _1[1] == :subsidy }.sum { _1[2] }

      {
        'electricity_price_now' => price_at(:electricity, today),
        'electricity_price_2021' => price_at(:electricity, Date.new(2021, 6, 1)),
        'battery_investment' => cash_flows.find { _1[3] == 'Batteriespeicher' }[2].abs.to_f,
        'gross_investment' => investments.to_f,
        'net_investment' => (investments - subsidies).to_f,
      }
    end

    # The tariff in force on a date, read the way Price.at reads it - from the
    # seed above, so a changed price list moves the fact with it.
    def price_at(name, date)
      prices[name].select { _1.first <= date }.max_by(&:first).last
    end

    # The last measurement written for today, which is what a live reading
    # returns.
    def pv_now_watt
      power(:inverter_power, today, ((now - today.beginning_of_day) / STEP).to_i - 1)
    end

    # The 30 days "P30D" covers: 30 WHOLE days ending yesterday, today
    # excluded. Which is the fact the case about that form is built on.
    def pv_last_30_days_kwh
      ((yesterday - 29)..yesterday).sum { energy_wh(:inverter_power, _1) } / 1000.0
    end
  end

  # Writing to InfluxDB without the RSpec helper, which is bound to the suite.
  module InfluxHelper
    module_function

    def write!(points)
      InfluxClient.write(points)
    end

    def delete_all!
      InfluxClient.delete(Time.zone.at(0), Time.zone.at((2**63) / 1_000_000_000))
    end
  end
end
