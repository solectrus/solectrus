describe Car::DayTimeline do
  subject(:timeline) { described_class.new(Timeframe.new('2025-12-28'), [car]) }

  let(:car) { Car.create!(id: 1) }

  def at(hour, minute = 0) = Time.zone.local(2025, 12, 28, hour, minute)

  # The times of the charge of the session in the lane of the car
  def spans(session) = timeline.lanes.sole.charges.find { it.session == session }.spans

  it 'starts the curves of the wallbox only for a wallbox session' do
    curves = instance_double(ChargingSession::Curves, start: nil)
    allow(ChargingSession::Curves).to receive(:new).and_return(curves)
    ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(16, 55), ended_at: at(17, 35), kwh: 7, cost: 3)

    timeline.start

    expect(curves).not_to have_received(:start).with(wallbox: true)
  end

  # Each sensor adds a fixed time to a program, so the positions load beside
  # the other curves
  it 'starts the positions in a program of their own' do
    curves = instance_double(ChargingSession::Curves, start: nil)
    allow(ChargingSession::Curves).to receive(:new).and_return(curves)

    timeline.start

    expect(ChargingSession::Curves).to have_received(:new).with([at(0).to_date], hash_including(roles: %i[car_latitude car_longitude]))
    expect(curves).to have_received(:start).twice
  end

  # A stay only ends a drive, and the drives come from the odometer
  it 'reads no positions of a car without an odometer' do
    Sensor::Config.setup(ENV.to_h.merge('INFLUX_SENSOR_CAR_LATITUDE_1' => 'Trabant:latitude', 'INFLUX_SENSOR_CAR_LONGITUDE_1' => 'Trabant:longitude'))
    curves = instance_double(ChargingSession::Curves, start: nil)
    allow(ChargingSession::Curves).to receive(:new).and_return(curves)

    timeline.start

    expect(ChargingSession::Curves).to have_received(:new).with([at(0).to_date], hash_including(roles: %i[car_latitude car_longitude], cars: []))
  ensure
    Sensor::Config.setup(ENV)
  end

  it 'takes the times of a session with an end' do
    session = ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(16, 55), ended_at: at(17, 35), kwh: 7, cost: 3)

    expect(spans(session)).to eq([[at(16, 55), at(17, 35)]])
  end

  # The session belongs to the day of its start, but it charged on both days
  context 'with an offsite session over midnight' do
    let!(:session) { ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(22), ended_at: at(3) + 1.day, kwh: 30, cost: 9) }

    it 'charges up to midnight on the day of its start' do
      expect(spans(session)).to eq([[at(22), at(0) + 1.day]])
    end

    it 'charges from midnight on the next day' do
      timeline = described_class.new(Timeframe.new('2025-12-29'), [car])

      expect(timeline.lanes.sole.charges.sole.spans).to eq([[at(0) + 1.day, at(3) + 1.day]])
    end

    # Like the part of a wallbox session that the detection split at midnight
    it 'leaves out a session that ends at midnight on the next day' do
      session.update!(ended_at: at(0) + 1.day)
      timeline = described_class.new(Timeframe.new('2025-12-29'), [car])

      expect(timeline.lanes.sole.charges).to be_empty
    end

    it 'leaves it out on a later day' do
      timeline = described_class.new(Timeframe.new('2025-12-30'), [car])

      expect(timeline.lanes.sole.charges).to be_empty
    end
  end

  context 'with an offsite session without an end' do
    let!(:session) { ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(10, 35), kwh: 36, cost: 12) }

    it 'charges where the signs of its car tell it, from its start to the end of its day' do
      allow(Car::DayTimeline::OffsiteEstimate).to receive(:new).and_return(instance_double(Car::DayTimeline::OffsiteEstimate, call: [at(10, 35), at(10, 45)]))

      expect(spans(session)).to eq([[at(10, 35), at(10, 45)]])
      expect(Car::DayTimeline::OffsiteEstimate).to have_received(:new).with(hash_including(from: at(10, 35), to: at(0) + 1.day))
    end

    it 'charges before the next session of the car' do
      ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(16, 10), kwh: 10, cost: 4)

      expect(spans(session)).to eq([[at(10, 35), at(16, 10)]])
    end

    it 'charges over the rest of the day without a time' do
      allow(Car::DayTimeline::OffsiteEstimate).to receive(:new).and_return(instance_double(Car::DayTimeline::OffsiteEstimate, call: nil))

      expect(spans(session)).to eq([[at(10, 35), at(0) + 1.day]])
    end
  end

  # The state of charge rose in the session with an end, so the session
  # without an end charged while the car was plugged in
  context 'with an offsite session with an end and one without' do
    let!(:session) { ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(15), kwh: 10, cost: 4) }

    before do
      ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(12), ended_at: at(13), kwh: 20, cost: 8)
      Sensor::Config.setup(ENV.to_h.merge('INFLUX_SENSOR_CAR_CONNECTED_1' => 'Trabant:connected'))

      influx_batch do
        [[at(11, 50), 40], [at(13), 70], [at(23), 70]].each do |time, value|
          add_influx_point(name: Sensor::Config.measurement(:car_battery_soc_1), fields: { Sensor::Config.field(:car_battery_soc_1) => value }, time:)
        end
        [[at(18), true], [at(20), false]].each do |time, value|
          add_influx_point(name: 'Trabant', fields: { 'connected' => value }, time:)
        end
      end
    end

    after { Sensor::Config.setup(ENV) }

    # A reading of the car keeps its own time, like the time plugged in
    it 'leaves out the time of the other session' do
      expect(spans(session)).to eq([[at(18), at(20)]])
    end
  end

  # The bonus of the month goes to the only session with grid energy
  context 'with a bonus of the supplier' do
    before do
      stub_feature(:car, :power_splitter)
      travel_to Time.zone.local(2026, 1, 10, 12)
      curves = instance_double(ChargingSession::Curves, start: nil, cars: {}, wallbox: {}, wallbox_gaps: {})
      allow(ChargingSession::Curves).to receive(:new).and_return(curves)
      ChargingSession.create!(kind: :wallbox, origin: :detection, car:, started_at: at(8), ended_at: at(9), kwh: 10, kwh_grid: 10)
      ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(16), ended_at: at(17), kwh: 7, cost: 3)
    end

    it 'gives its part to a session at the wallbox alone' do
      create_bonus(:car, Date.new(2025, 12, 1), 4, car:)

      expect(timeline.lanes.sole.charges.map(&:bonus)).to eq([4.0, 0.0])
    end
  end

  # The session paused until the night while the car stayed plugged in, so
  # it charged in two parts
  context 'with a wallbox session with a pause' do
    let!(:session) { ChargingSession.create!(kind: :wallbox, origin: :detection, car:, started_at: at(14, 40), ended_at: at(23, 20), kwh: 7) }

    # The wallbox had power in the afternoon and at night, and its collector
    # sent no data before the power of the night
    let(:gap_buckets) { [at(22, 55), at(23, 0), at(23, 5), at(23, 10)] }

    before do
      power = [*(45..70).step(5).map { at(14) + it.minutes }, at(23, 15), at(23, 20)].map { [it, 5000.0] }
      connected = (0..105).map { [at(14, 40) + (it * 5).minutes, 1.0] }
      gaps = gap_buckets.map { [it, 0.0] }
      day = Date.new(2025, 12, 28)
      curves = instance_double(ChargingSession::Curves, start: nil, cars: {}, wallbox: { day => { wallbox_power: power, wallbox_car_connected: connected } }, wallbox_gaps: { day => { wallbox_power: gaps } })
      allow(ChargingSession::Curves).to receive(:new).and_return(curves)
    end

    # Like the detection, the part reaches back over the buckets without data
    # to the start of the bucket with data before them
    it 'charges where the wallbox had power or sent no data' do
      expect(spans(session)).to eq([[at(14, 40), at(15, 10)], [at(22, 45), at(23, 20)]])
    end

    # Each bucket without data covers the 5 minutes before its end. The
    # bucket before them holds the last readings, without power.
    it 'keeps the time without data as a gap, from the bucket before it' do
      expect(timeline.lanes.sole.charges.sole.gaps).to eq([[at(22, 45), at(23, 10)]])
    end

    # The power of the afternoon stays in view
    context 'with a gap after a bucket with power' do
      let(:gap_buckets) { [at(15, 15), at(15, 20), at(22, 55), at(23, 0), at(23, 5), at(23, 10)] }

      it 'starts the gap after it' do
        expect(timeline.lanes.sole.charges.sole.gaps.first).to eq([at(15, 10), at(15, 20)])
      end
    end

    it 'keeps the whole session as the time in which the car stood' do
      expect(timeline.lanes.sole.charges.sole.span).to eq([at(14, 40), at(23, 20)])
    end

    # The build stored the session before the power of the night came
    context 'with an end before the last part' do
      let!(:session) { ChargingSession.create!(kind: :wallbox, origin: :detection, car:, started_at: at(14, 40), ended_at: at(15, 10), kwh: 2) }

      it 'charges up to the end' do
        expect(spans(session)).to eq([[at(14, 40), at(15, 10)]])
      end
    end
  end

  # A collector whose clock runs ahead writes a reading after now
  context 'with a reading after now' do
    subject(:timeline) { described_class.new(Timeframe.new('day'), [car]) }

    before do
      travel_to at(10, 2)
      Sensor::Config.setup(ENV.to_h.merge('INFLUX_SENSOR_CAR_BATTERY_SOC_1' => 'Trabant:soc'))
      soc = [[at(9, 50), 60.0], [at(10, 5), 70.0]]
      curves = instance_double(ChargingSession::Curves, start: nil, cars: { at(0).to_date => { car_battery_soc_1: soc } }, wallbox: {}, wallbox_gaps: {})
      allow(ChargingSession::Curves).to receive(:new).and_return(curves)
    end

    after { Sensor::Config.setup(ENV) }

    it 'shows it at now' do
      expect(timeline.lanes.sole.soc_at(at(10, 2))).to eq(70.0)
    end
  end

  describe '#charge_ruled_out?' do
    before { Sensor::Config.setup(ENV.to_h.merge('INFLUX_SENSOR_CAR_BATTERY_SOC_1' => 'Trabant:soc')) }

    after { Sensor::Config.setup(ENV) }

    def stub_soc(today, next_day = [])
      days = { at(0).to_date => today, at(0).to_date + 1 => next_day }
      allow(ChargingSession::Curves).to receive(:new) do |(date), **|
        instance_double(ChargingSession::Curves, cars: { date => { car_battery_soc_1: days[date] } }, wallbox: {}, wallbox_gaps: {})
      end
    end

    it 'is true for a day on which the state of charge only falls' do
      stub_soc([[at(0) - 1.hour, 50.0], [at(14), 49.0]])

      expect(timeline).to be_charge_ruled_out
    end

    # The curve of the next day starts with the last reading before it
    it 'is false for a charge after the last reading of the day' do
      stub_soc([[at(0) - 1.hour, 50.0], [at(14), 49.0]], [[at(14), 49.0], [at(0) + 31.hours, 80.0]])

      expect(timeline).not_to be_charge_ruled_out
    end

    context 'when the car sent nothing since the day before' do
      before { stub_soc([[at(0) - 1.hour, 50.0]]) }

      it 'is true on the running day' do
        travel_to at(8)

        expect(timeline).to be_charge_ruled_out
      end

      it 'is false on a past day' do
        travel_to at(0) + 3.days

        expect(timeline).not_to be_charge_ruled_out
      end
    end

    it 'is false for the guest, who has no car' do
      expect(described_class.new(Timeframe.new('2025-12-28'), [], guest: true)).not_to be_charge_ruled_out
    end
  end

  # The cloud of the car sent its last state again and again until 10:45
  context 'with readings that repeat a stale state' do
    before do
      Sensor::Config.setup(ENV.to_h.merge('INFLUX_SENSOR_CAR_BATTERY_SOC_1' => 'Trabant:soc', 'INFLUX_SENSOR_CAR_ODOMETER_1' => 'Trabant:odometer'))
      times = [at(0) - 10.minutes, *(0..41).map { at(0) + (it * 15).minutes }]
      odometer = [*times.map { [it, 1000.0] }, [at(10, 45), 1110.0]]
      soc = [*times.map { [it, 24.0] }, [at(10, 45), 63.0]]
      curves = instance_double(ChargingSession::Curves, start: nil, cars: { at(0).to_date => { car_odometer_1: odometer, car_battery_soc_1: soc } }, wallbox: {}, wallbox_gaps: {})
      allow(ChargingSession::Curves).to receive(:new).and_return(curves)
    end

    after { Sensor::Config.setup(ENV) }

    it 'assumes the start of the drive from its distance' do
      drive = timeline.lanes.sole.drives.sole

      expect(drive).to be_assumed_start
      expect(drive).not_to be_too_fast
    end

    it 'leaves open when the state of charge rose' do
      expect(timeline.lanes.sole.soc_line.first).to have_attributes(from: at(0), from_value: 24.0, to_value: 63.0, known: false)
    end
  end

  # The car arrived less than Car::Rules::MIN_STAY ago, so the build made
  # neither a visit nor a place there
  context 'with a drive to a location without a place' do
    subject(:timeline) { described_class.new(Timeframe.new('day'), [car], admin: true) }

    let(:lane) { timeline.lanes.sole }

    before do
      travel_to at(10, 2)
      Sensor::Config.setup(
        ENV.to_h.merge(
          'INFLUX_SENSOR_CAR_ODOMETER_1' => 'Trabant:odometer',
          'INFLUX_SENSOR_CAR_LATITUDE_1' => 'Trabant:latitude',
          'INFLUX_SENSOR_CAR_LONGITUDE_1' => 'Trabant:longitude',
        ),
      )
      odometer = [[at(8, 15), 100.0], [at(9, 50), 193.0]]
      curves = instance_double(ChargingSession::Curves, start: nil, cars: { at(0).to_date => { car_odometer_1: odometer } }, wallbox: {}, wallbox_gaps: {})
      allow(ChargingSession::Curves).to receive(:new).and_return(curves)
      state = Car::Live::State.new(car:, soc: nil, range: nil, max_range: nil, odometer: nil, connected: nil, charging_power: nil, latitude: 50.92263, longitude: 1.40706)
      allow(Car::Live).to receive(:new).and_return(instance_double(Car::Live, states: [state]))
    end

    after { Sensor::Config.setup(ENV) }

    it 'ends the drive in the town that the live view found there' do
      allow(Place).to receive(:known_name_at).with(50.92263, 1.40706).and_return('Springfield')

      expect(lane.goal(lane.drives.sole).display_name).to eq('Springfield')
      expect(Place.count).to eq(0)
    end

    it 'leaves the goal open before the live view found a town' do
      allow(Place).to receive(:known_name_at).and_return(nil)

      expect(lane.goal(lane.drives.sole)).to be_nil
    end
  end

  # The car stood at a known place for less than a visit needs
  context 'with a stay at a place between two drives' do
    subject(:timeline) { described_class.new(Timeframe.new('2025-12-28'), [car], admin: true) }

    let(:lane) { timeline.lanes.sole }
    let(:home) { [50.92263, 1.40706] }
    let(:shop) { [50.91000, 1.40000] }
    let(:work) { [50.90600, 1.40700] }

    # [[Time, [latitude, longitude], km], ...], with the position `lag` later
    def readings(*rows, lag: 0)
      sensors = { car_odometer_1: rows.map { [it.first, it.last] } }
      sensors[:car_latitude_1] = rows.map { [it.first + lag, it.second.first] }
      sensors[:car_longitude_1] = rows.map { [it.first + lag, it.second.last] }
      curves = instance_double(ChargingSession::Curves, start: nil, cars: { at(0).to_date => sensors }, wallbox: {}, wallbox_gaps: {})
      allow(ChargingSession::Curves).to receive(:new).and_return(curves)
    end

    def route = lane.drives.map { [it.distance, lane.origin(it)&.name, lane.goal(it)&.name] }

    before do
      Sensor::Config.setup(
        ENV.to_h.merge(
          'INFLUX_SENSOR_CAR_ODOMETER_1' => 'Trabant:odometer',
          'INFLUX_SENSOR_CAR_LATITUDE_1' => 'Trabant:latitude',
          'INFLUX_SENSOR_CAR_LONGITUDE_1' => 'Trabant:longitude',
        ),
      )
      [['Home', home], ['Shop', shop], ['Work', work]].each { |name, (latitude, longitude)| Place.create!(name:, latitude:, longitude:) }
    end

    after { Sensor::Config.setup(ENV) }

    # A car that reports every hour
    it 'splits the drives at the reading at the place' do
      readings([at(9), home, 100.0], [at(10), shop, 103.0], [at(11), home, 106.0])

      expect(route).to eq([[3.0, 'Home', 'Shop'], [3.0, 'Shop', 'Home']])
    end

    # A car that reports each minute passes the shop on the road
    it 'keeps a drive past a place whole' do
      readings([at(9), home, 100.0], [at(9, 5), shop, 103.0], [at(9, 6), [50.89000, 1.39000], 104.0], [at(9, 10), work, 106.0])

      expect(route).to eq([[6.0, nil, 'Work']])
    end

    # A car that reports every 15 minutes passes the shop on the road. The
    # 10 km to the next reading leave no time for a stop there.
    it 'keeps a drive past a place whole with one reading there' do
      readings([at(9), home, 100.0], [at(9, 15), shop, 110.0], [at(9, 30), work, 120.0])

      expect(route).to eq([[20.0, nil, 'Work']])
    end

    # A car that reports each 10 minutes, as long as Car::Rules::MIN_STOP
    context 'with a reading every 10 minutes' do
      def road = [50.89000, 1.39000]

      it 'keeps a drive past a place whole' do
        readings([at(8, 50), home, 100.0], [at(9), home, 100.0], [at(9, 10), road, 105.0], [at(9, 20), shop, 110.0], [at(9, 30), road, 115.0], [at(9, 40), work, 120.0])

        expect(route).to eq([[20.0, 'Home', 'Work']])
      end

      it 'splits the drives at a stop with two readings at a place' do
        readings([at(8, 50), home, 100.0], [at(9), home, 100.0], [at(9, 10), road, 105.0], [at(9, 20), shop, 110.0], [at(9, 30), shop, 110.0], [at(9, 40), road, 115.0], [at(9, 50), work, 120.0])

        expect(route).to eq([[10.0, 'Home', 'Shop'], [10.0, 'Shop', 'Work']])
      end
    end

    # The next drive starts at the reading of the odometer at the shop, a
    # second before the position
    it 'finds the goal of a drive that touches the next one' do
      readings([at(9), home, 100.0], [at(10), shop, 103.0], [at(12), work, 106.0], lag: 1.second)

      expect(route.first).to eq([3.0, 'Home', 'Shop'])
    end

    # The first reading came at the arrival, 144 m from the shop, and the
    # next one in the car park, 67 m from it
    it 'finds the place from a later reading of the stay' do
      readings([at(9), home, 100.0], [at(10), [50.91130, 1.40000], 103.0], [at(10, 20), [50.91060, 1.40000], 103.0], [at(11), home, 106.0])

      expect(route).to eq([[3.0, 'Home', 'Shop'], [3.0, 'Shop', 'Home']])
    end
  end

  describe '.without' do
    it 'cuts the times out of the spans' do
      expect(described_class.without([[at(8), at(12)]], [[at(9), at(10)], [at(11), at(13)]])).to eq([[at(8), at(9)], [at(10), at(11)]])
    end

    # Like a drive without a start
    it 'keeps a span whole at a cut without a length' do
      expect(described_class.without([[at(8), at(12)]], [[at(10), at(10)]])).to eq([[at(8), at(12)]])
    end
  end
end
