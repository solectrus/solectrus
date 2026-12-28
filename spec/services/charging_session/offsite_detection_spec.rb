describe ChargingSession::OffsiteDetection do
  subject(:detection) { described_class.new(dates) }

  let(:dates) { [day] }
  let!(:car) { Car.create!(id: 1, active_from: Date.new(2026, 1, 1), battery_kwh: 50) }

  def day = Date.new(2026, 6, 15)
  def at(hour, minute = 0, date: day) = date.in_time_zone.change(hour:, min: minute)

  def write(sensor_name, readings)
    influx_batch do
      readings.each do |time, value|
        add_influx_point(name: Sensor::Config.measurement(sensor_name), fields: { Sensor::Config.field(sensor_name) => value }, time:)
      end
    end
  end

  def run = detection.persist(detection.call)

  def proposals
    ChargingSession.proposals.order(:started_at).map { [it.started_at, it.ended_at, it.soc_from.to_f, it.soc_to.to_f, it.kwh&.to_f] }
  end

  # A position in one point, like a collector sends it
  def write_position(time, latitude, longitude)
    influx_batch do
      add_influx_point(name: 'Trabant', fields: { 'latitude' => latitude, 'longitude' => longitude }, time:)
    end
  end

  before do
    Sensor::Config.setup(
      ENV.to_h.merge(
        'INFLUX_SENSOR_CAR_CONNECTED_1' => 'Trabant:connected',
        'INFLUX_SENSOR_CAR_ODOMETER_1' => 'Trabant:odometer',
        'INFLUX_SENSOR_CAR_LATITUDE_1' => 'Trabant:latitude',
        'INFLUX_SENSOR_CAR_LONGITUDE_1' => 'Trabant:longitude',
      ),
    )
  end

  after { Sensor::Config.setup(ENV) }

  it 'is enabled with the state of charge and the odometer of a car' do
    expect(described_class).to be_enabled
  end

  context 'with the state of charge alone' do
    before { Sensor::Config.setup(ENV) }

    it 'is not enabled' do
      expect(described_class).not_to be_enabled
    end

    it 'makes no proposal' do
      write(:car_battery_soc_1, [[at(8), 30], [at(10), 30], [at(11), 70], [at(13), 70]])

      run

      expect(proposals).to be_empty
    end
  end

  context 'with the state of charge and the position of a car' do
    before do
      Sensor::Config.setup(
        ENV.to_h.merge(
          'INFLUX_SENSOR_CAR_LATITUDE_1' => 'Trabant:latitude',
          'INFLUX_SENSOR_CAR_LONGITUDE_1' => 'Trabant:longitude',
        ),
      )
    end

    it 'is enabled' do
      expect(described_class).to be_enabled
    end
  end

  context 'with a rise of the state of charge' do
    before { write(:car_battery_soc_1, [[at(8), 30], [at(10), 30], [at(10, 30), 50], [at(11), 70], [at(13), 70]]) }

    it 'proposes an offsite session with the estimate of the energy' do
      run

      expect(proposals).to eq([[at(10), at(11), 30.0, 70.0, 20.0]])
      expect(ChargingSession.proposals.first).to have_attributes(car_id: 1, cost: nil, assigned_manually: false, origin: 'detection')
    end

    it 'gives no energy without the capacity of the car' do
      car.update!(battery_kwh: nil)

      run

      expect(proposals.first.last).to be_nil
    end

    it 'replaces the proposals of its days, but keeps an accepted session' do
      ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(18), kwh: 5, cost: 2)
      run

      expect { run }.not_to change(ChargingSession, :count)
    end

    it 'makes no proposal beside an entered session' do
      ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(11, 30), ended_at: at(12), kwh: 20, cost: 9)

      run

      expect(proposals).to be_empty
    end

    it 'gives an entered session the state of charge of its rise' do
      session = ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(10, 5), ended_at: at(11), kwh: 20, cost: 9)

      run

      expect(session.reload).to have_attributes(soc_from: 30, soc_to: 70)
    end

    it 'gives two entered sessions with one rise no state of charge' do
      sessions = [at(10), at(10, 30)].map { ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: it, ended_at: it + 20.minutes, kwh: 10, cost: 5) }

      run

      expect(sessions.map { it.reload.soc_from }).to eq([nil, nil])
    end

    it 'gives a dismissed proposal no state of charge' do
      run
      ChargingSession.proposals.first.tap { it.update_columns(soc_from: nil, soc_to: nil) }.dismiss! # rubocop:disable Rails/SkipsModelValidations

      run

      expect(ChargingSession.sole).to have_attributes(dismissed: true, soc_from: nil)
    end

    it 'makes no proposal on the day of an entered session without an end' do
      ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(20), kwh: 20, cost: 9)

      run

      expect(proposals).to be_empty
    end

    it 'makes no proposal again after a dismissal' do
      run
      ChargingSession.proposals.first.dismiss!

      run

      expect(proposals).to be_empty
    end

    it 'makes no proposal during a wallbox session of the car' do
      ChargingSession.create!(kind: :wallbox, origin: :detection, car:, started_at: at(9), ended_at: at(12), kwh: 10)

      run

      expect(proposals).to be_empty
    end

    it 'makes no proposal after a wallbox session, because the car reports late' do
      ChargingSession.create!(kind: :wallbox, origin: :detection, started_at: at(8), ended_at: at(9, 30), kwh: 10)

      run

      expect(proposals).to be_empty
    end

    it 'ignores the wallbox session of a guest' do
      ChargingSession.create!(kind: :wallbox, origin: :detection, guest: true, assigned_manually: true, started_at: at(9), ended_at: at(12), kwh: 10)

      run

      expect(proposals.size).to eq(1)
    end

    it 'makes no proposal while the car reports no connection' do
      write(:car_connected_1, [[at(7), false]])

      run

      expect(proposals).to be_empty
    end

    # The position of the morning ends with the drive, so the car is not at
    # home anymore
    it 'ends a position when the car drives away' do
      Place.create!(latitude: 50.9226, longitude: 1.4070, labels: ['home'])
      write_position(at(6), 50.9226, 1.4070)
      write(:car_odometer_1, [[at(6), 1000], [at(9), 1050]])

      run

      expect(ChargingSession.proposals.first).to have_attributes(latitude: nil)
    end

    context 'with a home' do
      before { Place.create!(latitude: 50.9226, longitude: 1.4070, labels: ['home']) }

      context 'when the car is at home' do
        before { write_position(at(7), 50.9226, 1.4070) }

        it 'makes no proposal' do
          run

          expect(proposals).to be_empty
        end
      end

      context 'when the car is away' do
        before { write_position(at(7), 50.0, 8.0) }

        it 'keeps the position' do
          run

          expect(ChargingSession.proposals.first).to have_attributes(latitude: 50.0, longitude: 8.0)
        end

        it 'gives an entered session the position of its rise' do
          session = ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(10, 5), ended_at: at(11), kwh: 20, cost: 9)

          run

          expect(session.reload).to have_attributes(latitude: 50.0, longitude: 8.0)
        end

        it 'keeps the position of the address of an entered session' do
          address = 'DE-12345 Town, Main Street 1'
          session = ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(10, 5), ended_at: at(11), kwh: 20, cost: 9, address:, address_of_position: address, latitude: 51.0, longitude: 7.0)

          run

          expect(session.reload).to have_attributes(latitude: 51.0, longitude: 7.0, soc_from: be_present)
        end

        it 'writes the position of the rise for an address without Nominatim' do
          allow(Place::Nominatim).to receive(:enabled?).and_return(false)
          session = ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(10, 5), ended_at: at(11), kwh: 20, cost: 9, address: 'DE-12345 Town, Main Street 1', latitude: 51.0, longitude: 7.0)

          run

          expect(session.reload).to have_attributes(latitude: 50.0, longitude: 8.0)
        end

        it 'writes the position of the rise again for an address that is not found' do
          session = ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(10), ended_at: at(11), kwh: 20, cost: 9)
          session.update_columns(address: 'A1 --, 12345 Town', address_not_found: true, latitude: 51.0, longitude: 7.0) # rubocop:disable Rails/SkipsModelValidations

          run

          expect(session.reload.location).to eq([50.0, 8.0])
        end

        it 'gives an address without a position the position of its rise' do
          allow(Place::Nominatim).to receive(:enabled?).and_return(false)
          session = ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(10, 5), ended_at: at(11), kwh: 20, cost: 9, address: 'DE-12345 Town, Main Street 1')

          run

          expect(session.reload).to have_attributes(latitude: 50.0, longitude: 8.0, soc_from: be_present)
        end

        it 'proposes a session also after a wallbox session' do
          ChargingSession.create!(kind: :wallbox, origin: :detection, started_at: at(8), ended_at: at(9, 30), kwh: 10)

          run

          expect(proposals.size).to eq(1)
        end
      end

      # The coordinates fall into neighboring buckets of the curves
      context 'when the car is away with the coordinates at different times' do
        before do
          write(:car_latitude_1, [[at(7) - 1.second, 50.0]])
          write(:car_longitude_1, [[at(7) + 1.second, 8.0]])
        end

        it 'keeps the position' do
          run

          expect(ChargingSession.proposals.first).to have_attributes(latitude: 50.0, longitude: 8.0)
        end
      end
    end
  end

  # A trip with two stops at chargers, and an earlier charge that the user
  # entered without an end
  context 'with two stops on a trip' do
    # The first stop, the second stop and the session of the day
    let!(:sessions) do
      [[at(10), at(10, 30)], [at(10, 45), at(11, 15)], [at(18), nil]].map do |started_at, ended_at|
        ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at:, ended_at:, kwh: 5, cost: 2)
      end
    end

    before do
      write(:car_battery_soc_1, [[at(6), 20], [at(7), 20], [at(8), 35], [at(9, 30), 30], [at(10), 30], [at(10, 30), 40], [at(10, 45), 41], [at(11, 15), 60], [at(13), 60]])
      write(:car_odometer_1, [[at(6), 1000], [at(10, 30), 1000], [at(10, 45), 1020]])
    end

    it 'gives each stop its rise, cut by the drive, and the day session the rise that is left' do
      run

      expect(sessions.map { [it.reload.soc_from, it.soc_to] }).to eq([[30, 40], [41, 60], [20, 35]])
    end
  end

  context 'with two charges within the margin' do
    before do
      write(:car_battery_soc_1, [[at(8), 17], [at(10), 17], [at(11), 59], [at(11, 50), 31], [at(12, 10), 75], [at(14), 75]])
      write(:car_odometer_1, [[at(8), 1000], [at(11), 1000], [at(11, 50), 1080], [at(14), 1080]])
      run
    end

    let(:first) { ChargingSession.proposals.order(:started_at).first }
    let(:second) { ChargingSession.proposals.order(:started_at).last }

    it 'proposes the first one again after the second one is accepted' do
      second.update!(cost: 9)

      expect { run }.not_to(change { proposals })
      expect(proposals.pluck(2..3)).to eq([[17.0, 59.0]])
    end

    it 'proposes the second one again after the first one is dismissed' do
      first.dismiss!
      run

      expect(proposals.pluck(2..3)).to eq([[31.0, 75.0]])
    end

    it 'keeps the first one and the rise of the second one, accepted with a time between both' do
      session = second
      session.update!(cost: 9, started_at: at(11, 20), ended_at: at(11, 45))
      run

      expect(session.reload).to have_attributes(soc_from: 31, soc_to: 75)
      expect(proposals.pluck(2..3)).to eq([[17.0, 59.0]])
    end

    it 'makes no second proposal of a charge that is entered beside its rise' do
      second.update!(cost: 9, started_at: at(12, 20), ended_at: at(12, 40))
      run

      expect(proposals.pluck(2..3)).to eq([[17.0, 59.0]])
    end
  end

  it 'gives an entered session without an end no state of charge on a day with two rises' do
    write(:car_battery_soc_1, [[at(8), 30], [at(9), 30], [at(10), 50], [at(12), 40], [at(13), 40], [at(14), 60], [at(16), 60]])
    session = ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(12), kwh: 20, cost: 9)

    run

    expect(session.reload.soc_from).to be_nil
  end

  it 'takes a small rise while the car reports a connection' do
    write(:car_battery_soc_1, [[at(8), 30], [at(10), 30], [at(11), 34], [at(13), 34]])
    write(:car_connected_1, [[at(9, 55), true], [at(11, 5), false]])

    run

    expect(proposals).to eq([[at(10), at(11), 30.0, 34.0, 2.0]])
  end

  it 'ignores a rise below 3 points also with a connection' do
    write(:car_battery_soc_1, [[at(8), 30], [at(10), 30], [at(11), 32], [at(13), 32]])
    write(:car_connected_1, [[at(9, 55), true]])

    run

    expect(proposals).to be_empty
  end

  it 'ignores a small rise' do
    write(:car_battery_soc_1, [[at(8), 30], [at(10), 30], [at(11), 34], [at(13), 34]])

    run

    expect(proposals).to be_empty
  end

  it 'ignores a reading of 0' do
    write(:car_battery_soc_1, [[at(8), 30], [at(10), 0], [at(11), 32], [at(13), 32]])

    run

    expect(proposals).to be_empty
  end

  it 'ignores a reading above 100' do
    write(:car_battery_soc_1, [[at(8), 30], [at(10), 101], [at(11), 110], [at(13), 110]])

    run

    expect(proposals).to be_empty
  end

  # The odometer reports the end of the drive late, in the first reading of
  # the charge
  it 'takes the rise of a step of a drive into the charge, but not its time' do
    write(:car_battery_soc_1, [[at(8), 50], [at(10), 46], [at(10, 30), 52], [at(11), 80], [at(13), 80]])
    write(:car_odometer_1, [[at(8), 1000], [at(10, 30), 1150]])

    run

    expect(proposals).to eq([[at(10, 30), at(11), 46.0, 80.0, 17.0]])
  end

  # The odometer reports the drive to the charger late, while the car
  # charges and reports a connection
  it 'keeps one charge when the odometer rises during the connection' do
    write(:car_battery_soc_1, [[at(8), 30], [at(10), 30], [at(10, 20), 36], [at(10, 40), 48], [at(11), 60], [at(13), 60]])
    write(:car_odometer_1, [[at(8), 1000], [at(10, 25), 1020]])
    write(:car_connected_1, [[at(9, 55), true], [at(11, 5), false]])

    run

    expect(proposals).to eq([[at(10), at(11), 30.0, 60.0, 15.0]])
  end

  # Readings every 20 minutes: the car drives to the charger and starts to
  # charge within one step, and ends to charge and drives away within another
  context 'with a step of a drive at each end of a charge' do
    before do
      write(:car_battery_soc_1, [[at(8), 36], [at(10, 40), 36], [at(11), 36], [at(11, 20), 45], [at(11, 40), 77], [at(12), 86], [at(14), 86]])
      write(:car_odometer_1, [[at(8), 1000], [at(11, 20), 1012], [at(11, 40), 1012], [at(12), 1020]])
    end

    it 'takes the rise of both steps' do
      run

      expect(proposals).to eq([[at(11, 20), at(11, 40), 36.0, 86.0, 25.0]])
    end

    it 'gives an entered session the full rise' do
      session = ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: at(11, 14), ended_at: at(11, 55), kwh: 30, cost: 15)

      run

      expect(session.reload).to have_attributes(soc_from: 36, soc_to: 86)
    end
  end

  # A step of an hour can hold a charge of its own before the drive
  it 'leaves out a long step of a drive' do
    write(:car_battery_soc_1, [[at(8), 40], [at(10), 11], [at(11), 37], [at(12), 84], [at(13), 99], [at(15), 99]])
    write(:car_odometer_1, [[at(8), 1000], [at(10), 1080], [at(11), 1096]])

    run

    expect(proposals).to eq([[at(11), at(13), 37.0, 99.0, 31.0]])
  end

  it 'makes no proposal from the rise of a drive alone' do
    write(:car_battery_soc_1, [[at(8), 40], [at(10), 40], [at(10, 30), 46], [at(10, 50), 46], [at(11, 10), 44], [at(13), 44]])
    write(:car_odometer_1, [[at(8), 1000], [at(10, 30), 1030]])

    run

    expect(proposals).to be_empty
  end

  context 'with a rise over midnight' do
    let(:dates) { [day, day + 1] }

    before { write(:car_battery_soc_1, [[at(22), 30], [at(23), 30], [at(1, date: day + 1), 80], [at(3, date: day + 1), 80]]) }

    it 'gives the rise to the day of its start' do
      run

      expect(proposals).to eq([[at(23), at(1, date: day + 1), 30.0, 80.0, 25.0]])
    end

    it 'gives the next day no second proposal' do
      described_class.new([day]).then { it.persist(it.call) }
      described_class.new([day + 1]).then { it.persist(it.call) }

      expect(proposals.size).to eq(1)
    end
  end

  # The form and set_offsite_session both save through the lookup
  describe '.refresh' do
    before do
      write(:car_battery_soc_1, [[at(8), 30], [at(10), 30], [at(10, 30), 50], [at(11), 70], [at(13), 70]])
      Summary.create!(date: day)
    end

    def save(session, **attributes)
      session.assign_attributes(attributes)
      ChargingSession::AddressLookup.new(session).save
    end

    def enter(**) = ChargingSession.new(kind: :offsite, origin: :user, car:, kwh: 20, cost: 9).tap { save(it, **) }

    it 'gives a new session the state of charge of its rise at once' do
      expect(enter(started_at: at(10, 5), ended_at: at(11))).to have_attributes(soc_from: 30, soc_to: 70)
    end

    it 'gives a session with a new time the state of charge of this time' do
      session = enter(started_at: at(16), ended_at: at(17))
      expect(session.soc_from).to be_nil

      save(session, started_at: at(10, 5), ended_at: at(11))

      expect(session).to have_attributes(soc_from: 30, soc_to: 70)
    end

    it 'gives the rise of the old day back as a proposal after a move to another day' do
      session = enter(started_at: at(10, 5), ended_at: at(11))

      save(session, started_at: at(10, date: day + 1), ended_at: at(11, date: day + 1))

      expect(session).to have_attributes(soc_from: nil, soc_to: nil)
      expect(proposals).to eq([[at(10), at(11), 30.0, 70.0, 20.0]])
    end

    it 'gives a session without its address the position of its rise' do
      write_position(at(7), 50.0, 8.0)
      address = 'DE-12345 Town, Main Street 1'
      session = enter(started_at: at(10, 5), ended_at: at(11), address:, address_of_position: address, latitude: 51.0, longitude: 7.0)

      save(session, address: nil)

      expect(session).to have_attributes(latitude: 50.0, longitude: 8.0)
    end

    it 'gives the rise of a deleted session back as a proposal' do
      session = enter(started_at: at(10, 5), ended_at: at(11))

      described_class.refresh(session.destroy)

      expect(proposals).to eq([[at(10), at(11), 30.0, 70.0, 20.0]])
    end

    it 'keeps the proposal of the day before beside a new session after midnight' do
      write(:car_battery_soc_1, [[at(21), 40], [at(22), 40], [at(23, 30), 70], [at(0, 5, date: day + 1), 60], [at(0, 40, date: day + 1), 90], [at(3, date: day + 1), 90]])
      write(:car_odometer_1, [[at(8), 1000], [at(23, 30), 1000], [at(0, 5, date: day + 1), 1040], [at(3, date: day + 1), 1040]])
      Summary.create!(date: day + 1)
      run
      expect(proposals.pluck(2..3)).to include([40.0, 70.0])

      session = enter(started_at: at(0, 10, date: day + 1), ended_at: at(0, 40, date: day + 1))

      expect(session).to have_attributes(soc_from: 60, soc_to: 90)
      expect(proposals.pluck(2..3)).to include([40.0, 70.0])
    end

    it 'leaves a day without a summary to its build' do
      Summary.delete_all

      expect(enter(started_at: at(10, 5), ended_at: at(11)).soc_from).to be_nil
    end
  end
end
