describe ChargingSession::Detection do
  subject(:detection) { described_class.new([day]) }

  let(:day) { Date.new(2026, 6, 10) }

  # One point each minute of the day, like a collector that writes zeros
  # while the wallbox is idle
  def write_day(power:, grid: ->(_watt) { 0 }, connected: ->(_time) { false })
    influx_batch do
      (0...(24 * 60)).each do |minute|
        time = day.in_time_zone + minute.minutes
        watt = power.call(time)
        add_influx_point(
          name: Sensor::Config.measurement(:wallbox_power),
          fields: {
            Sensor::Config.field(:wallbox_power) => watt,
            Sensor::Config.field(:wallbox_car_connected) => connected.call(time) ? 1 : 0,
          },
          time:,
        )
        add_influx_point(
          name: Sensor::Config.measurement(:wallbox_power_grid),
          fields: { Sensor::Config.field(:wallbox_power_grid) => grid.call(watt) },
          time:,
        )
      end
    end
  end

  def between?(time, from, to)
    time >= day.in_time_zone.change(hour: from.first, min: from[1]) &&
      time < day.in_time_zone.change(hour: to.first, min: to[1])
  end

  def sessions = detection.call[day]

  before do
    Price.electricity.create!(starts_at: day - 1.year, value: 0.30)
    Price.feed_in.create!(starts_at: day - 1.year, value: 0.10)

    write_day(
      power:
        lambda do |time|
          if between?(time, [8, 0], [8, 30]) || between?(time, [8, 40], [9, 0])
            11_000 # a gap of 10 minutes does not end the session
          elsif between?(time, [13, 0], [13, 30]) || between?(time, [14, 30], [15, 0])
            3_600 # the car stays connected in the pause of an hour
          elsif between?(time, [20, 0], [20, 30]) || between?(time, [21, 30], [22, 0])
            6_000 # without a connection, the pause ends the session
          elsif between?(time, [23, 0], [23, 30])
            50 # the standby power of the wallbox
          else
            0
          end
        end,
      grid: ->(watt) { watt / 4 },
      connected: ->(time) { between?(time, [12, 55], [15, 5]) },
    )
  end

  it 'finds each session of the day' do
    expect(sessions.map { [it.started_at.in_time_zone.strftime('%H:%M'), it.ended_at.in_time_zone.strftime('%H:%M')] })
      .to eq([%w[08:00 09:00], %w[13:00 15:00], %w[20:00 20:30], %w[21:30 22:00]])
  end

  it 'takes the energy and the grid share from the integral of the raw series' do
    first = sessions.first

    # 50 minutes at 11 kW
    expect(first.kwh).to be_within(0.25).of(9.17)
    expect(first.kwh_grid).to be_within(0.1).of(first.kwh / 4)
  end

  # June 10, 2026 is a Wednesday. The session 13:00-15:00 has its second hour
  # in tier 2.
  context 'with a tariff of tiers' do
    before do
      Price.electricity.create!(
        starts_at: day - 1.month,
        value: 0.30,
        tier_amounts: [0.20],
        windows: [{ tier: 2, day_type: 'weekday', from: '14:00', to: '20:15' }],
      )
    end

    it 'stores the energy of tier 2 and prices it at its amount' do
      session = sessions.second

      expect(session.kwh_tiers[:sum_tier2]).to be_within(0.1).of(1.8)
      expect(session.kwh_grid_tiers[:sum_tier2]).to be_within(0.05).of(session.kwh_tiers[:sum_tier2] / 4)
      expect(session.kwh_tiers[:sum_tier3]).to be_nil
      expect(session.cost_grid).to be_within(0.01).of((((session.kwh_grid - session.kwh_grid_tiers[:sum_tier2]) * 0.30) + (session.kwh_grid_tiers[:sum_tier2] * 0.20)).round(2))
    end

    it 'stores the part of a session in a window at its edge' do
      # 20:00-20:15 at 6 kW: the segment from the sample of 20:14 to the
      # sample of 20:15 belongs to the window
      expect(sessions.third.kwh_tiers[:sum_tier2]).to be_within(0.05).of(1.5)
      expect(sessions.first.kwh_tiers[:sum_tier2]).to eq(0)
    end
  end

  # 0.20 per kWh before 14:00, 0.40 after it, for both prices. The session
  # 13:00-15:00 has half of its energy in each part.
  context 'with dynamic prices' do
    before do
      Price.electricity.create!(starts_at: day - 1.month, dynamic: true)
      Price.feed_in.create!(starts_at: day - 1.month, dynamic: true)

      sensors = %i[public_grid_price]
      influx_batch do
        (0...96).each do |quarter|
          time = day.in_time_zone + (quarter * 15).minutes
          sensors.each do |sensor|
            add_influx_point(name: Sensor::Config.measurement(sensor), fields: { Sensor::Config.field(sensor) => time.hour < 14 ? 0.20 : 0.40 }, time:)
          end
        end
      end
    end

    it 'stores the money of the energy at the amounts of its quarter hours' do
      session = sessions.second

      expect(session.kwh_tiers[:sum_dynamic]).to be_within(0.01).of(session.kwh * 0.30)
      expect(session.kwh_grid_tiers[:sum_dynamic]).to be_within(0.01).of(session.kwh_grid * 0.30)
      expect(session.cost_grid).to eq(session.kwh_grid_tiers[:sum_dynamic].round(2))
      # The PV share earns the feed-in money of all minus the one of the grid share
      expect(session.cost).to eq((session.kwh_grid_tiers[:sum_dynamic] + session.kwh_tiers[:sum_feed_in_dynamic] - session.kwh_grid_tiers[:sum_feed_in_dynamic]).round(2))
    end

    it 'takes the factor and the surcharge of each price' do
      Price.electricity.last.update!(spot_factor: 1.19, spot_surcharge: 0.15)
      Price.feed_in.last.update!(spot_surcharge: -0.01)
      session = sessions.second
      pv = session.kwh - session.kwh_grid

      expect(session.cost_grid).to eq(((session.kwh_grid_tiers[:sum_dynamic] * 1.19) + (session.kwh_grid * 0.15)).round(2))
      expect(session.cost - session.cost_grid).to be_within(0.011).of(session.kwh_tiers[:sum_feed_in_dynamic] - session.kwh_grid_tiers[:sum_feed_in_dynamic] - (pv * 0.01))
    end

    it 'prices a session in one part at its amount' do
      expect(sessions.first.cost_grid).to be_within(0.01).of(sessions.first.kwh_grid * 0.20)
    end

    # 6 kW from 17:00 to 17:20: three quarters of the energy fall into the
    # quarter hour of 0.20, one quarter into the one of 0.40
    it 'weights the quarter hours at the edges of a session by their energy' do
      influx_batch do
        (0...20).each do |minute|
          time = day.in_time_zone.change(hour: 17) + minute.minutes
          add_influx_point(name: Sensor::Config.measurement(:wallbox_power), fields: { Sensor::Config.field(:wallbox_power) => 6_000 }, time:)
          add_influx_point(name: Sensor::Config.measurement(:wallbox_power_grid), fields: { Sensor::Config.field(:wallbox_power_grid) => 1_500 }, time:)
        end
        add_influx_point(name: Sensor::Config.measurement(:public_grid_price), fields: { Sensor::Config.field(:public_grid_price) => 0.20 }, time: day.in_time_zone.change(hour: 17))
      end
      session = sessions.find { it.started_at.in_time_zone.hour == 17 }

      expect(session.kwh_tiers[:sum_dynamic] / session.kwh).to be_within(0.005).of(0.25)
      expect(session.kwh_grid_tiers[:sum_dynamic] / session.kwh_grid).to be_within(0.005).of(0.25)
    end
  end

  it 'costs the grid share at the electricity price and the PV share at the feed-in price' do
    first = sessions.first

    expect(first.cost).to be_within(0.01).of(((first.kwh_grid * 0.30) + ((first.kwh - first.kwh_grid) * 0.10)).round(2))
    expect(first.cost_grid).to be_within(0.01).of((first.kwh_grid * 0.30).round(2))
  end

  it 'gives each session the one car' do
    expect(sessions.map(&:car_id).uniq).to eq([1])
  end

  # Also with one car, which needs no heuristics
  it 'reads the state of charge of the car' do
    influx_batch do
      [[7, 30], [9, 70]].each do |hour, soc|
        add_influx_point(
          name: Sensor::Config.measurement(:car_battery_soc_1),
          fields: { Sensor::Config.field(:car_battery_soc_1) => soc },
          time: day.in_time_zone.change(hour:),
        )
      end
    end

    expect(sessions.first.socs).to eq(1 => [30, 70])
  end

  # The sessions nearly hold the wallbox energy of the day, and never more.
  # The difference is the idle time: the standby power and what integral gives
  # to the edges, because it connects two points with a straight line.
  # The state of charge of car 1 stays at 60, and its collector sends 0 while
  # the car is offline. The jump back to 60 is no rise, so car 2 charged.
  context 'with a second car and a car that sends 0 while it is offline' do
    before do
      Sensor::Config.setup(ENV.to_h.merge('INFLUX_SENSOR_CAR_ODOMETER_2' => 'Wartburg:odometer'))
      influx_batch do
        { 6 => 60, 7 => 0, 9.5 => 60 }.each do |hour, soc|
          add_influx_point(
            name: Sensor::Config.measurement(:car_battery_soc_1),
            fields: { Sensor::Config.field(:car_battery_soc_1) => soc },
            time: day.in_time_zone + hour.hours,
          )
        end
      end
    end

    after { Sensor::Config.setup(ENV) }

    it 'gives the session to the other car' do
      expect(sessions.first.car_id).to eq(2)
    end
  end

  it 'holds the wallbox energy of the day' do
    day_wh =
      Sensor::Query::Helpers::Influx::Integral.new(%i[wallbox_power], Timeframe.new(day.iso8601)).call.wallbox_power
    sessions_wh = sessions.sum(&:kwh) * 1000

    expect(sessions_wh).to be <= day_wh
    expect(day_wh - sessions_wh).to be < 500
  end

  # The Power Splitter writes one value per cycle of 5 minutes, in the middle
  # of the cycle
  context 'with the cycle of the Power Splitter' do
    subject(:detection) { described_class.new([cycle_day]) }

    let(:cycle_day) { day.next_day }

    before do
      noon = cycle_day.in_time_zone.change(hour: 12)
      influx_batch do
        (0...(24 * 60)).each do |minute|
          time = cycle_day.in_time_zone + minute.minutes
          add_influx_point(
            name: Sensor::Config.measurement(:wallbox_power),
            fields: { Sensor::Config.field(:wallbox_power) => time >= noon + 2.minutes && time < noon + 13.minutes ? 6_000 : 0 },
            time:,
          )
        end
        (0...(24 * 12)).each do |cycle|
          time = cycle_day.in_time_zone + (cycle * 5.minutes) + 150.seconds
          add_influx_point(
            name: Sensor::Config.measurement(:wallbox_power_grid),
            fields: { Sensor::Config.field(:wallbox_power_grid) => time > noon && time < noon + 15.minutes ? 2_000 : 0 },
            time:,
          )
        end
      end
    end

    it 'takes the grid share of the first and the last cycle, like the daily sum' do
      day_wh =
        Sensor::Query::Helpers::Influx::Integral.new(%i[wallbox_power_grid], Timeframe.new(cycle_day.iso8601)).call.wallbox_power_grid

      expect(detection.call[cycle_day].sole.kwh_grid * 1000).to be_within(1).of(day_wh)
    end
  end

  # The collector charges at 20 kW from 16:10, fails at 16:15 and sends 0 W
  # again at 17:09. The daily sum integrates across the gap. The session
  # leaves out only the edge before 16:10, like each session (see above).
  # It ends with the first reading without power, after the gap.
  context 'with a collector that fails during a charge' do
    subject(:detection) { described_class.new([gap_day]) }

    let(:gap_day) { day + 2 }

    before do
      start = gap_day.in_time_zone.change(hour: 16, min: 10)
      influx_batch do
        (0...(24 * 60)).each do |minute|
          time = gap_day.in_time_zone + minute.minutes
          next if time >= start + 5.minutes && time < start + 59.minutes

          watt = time >= start && time < start + 5.minutes ? 20_000 : 0
          add_influx_point(name: Sensor::Config.measurement(:wallbox_power), fields: { Sensor::Config.field(:wallbox_power) => watt }, time:)
        end
      end
    end

    it 'gives the session the energy of the gap, like the daily sum' do
      day_wh = Sensor::Query::Helpers::Influx::Integral.new(%i[wallbox_power], Timeframe.new(gap_day.iso8601)).call.wallbox_power
      session = detection.call[gap_day].sole

      expect([session.started_at, session.ended_at].map { it.in_time_zone.strftime('%H:%M') }).to eq(%w[16:10 17:09])
      expect(session.kwh * 1000).to be_within(200).of(day_wh)
    end
  end

  # The running day has no readings after now. Those buckets are not a gap,
  # so a running charge ends at its running bucket, not at midnight.
  context 'with a charge on the running day' do
    subject(:detection) { described_class.new([today]) }

    let(:today) { day + 3 }

    before do
      start = today.in_time_zone.change(hour: 13)
      influx_batch do
        (0..((15 * 60) + 2)).each do |minute|
          time = today.in_time_zone + minute.minutes
          add_influx_point(name: Sensor::Config.measurement(:wallbox_power), fields: { Sensor::Config.field(:wallbox_power) => time >= start ? 4_000 : 0 }, time:)
        end
      end
      travel_to today.in_time_zone.change(hour: 15, min: 2, sec: 30)
    end

    it 'ends the session at its running bucket' do
      session = detection.call[today].sole

      expect([session.started_at, session.ended_at].map { it.in_time_zone.strftime('%H:%M') }).to eq(%w[13:00 15:05])
    end

    # The power splitter writes one value per cycle, in the middle of the
    # cycle, up to the cycle that ends at `hour`:`min`
    def write_splits(hour, min, watt)
      stop = today.in_time_zone.change(hour:, min:)
      influx_batch do
        (today.in_time_zone.to_i + 150).step(stop.to_i, 5.minutes) do |seconds|
          time = Time.zone.at(seconds)
          add_influx_point(name: Sensor::Config.measurement(:wallbox_power_grid), fields: { Sensor::Config.field(:wallbox_power_grid) => time.hour >= 13 ? watt : 0 }, time:)
        end
      end
    end

    # The energy reaches up to now, the split up to 14:55
    it 'takes the grid share of the buckets that the power splitter split' do
      write_splits(14, 55, 1_000)
      session = detection.call[today].sole

      expect(session.kwh_grid).to be_within(0.01).of(session.kwh / 4)
    end

    it 'has no grid share before the first split of the session' do
      write_splits(13, 0, 4_000)

      expect(detection.call[today].sole.kwh_grid).to be_nil
    end
  end

  context 'without a price' do
    before { Price.delete_all }

    it 'has no cost, because zero is a wrong number' do
      expect(sessions.map(&:cost).uniq).to eq([nil])
    end
  end

  describe '#persist' do
    it 'writes each session as a wallbox session' do
      detection.persist(detection.call)

      expect(ChargingSession.wallbox.count).to eq(4)
    end

    it 'writes the sessions again without a duplicate' do
      2.times { described_class.new([day]).then { it.persist(it.call) } }

      expect(ChargingSession.wallbox.count).to eq(4)
    end
  end

  context 'without a wallbox' do
    before do
      allow(Sensor::Config).to receive(:configured?).and_call_original
      allow(Sensor::Config).to receive(:configured?).with(:wallbox_power).and_return(false)
    end

    it 'finds nothing' do
      expect(sessions).to be_empty
    end
  end
end
