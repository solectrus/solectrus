# == Schema Information
#
# Table name: charging_sessions
#
#  id                :bigint           not null, primary key
#  address           :string
#  address_not_found :boolean          default(FALSE), not null
#  assigned_manually :boolean          default(FALSE), not null
#  cost              :decimal(10, 2)
#  cost_grid         :decimal(10, 2)
#  dismissed         :boolean          default(FALSE), not null
#  ended_at          :datetime
#  guest             :boolean          default(FALSE), not null
#  kind              :string           not null
#  kwh               :decimal(10, 3)
#  kwh_grid          :decimal(10, 3)
#  kwh_grid_tiers    :jsonb            not null
#  kwh_tiers         :jsonb            not null
#  latitude          :float
#  longitude         :float
#  note              :text
#  origin            :string           not null
#  power_type        :string
#  provider          :string
#  soc_from          :decimal(4, 1)
#  soc_to            :decimal(4, 1)
#  started_at        :datetime         not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  car_id            :integer
#  evse_id           :string
#
# Indexes
#
#  index_charging_sessions_on_car_id_and_started_at  (car_id,started_at)
#  index_charging_sessions_on_kind_and_started_at    (kind,started_at)
#  index_charging_sessions_on_wallbox_start          (started_at) UNIQUE WHERE (((kind)::text = 'wallbox'::text) AND ((origin)::text = 'detection'::text))
#
# Foreign Keys
#
#  charging_sessions_car_id_fkey  (car_id => cars.id)
#
describe ChargingSession do
  let(:car) { Car.create!(id: 1) }

  describe 'validations' do
    context 'when offsite' do
      subject(:session) { described_class.offsite.new(origin: :user, car:, started_at: Time.current, kwh: 10, cost: 5) }

      it { is_expected.to validate_presence_of(:cost) }
      it { is_expected.to validate_presence_of(:car) }
      it { is_expected.to validate_numericality_of(:kwh).is_greater_than(0).allow_nil }

      it 'requires non-negative cost' do
        expect(session).to validate_numericality_of(:cost).is_greater_than_or_equal_to(0).allow_nil
      end

      it 'names a blank energy and a blank cost once each' do
        session.assign_attributes(kwh: nil, cost: nil)

        expect(session).not_to be_valid
        expect(session.errors.details.slice(:kwh, :cost)).to eq(kwh: [{ error: :blank }], cost: [{ error: :blank }])
      end

      it 'is no guest charge' do
        session.guest = true

        expect(session).not_to be_valid
        expect(session.errors[:guest]).to be_present
      end

      it 'starts in the past' do
        session.started_at = 1.minute.from_now

        expect(session).not_to be_valid
        expect(session.errors.details[:started_at]).to include(error: :in_future)
      end

      it 'ends in the past' do
        session.ended_at = 1.minute.from_now

        expect(session).not_to be_valid
        expect(session.errors.details[:ended_at]).to include(error: :in_future)
      end

      it 'ends after its start' do
        session.ended_at = session.started_at

        expect(session).not_to be_valid
        expect(session.errors.details[:ended_at]).to include(error: :not_after_start)
      end

      # A session of the past stays valid, also when it is saved again
      it 'keeps a time that does not change' do
        session.save!
        session.update_columns(started_at: 1.hour.from_now, ended_at: 2.hours.from_now) # rubocop:disable Rails/SkipsModelValidations

        expect(session.reload).to be_valid
      end

      describe 'the EVSE ID' do
        it 'takes the IDs that the stations show' do
          expect(session).to allow_values(
            'DE*ABC*E123456',
            'DEABCE123456',
            'DE*384*E*154450CS0001*3',
            '+49*810*000*438',
            '04003584',
            nil,
          ).for(:evse_id)
        end

        it 'refuses other characters and a long ID' do
          expect(session).not_to allow_values('DE ABC E1', 'DE*ÖKO*E1', 'DE/ABC/E1', 'A' * 49).for(:evse_id)
        end

        it 'strips and upcases the ID' do
          session.evse_id = ' de*abc*e123456 '

          expect(session.evse_id).to eq('DE*ABC*E123456')
        end

        it 'stores a blank ID as nil' do
          session.evse_id = ' '

          expect(session.evse_id).to be_nil
        end
      end

      it 'strips the address and stores a blank one as nil' do
        session.address = ' Main Street 1, Springfield '
        expect(session.address).to eq('Main Street 1, Springfield')

        session.address = ' '
        expect(session.address).to be_nil
      end

      describe 'the period of the car' do
        let(:last_day) { 3.days.ago.to_date }

        before { car.update!(active_until: last_day) }

        it 'takes a session in the period' do
          session.assign_attributes(started_at: last_day.in_time_zone.change(hour: 20), ended_at: last_day.in_time_zone.change(hour: 22))

          expect(session).to be_valid
        end

        it 'refuses a session that ends after the period' do
          session.assign_attributes(started_at: last_day.in_time_zone.change(hour: 22), ended_at: (last_day + 1).in_time_zone.change(hour: 2))

          expect(session).not_to be_valid
          expect(session.errors[:car_id]).to be_present
        end

        it 'checks a change of the end alone' do
          session.update!(started_at: last_day.in_time_zone.change(hour: 20), ended_at: last_day.in_time_zone.change(hour: 22))

          expect(session.update(ended_at: (last_day + 1).in_time_zone.change(hour: 2))).to be(false)
        end
      end

      describe 'a session entered twice' do
        let(:start) { 2.days.ago.change(hour: 11) }

        def offsite(started_at, ended_at = nil, **)
          described_class.offsite.new(origin: :user, car:, started_at:, ended_at:, kwh: 10, cost: 5, **)
        end

        before { offsite(start, start + 1.hour).save! }

        it 'refuses a session of the car in the same time' do
          session = offsite(start + 30.minutes, start + 2.hours)

          expect(session).not_to be_valid
          expect(session.errors[:started_at]).to be_present
        end

        it 'refuses a session with the same start and without an end' do
          described_class.offsite.update_all(ended_at: nil) # rubocop:disable Rails/SkipsModelValidations

          expect(offsite(start)).not_to be_valid
        end

        it 'takes a session right after it' do
          expect(offsite(start + 1.hour, start + 2.hours)).to be_valid
        end

        it 'takes a session of another car in the same time' do
          expect(offsite(start, start + 1.hour, car: Car.create!(id: 2))).to be_valid
        end

        it 'ignores a proposal and a dismissed session' do
          described_class.offsite.update_all(origin: 'detection', assigned_manually: false) # rubocop:disable Rails/SkipsModelValidations
          expect(offsite(start, start + 1.hour)).to be_valid

          described_class.offsite.update_all(assigned_manually: true, dismissed: true) # rubocop:disable Rails/SkipsModelValidations
          expect(offsite(start, start + 1.hour)).to be_valid
        end

        it 'takes a change of the note of an existing twin' do
          twin = offsite(start, start + 1.hour)
          twin.save!(validate: false)

          expect(twin.update(note: 'Invoice')).to be(true)
        end
      end
    end

    context 'when wallbox' do
      subject(:session) do
        described_class.wallbox.new(started_at: 1.hour.ago, ended_at: Time.current, kwh: 10)
      end

      it { is_expected.to validate_presence_of(:ended_at) }

      it 'is valid without cost and without a car' do
        expect(session).to be_valid
      end

      it 'is a guest charge only without a car' do
        session.assign_attributes(guest: true, car:)

        expect(session).not_to be_valid
        expect(session.errors[:guest]).to be_present
      end

      it 'refuses a car outside its period' do
        car.update!(active_until: 2.days.ago.to_date)
        session.car = car

        expect(session).not_to be_valid
        expect(session.errors[:car_id]).to be_present
      end
    end
  end

  describe 'assigned_manually' do
    let(:started_at) { 1.day.ago }

    def wallbox(**) = described_class.create!(kind: :wallbox, origin: :detection, started_at:, ended_at: started_at + 1.hour, kwh: 5, **)

    it 'is false for a session of the detection' do
      expect(wallbox(car:)).not_to be_assigned_manually
    end

    it 'is true for an offsite session and a guest charge' do
      expect(described_class.create!(kind: :offsite, origin: :user, car:, started_at:, kwh: 5, cost: 2)).to be_assigned_manually
      expect(wallbox(guest: true)).to be_assigned_manually
    end

    it 'becomes true when the car changes' do
      session = wallbox

      session.update!(car:)

      expect(session).to be_assigned_manually
    end

    it 'stays false when only the note changes' do
      session = wallbox(car:)

      session.update!(note: 'Trip')

      expect(session).not_to be_assigned_manually
    end
  end

  describe 'origin' do
    let(:started_at) { 1.day.ago }

    it 'has no default' do
      expect { described_class.create!(kind: :offsite, car:, started_at:, kwh: 5, cost: 2) }
        .to raise_error(ActiveRecord::NotNullViolation)
    end

    it 'refuses the user for a wallbox session' do
      expect { described_class.create!(kind: :wallbox, origin: :user, started_at:, ended_at: started_at + 1.hour, kwh: 5) }
        .to raise_error(ActiveRecord::CheckViolation)
    end
  end

  describe '#state' do
    it 'names the three states of a wallbox session' do
      expect(described_class.new(car:).state).to eq(:car)
      expect(described_class.new(guest: true).state).to eq(:guest)
      expect(described_class.new.state).to eq(:unassigned)
    end
  end

  describe '#holder' do
    it 'reads and writes the three states as one value' do
      session = described_class.new(car:)
      expect(session.holder).to eq('1')

      session.holder = described_class::GUEST
      expect(session).to have_attributes(guest: true, car_id: nil, holder: described_class::GUEST)

      session.holder = ''
      expect(session).to have_attributes(guest: false, car_id: nil, holder: '')

      session.holder = '1'
      expect(session).to have_attributes(guest: false, car_id: 1)
    end
  end

  describe '#destroy' do
    it 'keeps a wallbox session, which the detection writes again' do
      session = described_class.create!(kind: :wallbox, origin: :detection, started_at: 1.day.ago, ended_at: 1.day.ago + 1.hour, kwh: 7)

      expect(session.destroy).to be(false)
      expect(described_class.exists?(session.id)).to be(true)
    end

    it 'removes an offsite session' do
      session = described_class.create!(kind: :offsite, origin: :user, car:, started_at: 1.day.ago, kwh: 7, cost: 3)

      expect(session.destroy).to be_truthy
      expect(described_class.exists?(session.id)).to be(false)
    end
  end

  describe '#kwh_pv' do
    it 'is the rest of a wallbox session with a grid share' do
      expect(described_class.wallbox.new(kwh: 10, kwh_grid: 4).kwh_pv).to eq(6)
    end

    it 'is nil for a wallbox session without a grid share' do
      expect(described_class.wallbox.new(kwh: 10).kwh_pv).to be_nil
    end

    it 'is zero for an offsite session' do
      expect(described_class.offsite.new(kwh: 10).kwh_pv).to eq(0)
    end
  end

  describe '#pv_percent' do
    it 'rounds the PV share to whole percent' do
      expect(described_class.wallbox.new(kwh: 3, kwh_grid: 1).pv_percent).to eq(67)
    end

    it 'has none without a grid share' do
      expect(described_class.wallbox.new(kwh: 3).pv_percent).to be_nil
    end
  end

  describe '.mark_ongoing' do
    let(:now) { Time.zone.local(2026, 10, 12, 12, 40) }
    let!(:earlier) do
      described_class.create!(kind: :wallbox, origin: :detection, started_at: now - 5.hours, ended_at: now - 4.hours, kwh: 5)
    end
    let!(:latest) do
      described_class.create!(kind: :wallbox, origin: :detection, started_at: ended_at - 15.minutes, ended_at:, kwh: 2)
    end
    let(:ended_at) { now - 5.minutes }

    # The latest build of today ran 5 minutes ago
    def mark(wallbox_power:, built_at: now - 5.minutes)
      Summary.create!(date: now.to_date, updated_at: built_at) if built_at
      data = Sensor::Data::Single.new({ wallbox_power: }, timeframe: Timeframe.now, times: { wallbox_power: now })
      allow(Sensor::Query::Latest).to receive(:new).and_return(instance_double(Sensor::Query::Latest, call: data))

      described_class.wallbox.joined.order(started_at: :desc).to_a.tap { described_class.mark_ongoing(it) }.map(&:ongoing?)
    end

    before { travel_to(now) }

    it 'marks the latest session while the wallbox charges' do
      expect(mark(wallbox_power: 5_600)).to eq([true, false])
    end

    it 'marks no session when the wallbox charges no more' do
      expect(mark(wallbox_power: 0)).to eq([false, false])
    end

    it 'marks no session without a build of today' do
      expect(mark(wallbox_power: 5_600, built_at: nil)).to eq([false, false])
    end

    # The wallbox charges again, but the build has not seen it yet
    context 'when the latest session ended long before the build' do
      let(:ended_at) { now - 40.minutes }

      it { expect(mark(wallbox_power: 5_600)).to eq([false, false]) }
    end

    it 'asks for no power without the latest session' do
      allow(Sensor::Query::Latest).to receive(:new)
      described_class.mark_ongoing([earlier])

      expect(Sensor::Query::Latest).not_to have_received(:new)
    end

    it 'has no loss while ongoing' do
      latest.assign_attributes(car:, soc_from: 20, soc_to: 60, ongoing: true)
      car.update!(battery_kwh: 50)

      expect(latest.loss).to be_nil
    end
  end

  describe '.kwh_per_percent' do
    subject(:kwh_per_percent) { described_class.kwh_per_percent([car], max_date: Date.current)[car.id] }

    let(:start) { 30.days.ago }

    def wallbox(day, kwh, soc_from: 30, soc_to: 50)
      started_at = start + day.days
      described_class.create!(kind: :wallbox, origin: :detection, car:, started_at:, ended_at: started_at + 1.hour, kwh:, soc_from:, soc_to:)
    end

    def offsite(day, kwh) = described_class.create!(kind: :offsite, origin: :user, car:, started_at: start + day.days, kwh:, cost: 5, soc_from: 30, soc_to: 50)

    # A rise of 20 percentage points: 0.55, 0.575, 0.6, 0.625 kWh per percent
    before { [11, 11.5, 12, 12.5].each_with_index { |kwh, day| wallbox(day, kwh) } }

    it 'has none with fewer than five sessions' do
      expect(kwh_per_percent).to be_nil
    end

    it 'takes the median of the sessions' do
      wallbox(5, 13)

      expect(kwh_per_percent).to eq(0.6)
    end

    it 'leaves out the sessions after the last day' do
      wallbox(5, 13)
      max_date = (start + 4.days).to_date

      expect(described_class.kwh_per_percent([car], max_date:)).to eq(car.id => nil)
      expect(described_class.kwh_per_percent([car], max_date: max_date + 1)).to eq(car.id => 0.6)
    end

    # The state of charge has whole percents
    it 'leaves out a small rise' do
      wallbox(5, 2, soc_from: 40, soc_to: 50)

      expect(kwh_per_percent).to be_nil
    end

    it 'counts an entered offsite session' do
      offsite(5, 13)

      expect(kwh_per_percent).to eq(0.6)
    end

    # 20 percentage points of 50 kWh, without a loss
    it 'leaves out an offsite session with the estimate of its rise as its energy' do
      car.update!(battery_kwh: 50)
      offsite(5, 10)

      expect(kwh_per_percent).to be_nil
    end
  end

  describe '.list_for' do
    # A fixed day within a year, so the recent sessions are in the current year
    before { travel_to Time.zone.local(2026, 10, 13, 12) }

    let!(:recent_offsite) { described_class.create!(kind: :offsite, origin: :user, car:, started_at: 2.days.ago, kwh: 10, cost: 5) }
    let!(:old_offsite) { described_class.create!(kind: :offsite, origin: :user, car:, started_at: 2.years.ago, kwh: 20, cost: 10) }
    let!(:guest) do
      described_class.create!(kind: :wallbox, origin: :detection, guest: true, started_at: 1.day.ago, ended_at: 1.day.ago + 1.hour, kwh: 7)
    end
    let!(:open_task) do
      described_class.create!(kind: :wallbox, origin: :detection, started_at: 3.days.ago, ended_at: 3.days.ago + 1.hour, kwh: 5)
    end

    it 'scopes by kind and orders by started_at desc when timeframe is nil' do
      expect(described_class.list_for(:offsite)).to eq([recent_offsite, old_offsite])
    end

    it 'returns all matching sessions for timeframe all' do
      expect(described_class.list_for(:offsite, timeframe: Timeframe.new('all'))).to eq([recent_offsite, old_offsite])
    end

    it 'filters by timeframe range when not all' do
      expect(described_class.list_for(:offsite, timeframe: Timeframe.new(Date.current.strftime('%Y'))))
        .to eq([recent_offsite])
    end

    it 'filters by car and guest' do
      expect(described_class.list_for(:offsite, filter: 1)).to eq([recent_offsite, old_offsite])
      expect(described_class.list_for(:wallbox, filter: :guest)).to eq([guest])
    end

    # The list holds the sessions that count, and for the admin the open tasks
    it 'adds the open tasks' do
      described_class.insert!({ kind: 'offsite', origin: 'detection', car_id: car.id, started_at: 1.day.ago }) # rubocop:disable Rails/SkipsModelValidations

      expect(described_class.list_for(:wallbox)).not_to include(open_task)
      expect(described_class.list_for(:wallbox, open: true)).to include(open_task)
      expect(described_class.list_for(:offsite)).not_to include(described_class.proposals.sole)
      expect(described_class.list_for(:offsite, open: true)).to include(described_class.proposals.sole)
    end

    it 'lists two sessions with the same start as two rows' do
      twin_id = described_class.insert!( # rubocop:disable Rails/SkipsModelValidations
        { kind: 'offsite', origin: 'user', assigned_manually: true, car_id: car.id, started_at: recent_offsite.started_at, kwh: 10, cost: 4 },
      ).rows.sole.first

      expect(described_class.list_for(:offsite).map(&:id)).to contain_exactly(recent_offsite.id, twin_id, old_offsite.id)
    end
  end

  describe '.sums' do
    before do
      described_class.create!(kind: :offsite, origin: :user, car:, started_at: 1.day.ago, kwh: 10, cost: 5.5)
      described_class.create!(
        kind: :wallbox, origin: :detection, car:, started_at: 2.days.ago, ended_at: 2.days.ago + 1.hour, kwh: 15, kwh_grid: 5, cost: 2.5,
      )
      described_class.create!(kind: :wallbox, origin: :detection, car:, started_at: 3.days.ago, ended_at: 3.days.ago + 1.hour, kwh: 7)
    end

    it 'sums the energy and the cost, and counts the sessions without a cost or a split' do
      expect(described_class.sums).to have_attributes(kwh: 32.0, kwh_grid: 5.0, cost: 8.0, count: 3, rows: 3, uncosted: 1, kwh_unsplit: 7.0)
    end

    it 'keeps the PV share of the split sessions beside a session without a split' do
      expect(described_class.wallbox.sums).to have_attributes(kwh_pv: 10.0, wallbox_parts: %i[pv grid wallbox])
    end

    it 'has only the parts that the sessions have' do
      expect(described_class.wallbox.where.not(kwh_grid: nil).sums.wallbox_parts).to eq(%i[pv grid])
      expect(described_class.wallbox.where(kwh_grid: nil).sums).to have_attributes(kwh_pv: 0.0, wallbox_parts: %i[wallbox])
    end
  end

  describe '.sums with a dynamic price' do
    before { Price.create!(name: :electricity, starts_at: '2026-01-01', dynamic: true) }

    def wallbox(kwh:, money:)
      start = Time.zone.local(2026, 1, 15, 12) + described_class.count.hours
      described_class.create!(
        kind: :wallbox, origin: :detection, car:, started_at: start, ended_at: start + 30.minutes, kwh:, kwh_tiers: money ? { sum_dynamic: money } : {},
      )
    end

    it 'sums the money only while each session with energy has it' do
      wallbox(kwh: 10, money: 1.5)
      wallbox(kwh: 2, money: 0.5)

      expect(described_class.sums.kwh_tiers).to eq(sum_dynamic: 2.0)

      wallbox(kwh: 5, money: nil)

      expect(described_class.sums.kwh_tiers).to eq({})
    end

    it 'keeps a money of zero' do
      wallbox(kwh: 4, money: 0)

      expect(described_class.sums.kwh_tiers).to eq(sum_dynamic: 0.0)
    end
  end

  describe '.daily_sums' do
    def wallbox(start, kwh:, kwh_grid: nil, cost: nil, cost_grid: nil)
      described_class.create!(kind: :wallbox, origin: :detection, car:, started_at: start, ended_at: start + 1.hour, kwh:, kwh_grid:, cost:, cost_grid:)
    end

    before do
      wallbox(Time.zone.local(2026, 1, 15, 12), kwh: 10, kwh_grid: 2, cost: 1.4, cost_grid: 0.6)
      wallbox(Time.zone.local(2026, 1, 15, 18), kwh: 3)
      described_class.create!(kind: :offsite, origin: :user, car:, started_at: Time.zone.local(2026, 1, 15, 20), kwh: 5, cost: 3)
    end

    it 'sums the sessions of each car, guest mark, day and kind' do
      day = Date.new(2026, 1, 15)

      expect(described_class.daily_sums).to eq(
        [car.id, false, day, 'wallbox'] =>
          ChargingSession::Sums.new(count: 2, rows: 2, kwh: 13.0, kwh_grid: 2.0, cost: 1.4, cost_grid: 0.6, uncosted: 1, kwh_unsplit: 3.0, cost_unsplit: 0.0),
        [car.id, false, day, 'offsite'] =>
          ChargingSession::Sums.new(count: 1, rows: 1, kwh: 5.0, kwh_grid: 0.0, cost: 3.0, cost_grid: 0.0, uncosted: 0, kwh_unsplit: 0.0, cost_unsplit: 0.0),
      )
    end

    # In UTC, this start is on the day before its local date
    it 'groups by the local date of the start, like #date' do
      session = wallbox(Time.zone.local(2026, 1, 16, 0, 30), kwh: 1)

      expect(session.started_at.utc.to_date).to eq(Date.new(2026, 1, 15))
      expect(described_class.wallbox.daily_sums.transform_keys { it[2] }.transform_values(&:kwh)).to eq(
        Date.new(2026, 1, 15) => 13.0,
        session.date => 1.0,
      )
    end
  end

  describe 'a charge over midnight' do
    let(:midnight) { Time.zone.local(2026, 1, 16) }

    # The detection cuts the charge at midnight (see Detection::Periods)
    let!(:evening) do
      described_class.create!(
        kind: :wallbox,
        origin: :detection,
        car:,
        started_at: midnight - 2.hours,
        ended_at: midnight - 1.second,
        kwh: 10,
        kwh_grid: 2,
        cost: 2,
        note: 'Trip',
      )
    end
    let!(:morning) do
      described_class.create!(kind: :wallbox, origin: :detection, car:, started_at: midnight, ended_at: midnight + 3.hours, kwh: 15, kwh_grid: 3, cost: 3)
    end

    it 'is one charge in the list' do
      charge = described_class.list_for(:wallbox).sole

      expect(charge).to have_attributes(
        id: evening.id,
        part_ids: [evening.id, morning.id],
        started_at: evening.started_at,
        ended_at: morning.ended_at,
        kwh: 25,
        kwh_grid: 5,
        cost: 5,
        note: 'Trip',
        car_id: car.id,
      )
    end

    it 'has no cost when a part has none' do
      morning.update!(cost: nil)

      expect(described_class.list_for(:wallbox).sole.cost).to be_nil
    end

    it 'counts once, and keeps the energy on each day' do
      expect(described_class.sums).to have_attributes(count: 1, rows: 2, kwh: 25.0)
      expect(described_class.daily_sums.transform_keys { it[2] }.transform_values { [it.count, it.kwh] }).to eq(
        Date.new(2026, 1, 15) => [1, 10.0],
        Date.new(2026, 1, 16) => [0, 15.0],
      )
    end

    it 'shows the part of a timeframe without the part before it' do
      charges = described_class.list_for(:wallbox, timeframe: Timeframe.new('2026-01-16'))

      expect(charges.map(&:part_ids)).to eq([[morning.id]])
      expect(described_class.on_dates(Date.new(2026, 1, 16)..Date.new(2026, 1, 16)).sums).to have_attributes(count: 1, rows: 1)
    end

    it 'joins no sessions of two holders' do
      morning.update!(car_id: nil, guest: true)

      expect(described_class.list_for(:wallbox).map(&:part_ids)).to eq([[morning.id], [evening.id]])
    end

    it 'joins no sessions with a gap that ends a period' do
      morning.update!(started_at: midnight + 20.minutes)

      expect(described_class.sums).to have_attributes(count: 2, rows: 2)
    end

    it 'joins a gap over midnight that does not end a period' do
      evening.update!(ended_at: midnight - 10.minutes)
      morning.update!(started_at: midnight + 4.minutes)

      expect(described_class.sums).to have_attributes(count: 1, rows: 2)
    end

    # The detection stores the readings at the edges, within their buckets.
    # The buckets lie 15 minutes apart, from 23:50 to 00:05.
    it 'joins a gap between the buckets of the edges that does not end a period' do
      evening.update!(ended_at: midnight - 13.minutes - 30.seconds)
      morning.update!(started_at: midnight + 8.minutes + 20.seconds)

      expect(described_class.sums).to have_attributes(count: 1, rows: 2)
    end

    it 'joins no sessions of one day' do
      evening.update!(ended_at: midnight - 1.hour)
      morning.update!(started_at: midnight - 50.minutes, ended_at: midnight - 30.minutes)

      expect(described_class.sums).to have_attributes(count: 2, rows: 2)
    end

    describe '#update_parts' do
      it 'changes each part, and keeps the note at the head' do
        charge = morning.charge

        expect(charge.update_parts(car_id: nil, guest: true, note: 'Visitor')).to be(true)
        expect(evening.reload).to have_attributes(guest: true, car_id: nil, assigned_manually: true, note: 'Visitor')
        expect(morning.reload).to have_attributes(guest: true, car_id: nil, assigned_manually: true, note: nil)
      end

      it 'changes no part when one part is invalid' do
        other = Car.create!(id: 2, active_until: Date.new(2026, 1, 15))
        charge = evening.charge

        expect(charge.update_parts(car_id: other.id)).to be(false)
        expect(charge.errors[:car_id]).to be_present
        expect([evening.reload.car_id, morning.reload.car_id]).to eq([car.id, car.id])
      end
    end
  end

  describe 'a proposal' do
    let(:day) { Date.new(2026, 6, 15) }

    def at(hour) = day.in_time_zone.change(hour:)

    # The build writes a proposal without the model (see OffsiteDetection)
    def proposal(from = at(10), to = at(11), **)
      described_class.insert!({ kind: 'offsite', origin: 'detection', car_id: car.id, started_at: from, ended_at: to, soc_from: 30, soc_to: 70, kwh: 20, ** }) # rubocop:disable Rails/SkipsModelValidations
      described_class.find_by!(started_at: from)
    end

    it 'is open and does not count' do
      session = proposal

      expect(session).to be_proposal
      expect(described_class.proposals).to eq([session])
      expect(described_class.effective).to be_empty
    end

    it 'is no new session that the user enters' do
      expect(described_class.new(kind: 'offsite', car:)).not_to be_proposal
    end

    it 'shows in the list of the admin, but not in its sums' do
      proposal

      expect(described_class.list_for(:offsite, open: true).size).to eq(1)
      expect(described_class.list_for(:offsite).reorder(nil).sums.count).to eq(0)
    end

    it 'is accepted with a save, which needs the cost' do
      session = proposal

      expect(session.update(note: 'Trip')).to be(false)
      expect(session.update(cost: 9)).to be(true)
      expect(session.reload).to have_attributes(assigned_manually: true, proposal?: false, origin: 'detection')
      expect(described_class.effective).to eq([session])
    end

    it 'is dismissed without energy and cost' do
      session = proposal(kwh: nil)

      session.dismiss!

      expect(session.reload).to have_attributes(dismissed: true, assigned_manually: true)
      expect(described_class.effective).to be_empty
      expect(described_class.list_for(:offsite)).to be_empty
    end

    it 'goes when the user enters the same charge' do
      proposal

      described_class.create!(kind: :offsite, origin: :user, car:, started_at: at(11) + 30.minutes, ended_at: at(12), kwh: 20, cost: 9)

      expect(described_class.proposals).to be_empty
    end

    it 'stays when the user accepts another one within the margin' do
      other = proposal
      session = proposal(at(11) + 55.minutes, at(12) + 15.minutes, soc_from: 31, soc_to: 75)

      session.update!(cost: 9)
      session.update!(note: 'Trip')

      expect(described_class.proposals).to eq([other])
    end

    it 'goes when the user accepts another one with a time that reaches into it' do
      proposal
      session = proposal(at(11) + 55.minutes, at(12) + 15.minutes, soc_from: 31, soc_to: 75)

      session.update!(cost: 9, started_at: at(10) + 30.minutes)

      expect(described_class.proposals).to be_empty
    end

    it 'stays when the user enters a charge at another time' do
      proposal

      described_class.create!(kind: :offsite, origin: :user, car:, started_at: at(18), ended_at: at(19), kwh: 20, cost: 9)

      expect(described_class.proposals.count).to eq(1)
    end

    it 'gets a new estimate with the capacity of the car' do
      session = proposal(kwh: nil)

      car.update!(battery_kwh: 60)

      expect(session.reload.kwh).to eq(24)
    end
  end

  describe '#blocked_period' do
    let(:start) { Time.zone.local(2026, 6, 15, 10) }

    it 'adds the margin around a session with an end' do
      session = described_class.new(kind: :offsite, started_at: start, ended_at: start + 1.hour)

      expect(session.blocked_period).to eq((start - 1.hour)...(start + 2.hours))
    end

    it 'blocks the whole day of a session without an end' do
      session = described_class.new(kind: :offsite, started_at: start)

      expect(session.blocked_period).to eq(start.beginning_of_day...(start.beginning_of_day + 1.day))
    end
  end

  describe 'the state of charge' do
    let(:session) do
      described_class.create!(kind: :wallbox, origin: :detection, car:, started_at: 1.day.ago, ended_at: 1.day.ago + 2.hours, kwh: 22, soc_from: 30, soc_to: 70)
    end

    it 'goes with a change of the car' do
      session.update!(holder: ChargingSession::GUEST)

      expect(session.reload).to have_attributes(soc_from: nil, soc_to: nil)
    end

    it 'goes with a change of the car of an offsite session' do
      other_car = Car.create!(id: 2)
      offsite = described_class.create!(kind: :offsite, origin: :user, car:, started_at: 1.day.ago, kwh: 10, cost: 5, soc_from: 30, soc_to: 50)

      offsite.update!(car: other_car)

      expect(offsite.reload).to have_attributes(soc_from: nil, soc_to: nil)
    end

    it 'stays with a change of the note' do
      session.update!(note: 'Trip')

      expect(session.reload).to have_attributes(soc_from: 30, soc_to: 70)
    end

    describe '#loss' do
      it 'needs the capacity of the car' do
        expect(session.loss).to be_nil
      end

      it 'gives the share of the energy that did not reach the battery' do
        car.update!(battery_kwh: 50)

        # 40 % of 50 kWh = 20 kWh of 22 kWh
        expect(session.reload.loss).to be_within(0.001).of(1 - (20.0 / 22))
      end

      it 'needs a rise of 20 points' do
        car.update!(battery_kwh: 50)
        session.update!(soc_to: 45)

        expect(session.reload.loss).to be_nil
      end

      it 'is nil for a rise above the energy' do
        car.update!(battery_kwh: 50)
        session.update!(kwh: 18)

        # 40 % of 50 kWh = 20 kWh of 18 kWh
        expect(session.reload.loss).to be_nil
      end

      it 'is nil for a rise that contradicts the energy' do
        car.update!(battery_kwh: 50)
        session.update!(kwh: 8)

        expect(session.reload.loss).to be_nil
      end
    end

    describe '#soc_above_energy?' do
      before { car.update!(battery_kwh: 50) }

      it 'is false for a rise that fits the energy' do
        expect(session.reload).not_to be_soc_above_energy
      end

      # 40 % of 50 kWh = 20 kWh of 18 kWh, and still 19 kWh at 38 %
      it 'is true for a rise above the energy' do
        session.update!(kwh: 18)

        expect(session.reload).to be_soc_above_energy
      end

      # 40 % of 50 kWh = 20 kWh of 19.8 kWh, but only 19 kWh at 38 %
      it 'is false for a rise within the whole percents of its ends' do
        session.update!(kwh: 19.8)

        expect(session.reload).not_to be_soc_above_energy
      end

      it 'is false for a rise that contradicts the energy' do
        session.update!(kwh: 8)

        expect(session.reload).not_to be_soc_above_energy
      end
    end

    describe '#soc_mismatch?' do
      before { car.update!(battery_kwh: 50) }

      it 'is false for a rise that fits the energy' do
        expect(session.reload).not_to be_soc_mismatch
      end

      # 40 % of 50 kWh = 20 kWh of 26 kWh is a loss of 23 %, normal at a
      # slow charge
      it 'is false for a high loss' do
        session.update!(kwh: 26)

        expect(session.reload).not_to be_soc_mismatch
      end

      # The car reported no new values during the charge
      it 'is true for no rise with much energy' do
        session.update!(soc_to: 30)

        expect(session.reload).to be_soc_mismatch
      end

      it 'is true for a rise far above the energy' do
        session.update!(kwh: 8)

        expect(session.reload).to be_soc_mismatch
      end

      # A whole percent at each end can hide a small rise
      it 'allows two points for the whole percents' do
        session.update!(soc_to: 30, kwh: 1.5)

        expect(session.reload).not_to be_soc_mismatch
      end

      it 'is false for a full car, which takes energy to balance or to heat' do
        session.update!(soc_from: 99, soc_to: 100, kwh: 6)

        expect(session.reload).not_to be_soc_mismatch
      end

      it 'needs the capacity of the car' do
        car.update!(battery_kwh: nil)
        session.update!(soc_to: 30)

        expect(session.reload).not_to be_soc_mismatch
      end
    end
  end

  describe 'the position' do
    let(:session) do
      described_class.create!(kind: :offsite, origin: :user, car:, started_at: 1.day.ago, kwh: 10, cost: 5).tap do
        it.update_columns(latitude: 50.0, longitude: 8.0) # rubocop:disable Rails/SkipsModelValidations
      end
    end

    it 'refuses a new address that nobody looked up' do
      expect(session.update(address: 'DE-12345 Town, Main Street 1')).to be(false)
      expect(session.errors[:address]).to include('cannot be checked right now, because OpenStreetMap does not answer')
    end

    it 'refuses a new address that nobody looked up also after one that is not found' do
      session.update_columns(address: 'A1 --, 12345 Town', address_not_found: true) # rubocop:disable Rails/SkipsModelValidations

      expect(session.update(address: 'DE-12345 Town, Main Street 1')).to be(false)
    end

    it 'takes a new address that Nominatim does not find' do
      session.address = 'A1 --, 12345 Town'
      session.address_not_found = true

      expect(session.save).to be(true)
    end

    it 'takes a new address with the position that the form carries for it' do
      expect(session.update(address: 'DE-12345 Town, Main Street 1', address_of_position: 'DE-12345 Town, Main Street 1')).to be(true)
    end

    it 'takes a new address without a position when Nominatim is turned off' do
      allow(Rails.configuration.x).to receive(:nominatim_url).and_return(nil)

      expect(session.update(address: 'main street 1, Town', latitude: nil, longitude: nil)).to be(true)
    end

    describe 'an address from before without a position' do
      before { session.update_columns(address: 'DE-12345 Town, Main Street 1', latitude: nil, longitude: nil) } # rubocop:disable Rails/SkipsModelValidations

      it 'lets the user change the rest without an answer of Nominatim' do
        expect(session.update(cost: 6)).to be(true)
      end
    end

    it 'stays with a change of the note' do
      session.update!(note: 'Trip')

      expect(session.reload.location).to eq([50.0, 8.0])
    end

    it 'goes with a change of the day, because it belongs to the rise' do
      session.update!(started_at: session.started_at - 1.day)

      expect(session.reload.location).to be_nil
    end

    it 'stays with a change of the time on the same day' do
      session.update!(started_at: session.started_at.change(min: (session.started_at.min + 1) % 60))

      expect(session.reload.location).to eq([50.0, 8.0])
    end

    describe 'with a change of the car' do
      let(:other_car) { Car.create!(id: 2) }

      it 'goes without an address, because it belongs to the car' do
        session.update!(car: other_car)

        expect(session.reload.location).to be_nil
      end

      it 'stays with an address' do
        session.update_columns(address: 'DE-12345 Town, Main Street 1') # rubocop:disable Rails/SkipsModelValidations
        session.update!(car: other_car)

        expect(session.reload.location).to eq([50.0, 8.0])
      end

      it 'goes with the address that the form offered at it' do
        session.update!(car: other_car, address: 'DE-12345 Town, Main Street 1', address_of_position: 'DE-12345 Town, Main Street 1')

        expect(session.reload).to have_attributes(address: nil, location: nil)
      end

      it 'stays with a point that the user moved at the offered address' do
        session.update!(car: other_car, address: 'DE-12345 Town, Main Street 1', address_of_position: 'DE-12345 Town, Main Street 1', latitude: 50.001)

        expect(session.reload).to have_attributes(address: 'DE-12345 Town, Main Street 1', location: [50.001, 8.0])
      end

      it 'goes with an address without Nominatim, which keeps the address' do
        allow(Rails.configuration.x).to receive(:nominatim_url).and_return(nil)
        session.update_columns(address: 'main street 1, Town') # rubocop:disable Rails/SkipsModelValidations
        session.update!(car: other_car)

        expect(session.reload).to have_attributes(address: 'main street 1, Town', location: nil)
      end

      it 'leaves a wallbox session alone' do
        wallbox = described_class.create!(kind: :wallbox, origin: :detection, started_at: 2.days.ago, ended_at: 2.days.ago + 1.hour, kwh: 10)
        wallbox.update_columns(latitude: 50.0, longitude: 8.0) # rubocop:disable Rails/SkipsModelValidations
        wallbox.update!(car: other_car)

        expect(wallbox.reload.location).to eq([50.0, 8.0])
      end
    end
  end

  # A charge from elsewhere, like a receipt, finds its session by the time
  describe '.for_charge' do
    let(:day) { Date.new(2026, 6, 15) }

    def at(hour, min = 0) = day.in_time_zone.change(hour:, min:)

    def proposal(from, to)
      described_class.insert!({ kind: 'offsite', origin: 'detection', car_id: car.id, started_at: from, ended_at: to, soc_from: 30, soc_to: 70, kwh: 20 }) # rubocop:disable Rails/SkipsModelValidations
      described_class.find_by!(started_at: from)
    end

    it 'finds the session of the car in the same time' do
      entered = described_class.create!(kind: :offsite, origin: :user, car:, started_at: at(10), ended_at: at(11), kwh: 20, cost: 9)

      expect(described_class.for_charge(car:, started_at: at(10, 30), ended_at: at(11, 30))).to eq(entered)
    end

    it 'finds the proposal of the car, also with the margin around it' do
      found = proposal(at(10), at(11))

      expect(described_class.for_charge(car:, started_at: at(11, 30), ended_at: at(12))).to eq(found)
    end

    it 'prefers the session that counts to a proposal' do
      proposal(at(10), at(11))
      entered = described_class.create!(kind: :offsite, origin: :user, car:, started_at: at(12), ended_at: at(13), kwh: 20, cost: 9)

      expect(described_class.for_charge(car:, started_at: at(11, 30), ended_at: at(12, 30))).to eq(entered)
    end

    it 'gives a new session of the car otherwise' do
      proposal(at(10), at(11))

      session = described_class.for_charge(car:, started_at: at(14), ended_at: at(15))

      expect(session).to be_new_record
      expect(session).to have_attributes(kind: 'offsite', car:)
    end

    # A record that names the proposal by its id must fit it by the same rule
    # (see #fits_charge?)
    describe 'the margin around a proposal' do
      let!(:found) { proposal(at(10), at(11)) }

      [
        ['ends just within the margin before it', [8, 30], [9, 1], true],
        ['ends at the margin before it', [8, 30], [9, 0], false],
        ['starts just within the margin after it', [11, 59], [12, 30], true],
        ['starts at the margin after it', [12, 0], [12, 30], false],
      ].each do |label, from, to, fits|
        it "#{fits ? 'fits' : 'does not fit'} a charge that #{label}" do
          times = { started_at: at(*from), ended_at: at(*to) }

          expect(found.fits_charge?(car:, **times)).to be(fits)
          expect(described_class.for_charge(car:, **times) == found).to be(fits)
        end
      end
    end
  end

  describe '.twin_of' do
    let(:start) { Time.zone.local(2026, 6, 15, 10) }
    let!(:entered) { described_class.create!(kind: :offsite, origin: :user, car:, started_at: start, ended_at: start + 1.hour, kwh: 20, cost: 9) }

    def twin(**attributes)
      described_class.twin_of(described_class.new(kind: :offsite, car:, started_at: start.beginning_of_day, kwh: 20, cost: 9, **attributes))
    end

    it 'finds the session of the same day with the same energy and cost' do
      expect(twin).to eq(entered)
    end

    it 'finds nothing on another day or with another value' do
      expect(twin(started_at: start - 1.day)).to be_nil
      expect(twin(kwh: 20.1)).to be_nil
      expect(twin(cost: 9.01)).to be_nil
    end

    it 'finds nothing without the energy or the cost' do
      expect(twin(kwh: nil)).to be_nil
      expect(twin(cost: nil)).to be_nil
    end

    it 'does not count a dismissed session' do
      entered.update!(dismissed: true)

      expect(twin).to be_nil
    end
  end

  describe '#fits_charge?' do
    let(:start) { Time.zone.local(2026, 6, 15, 10) }
    let(:proposal) { described_class.new(kind: :offsite, origin: :detection, car:, started_at: start, ended_at: start + 1.hour) }

    it 'fits without a car and a time' do
      expect(proposal.fits_charge?).to be(true)
    end

    it 'does not fit another car' do
      expect(proposal.fits_charge?(car: Car.new(id: 2))).to be(false)
    end

    it 'takes the end alone as the time of the charge' do
      expect(proposal.fits_charge?(ended_at: start + 90.minutes)).to be(true)
      expect(proposal.fits_charge?(ended_at: start + 3.hours)).to be(false)
    end

    it 'takes the start of a proposal without an end as its time' do
      proposal.ended_at = nil

      expect(proposal.fits_charge?(started_at: start + 59.minutes)).to be(true)
      expect(proposal.fits_charge?(started_at: start + 1.hour)).to be(false)
    end
  end
end
