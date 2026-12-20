# == Schema Information
#
# Table name: cars
#
#  id               :integer          not null, primary key
#  active_from      :date             not null
#  active_until     :date
#  battery_kwh      :decimal(5, 1)
#  color            :string
#  combustion_tax   :decimal(8, 2)
#  fuel_consumption :decimal(4, 1)
#  fuel_type        :string
#  name             :string
#  short_name       :string           not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#
describe Car do
  describe 'validations' do
    it 'accepts the numbers up to the limit' do
      expect(described_class.new(id: Sensor::Cars::MAX)).to be_valid
      expect(described_class.new(id: Sensor::Cars::MAX + 1)).not_to be_valid
    end

    it 'accepts a hex code as color' do
      expect(described_class.new(id: 1, color: '#3B82F6')).to be_valid
      expect(described_class.new(id: 1, color: 'blue')).not_to be_valid
    end

    it 'accepts a positive battery capacity or none' do
      expect(described_class.new(id: 1, battery_kwh: 77.4)).to be_valid
      expect(described_class.new(id: 1, battery_kwh: nil)).to be_valid
      expect(described_class.new(id: 1, battery_kwh: 0)).not_to be_valid
    end

    it 'limits the short name' do
      expect(described_class.new(id: 1, short_name: 'a' * Car::SHORT_NAME_MAX)).to be_valid
      expect(described_class.new(id: 1, short_name: 'a' * (Car::SHORT_NAME_MAX + 1))).not_to be_valid
      expect(described_class.new(id: 1, short_name: ' ').short_name).to be_nil
    end

    it 'takes the number as short name of a new car, and then needs one' do
      car = described_class.create!(id: 2)

      expect(car.short_name).to eq('2')
      expect(car.update(short_name: '')).to be(false)
    end

    it 'needs a first day, the installation date by default' do
      car = described_class.new(id: 1)

      expect(car.active_from).to eq(Rails.configuration.x.installation_date)
      expect(described_class.new(id: 1, active_from: nil)).not_to be_valid
    end

    it 'refuses a last day before the first day' do
      car = described_class.new(id: 1, active_from: Date.new(2026, 5, 1), active_until: Date.new(2026, 4, 30))

      expect(car).not_to be_valid
      expect(car.errors[:active_until]).to be_present
    end

    it 'refuses a period that leaves an offsite session outside' do
      car = described_class.create!(id: 1)
      ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: Time.zone.local(2026, 3, 1, 12), kwh: 10, cost: 5)

      expect(car.update(active_from: Date.new(2026, 4, 1))).to be(false)
      expect(car.errors[:base]).to be_present
    end

    # Shortly after local midnight is the previous day in UTC
    it 'accepts a period that starts on the day of an offsite session' do
      car = described_class.create!(id: 1)
      ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: Time.zone.local(2026, 4, 1, 0, 30), kwh: 10, cost: 5)

      expect(car.update(active_from: Date.new(2026, 4, 1))).to be(true)
    end

    # The purchase comes before the car, so it can lie outside
    it 'refuses a period that leaves a payment outside, but not its purchase' do
      car = described_class.create!(id: 1)
      car.payments.create!(category: :purchase, date: Date.new(2026, 3, 1), amount: 30_000)
      car.payments.create!(category: :insurance, date: Date.new(2026, 5, 1), amount: 500)

      expect(car.update(active_from: Date.new(2026, 4, 1))).to be(true)
      expect(car.update(active_until: Date.new(2026, 4, 30))).to be(false)
      expect(car.errors[:base]).to eq(['The period leaves out 1 payment of the car.'])
    end

    it 'refuses a period that leaves the period of a bonus outside' do
      car = described_class.create!(id: 1)
      create_bonus(:car, Date.new(2026, 4, 1), 10, car:)

      expect(car.update(active_from: Date.new(2026, 4, 30))).to be(true)
      expect(car.update(active_from: Date.new(2026, 5, 1))).to be(false)
      expect(car.errors[:base]).to eq(['The period leaves out 1 bonus of the car.'])
    end

    it 'refuses a period without a first day' do
      car = described_class.create!(id: 1)
      ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: Time.zone.local(2026, 3, 1, 12), kwh: 10, cost: 5)

      expect(car.update(active_from: nil)).to be(false)
      expect(car.errors[:active_from]).to be_present
    end
  end

  it 'stays while it has a bonus' do
    car = described_class.create!(id: 1)
    car.payments.create!(category: 'insurance', date: Date.current, amount: 480)
    bonus = create_bonus(:car, Date.new(2026, 4, 1), 10, car:)

    expect(car.destroy).to be(false)
    expect(car.reload.payments.count).to eq(1)

    bonus.destroy!
    expect(car.reload.destroy).to be_truthy
  end

  describe '.names' do
    it 'reads the name and the short name of each car' do
      described_class.create!(id: 1, name: 'Model Y', short_name: 'MY')
      described_class.create!(id: 2)

      expect(described_class.names).to eq(1 => ['Model Y', 'MY'], 2 => [nil, '2'])
      expect(described_class.name_of(1)).to eq('Model Y')
      expect(described_class.name_of(2)).to be_nil
    end

    it 'clears the names after a write' do
      car = described_class.create!(id: 1, name: 'Model Y')
      described_class.names

      car.update!(name: 'Model 3')

      expect(described_class.name_of(1)).to eq('Model 3')
    end

    it 'has the default name of I18n for a car without a name' do
      expect(described_class.display_name_of(2)).to eq('Car 2')
    end

    it 'gives a visitor the default names, also as short name' do
      car = described_class.create!(id: 1, name: 'Model Y', short_name: 'MY')
      Current.car_names_hidden = true

      expect(car.display_name).to eq('Car 1')
      expect(car.short_name).to eq('Car 1')
    end

    it 'names a car without a name by its short name' do
      described_class.create!(id: 1, short_name: 'ZOE')

      expect(described_class.display_name_of(1)).to eq('ZOE')
    end

    # The short name of a new car is its number
    it 'has the default name for a car with the number as short name' do
      described_class.create!(id: 1)

      expect(described_class.given_name_of(1)).to be_nil
      expect(described_class.display_name_of(1)).to eq('Car 1')
    end

    it 'gives a visitor the default name in place of the short name' do
      car = described_class.create!(id: 1, short_name: 'ZOE')
      Current.car_names_hidden = true

      expect(car.display_name).to eq('Car 1')
    end
  end

  describe '#active_during?' do
    let(:car) { described_class.new(id: 1, active_from: Date.new(2026, 3, 10), active_until: Date.new(2026, 5, 20)) }

    it 'holds dates that touch the period' do
      expect(car.active_during?(Date.new(2026, 3, 1)..Date.new(2026, 3, 10))).to be(true)
      expect(car.active_during?(Date.new(2026, 5, 20)..Date.new(2026, 5, 31))).to be(true)
      expect(car.active_during?(Date.new(2026, 1, 1)..Date.new(2026, 12, 31))).to be(true)
    end

    it 'does not hold dates outside the period' do
      expect(car.active_during?(Date.new(2026, 3, 1)..Date.new(2026, 3, 9))).to be(false)
      expect(car.active_during?(Date.new(2026, 5, 21)..Date.new(2026, 5, 31))).to be(false)
    end
  end

  describe '#display_color' do
    it 'has the default color without a color of its own' do
      expect(described_class.new(id: 2).display_color).to eq(described_class::DEFAULT_COLOR)
      expect(described_class.new(id: 2, color: '#ff0000').display_color).to eq('#ff0000')
    end
  end

  describe 'a change of the period' do
    let(:car) { described_class.create!(id: 1) }
    let(:day) { Date.new(2026, 3, 15) }

    before do
      travel_to Date.new(2026, 9, 23).in_time_zone.change(hour: 12)
      ((day - 1)..(day + 1)).each do |date|
        Summary.create!(date:)
      end
      ChargingSession.create!(
        kind: :wallbox, origin: :detection, car:, started_at: day.in_time_zone.change(hour: 12), ended_at: day.in_time_zone.change(hour: 13), kwh: 10,
      )
    end

    it 'takes the car from each wallbox session outside the period' do
      car.update!(active_until: day - 1)

      expect(ChargingSession.sole.car_id).to be_nil
    end

    it 'gives the detection a session outside the period that the user assigned' do
      ChargingSession.sole.update_columns(assigned_manually: true) # rubocop:disable Rails/SkipsModelValidations

      car.update!(active_until: day - 1)

      expect(ChargingSession.sole).to have_attributes(car_id: nil, assigned_manually: false)
    end

    # Shortly after local midnight is the previous day in UTC
    it 'keeps the car of a session on the first day of the period' do
      ChargingSession.sole.update!(started_at: day.in_time_zone.change(hour: 0, min: 30))
      car.update!(active_from: day)

      expect(ChargingSession.sole.car_id).to eq(car.id)
    end

    it 'removes the summaries of the days between the old and the new bound' do
      car.update!(active_until: day)

      expect(Summary.pluck(:date)).to contain_exactly(day - 1)
    end

    it 'removes a proposal outside the period, but keeps it inside' do
      ChargingSession.insert_all!(
        [day - 1, day + 1].map { { kind: 'offsite', origin: 'detection', car_id: car.id, started_at: it.in_time_zone.change(hour: 10), soc_from: 30, soc_to: 70 } },
      )

      car.update!(active_until: day)

      expect(ChargingSession.proposals.map(&:date)).to eq([day - 1])
    end

    it 'takes the state of charge from a wallbox session outside the period' do
      ChargingSession.sole.update_columns(soc_from: 30, soc_to: 70) # rubocop:disable Rails/SkipsModelValidations

      car.update!(active_until: day - 1)

      expect(ChargingSession.sole).to have_attributes(soc_from: nil, soc_to: nil)
    end

    it 'allows a period that leaves out a proposal' do
      ChargingSession.insert!({ kind: 'offsite', origin: 'detection', car_id: car.id, started_at: (day + 1).in_time_zone.change(hour: 10) }) # rubocop:disable Rails/SkipsModelValidations

      expect(car.update(active_until: day)).to be(true)
    end
  end

  describe '.configured' do
    before { Sensor::Config.setup(ENV.to_h.merge('INFLUX_SENSOR_CAR_ODOMETER_3' => 'car3:odometer')) }

    after { Sensor::Config.setup(ENV) }

    # The test configuration has the state of charge of the first car
    it 'creates a car for each configured number without a car' do
      expect(described_class.configured.map(&:id)).to eq([1, 3])
    end

    it 'takes the number as short name of a new car' do
      expect(described_class.configured.map(&:short_name)).to eq(%w[1 3])
    end

    it 'starts a new car at the installation date' do
      expect(described_class.configured.map(&:active_from).uniq).to eq([Rails.configuration.x.installation_date])
    end

    it 'keeps an existing car' do
      described_class.create!(id: 3, name: 'Wartburg')

      expect { described_class.configured }.to change(described_class, :count).from(1).to(2)
      expect(described_class.find(3).name).to eq('Wartburg')
    end

    context 'with summaries and wallbox sessions' do
      let(:open_day) { Date.new(2026, 3, 10) }
      let(:assigned_day) { Date.new(2026, 3, 11) }
      let(:manual_day) { Date.new(2026, 3, 12) }

      before do
        described_class.create!(id: 1)
        [open_day, assigned_day, manual_day].each { Summary.create!(date: it, updated_at: Time.current) }
        wallbox_session(open_day)
        wallbox_session(assigned_day, car_id: 1)
        wallbox_session(manual_day, assigned_manually: true)
      end

      def wallbox_session(date, **)
        started_at = date.in_time_zone.change(hour: 12)
        ChargingSession.create!(kind: 'wallbox', origin: 'detection', started_at:, ended_at: started_at + 1.hour, kwh: 10, **)
      end

      # The summaries were built without the new car, so the next build
      # assigns the sessions without a car again
      it 'removes the summaries of the days with an open session when it creates a car' do
        described_class.configured

        expect(Summary.pluck(:date)).to contain_exactly(assigned_day, manual_day)
      end

      it 'keeps the summaries without a new car' do
        described_class.create!(id: 3)

        expect { described_class.configured }.not_to change(Summary, :count)
      end
    end

    it 'gives no car to a number without a configuration' do
      described_class.create!(id: 2)

      expect(described_class.configured.map(&:id)).to eq([1, 3])
    end

    # Before the migration of the table has run
    it 'has no car without the table' do
      allow(described_class).to receive(:table_exists?).and_return(false)

      expect(described_class.configured).to eq([])
      expect(described_class.count).to eq(0)
    end
  end

  describe '.sole_in_use' do
    before { Sensor::Config.setup(ENV.to_h.merge('INFLUX_SENSOR_CAR_ODOMETER_3' => 'car3:odometer')) }

    after { Sensor::Config.setup(ENV) }

    it 'is nil with more than one car in use' do
      expect(described_class.sole_in_use).to be_nil
    end

    it 'is the one car in use today' do
      described_class.create!(id: 3, active_from: 1.week.from_now.to_date)

      expect(described_class.sole_in_use.id).to eq(1)
    end

    it 'is nil without a car in use today' do
      described_class.create!(id: 1, active_until: 1.day.ago.to_date)
      described_class.create!(id: 3, active_from: 1.week.from_now.to_date)

      expect(described_class.sole_in_use).to be_nil
    end
  end
end
