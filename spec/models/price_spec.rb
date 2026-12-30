# == Schema Information
#
# Table name: prices
#
#  id                 :bigint           not null, primary key
#  amount_per_month   :decimal(8, 2)
#  dynamic            :boolean          default(FALSE), not null
#  holidays           :string           default([]), not null, is an Array
#  name               :string           not null
#  note               :string
#  origin             :string           default("user"), not null
#  reduction_per_year :decimal(8, 2)
#  season_amounts     :jsonb            not null
#  spot_factor        :decimal(6, 4)    default(1.0), not null
#  spot_sensor        :integer          default(0), not null
#  spot_surcharge     :decimal(8, 5)    default(0.0), not null
#  starts_at          :date             not null
#  tier_amounts       :decimal(8, 5)    default([]), not null, is an Array
#  tier_labels        :string           default([]), not null, is an Array
#  tier_windows       :jsonb            not null
#  value              :decimal(8, 5)
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#
# Indexes
#
#  index_prices_on_name_and_starts_at  (name,starts_at) UNIQUE
#
describe Price do
  describe 'database' do
    it do
      is_expected.to have_db_column(:name).of_type(:string).with_options(
        null: false,
      )
    end

    it do
      is_expected.to have_db_column(:starts_at).of_type(:date).with_options(
        null: false,
      )
    end

    it do
      is_expected.to have_db_column(:value).of_type(
        :decimal,
      ).with_options(precision: 8, scale: 5, null: true)
    end

    it do
      is_expected.to have_db_column(:amount_per_month).of_type(
        :decimal,
      ).with_options(precision: 8, scale: 2, null: true)
    end
  end

  describe 'enums' do
    it do
      is_expected.to define_enum_for(:name).with_values(
        electricity: 'electricity',
        feed_in: 'feed_in',
        grid_fee: 'grid_fee',
      ).backed_by_column_of_type(:string)
    end
  end

  describe 'validations' do
    subject do
      described_class.electricity.new(
        amount_per_kwh: 0.30,
        starts_at: Date.current,
      )
    end

    before { described_class.delete_all }

    it { is_expected.to validate_presence_of(:name) }
    it { is_expected.to validate_presence_of(:starts_at) }
    it { is_expected.to validate_presence_of(:amount_per_kwh) }
    it { is_expected.to have_db_column(:dynamic).of_type(:boolean).with_options(null: false, default: false) }

    it do
      is_expected.to validate_numericality_of(
        :amount_per_kwh,
      ).is_greater_than_or_equal_to(0).allow_nil
    end

    it 'names a blank price once' do
      price = described_class.electricity.new(starts_at: Date.current, amount_per_kwh: nil)

      expect(price).not_to be_valid
      expect(price.errors.details[:amount_per_kwh]).to eq([{ error: :blank }])
    end

    it do
      is_expected.to validate_numericality_of(
        :amount_per_month,
      ).allow_nil
    end

    it { is_expected.to validate_uniqueness_of(:starts_at).scoped_to(:name) }

    it 'accepts a start two years ahead' do
      expect(described_class.electricity.new(amount_per_kwh: 0.30, starts_at: 2.years.from_now.to_date)).to be_valid
    end

    it 'rejects a start before 2000' do
      price = described_class.electricity.new(amount_per_kwh: 0.30, starts_at: Date.new(1000, 1, 1))

      expect(price).not_to be_valid
      expect(price.errors[:starts_at]).to eq([I18n.t('activerecord.errors.models.price.attributes.starts_at.too_early')])
    end

    it 'rejects a start further ahead' do
      price = described_class.electricity.new(amount_per_kwh: 0.30, starts_at: Date.new(202_027, 1, 1))

      expect(price).not_to be_valid
      expect(price.errors[:starts_at]).to eq([I18n.t('activerecord.errors.models.price.attributes.starts_at.too_far_ahead')])
    end

    it 'accepts a base fee on the electricity tariff' do
      price =
        described_class.electricity.new(
          amount_per_kwh: 0.30,
          amount_per_month: 15,
          starts_at: Date.current,
        )

      expect(price).to be_valid
    end

    # A reduced grid fee (section 14a EnWG, module 1) can exceed the fixed
    # charges
    it 'accepts a negative base fee' do
      price =
        described_class.electricity.new(
          amount_per_kwh: 0.30,
          amount_per_month: -5.5,
          starts_at: Date.current,
        )

      expect(price).to be_valid
    end

    it 'rejects a base fee on the feed-in tariff' do
      price =
        described_class.feed_in.new(
          amount_per_kwh: 0.08,
          amount_per_month: 15,
          starts_at: Date.current,
        )

      expect(price).not_to be_valid
      expect(price.errors).to be_of_kind(:amount_per_month, :present)
    end
  end

  describe 'tiers' do
    subject(:price) do
      described_class.electricity.new(starts_at: Date.current, amount_per_kwh: 0.32, tier_amounts: [0.22], tier_labels: %w[HT NT], windows:)
    end

    let(:windows) do
      [
        { tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' },
        { tier: 2, day_type: 'weekday', from: '22:00', to: '24:00', months: ['1', '2', ''] },
      ]
    end

    it { is_expected.to be_valid }

    it 'tells its tiers' do
      expect(price.tier_count).to eq(2)
      expect(price).to be_tiered
      expect(price.amount_of(2)).to eq(0.22)
      expect(price.label_of(2)).to eq('NT')
      expect(price.amount_of(3)).to be_nil
      expect(price.windows_of(2).map(&:to_h)).to eq(
        [
          { 'tier' => 2, 'day_type' => 'weekday', 'from' => '00:00', 'to' => '06:00', 'months' => [] },
          { 'tier' => 2, 'day_type' => 'weekday', 'from' => '22:00', 'to' => '24:00', 'months' => [1, 2] },
        ],
      )
    end

    context 'with windows that overlap' do
      let(:windows) do
        [
          { tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' },
          { tier: 2, day_type: 'weekday', from: '05:00', to: '07:00', months: [3] },
        ]
      end

      it { is_expected.not_to be_valid }
    end

    context 'with windows in other months' do
      let(:windows) do
        [
          { tier: 2, day_type: 'weekday', from: '00:00', to: '06:00', months: [1] },
          { tier: 2, day_type: 'weekday', from: '05:00', to: '07:00', months: [3] },
        ]
      end

      it { is_expected.to be_valid }
    end

    context 'with a window that ends before it starts' do
      let(:windows) { [{ tier: 2, day_type: 'weekday', from: '22:00', to: '06:00' }] }

      it { is_expected.not_to be_valid }
    end

    context 'with a time between two quarter hours' do
      let(:windows) { [{ tier: 2, day_type: 'weekday', from: '22:10', to: '24:00' }] }

      it { is_expected.not_to be_valid }
    end

    context 'with a minute that the clock does not have' do
      let(:windows) { [{ tier: 2, day_type: 'weekday', from: '00:90', to: '03:00' }] }

      it { is_expected.not_to be_valid }
    end

    it 'needs a window of each tier, and names the tier without one' do
      price.tier_amounts = [0.22, 0.12]

      expect(price).not_to be_valid
      expect(price.errors.full_messages_for(:tier_windows)).to eq(['Time windows are missing for Price tier 3'])
    end

    it 'drops the amounts, the windows and the labels above the chosen number' do
      price.tier_count = 1
      price.validate

      expect(price.tier_amounts).to eq([])
      expect(price.tier_windows).to eq([])
      expect(price.tier_labels).to eq(['HT'])
      expect(price.tier_count).to eq(1)
    end

    it 'strips the spaces around a label' do
      price.tier_labels = [' HT ', 'NT ']

      expect(price.tier_labels).to eq(%w[HT NT])
    end

    it 'rejects tiers on the feed-in price' do
      price.name = :feed_in

      expect(price).not_to be_valid
      expect(price.errors).to be_of_kind(:tier_amounts, :present)
    end

    it 'needs the amount of each tier' do
      price.tier_amounts = [0.22, nil]

      expect(price).not_to be_valid
      expect(price.errors.where(:tier_amounts, :blank, tier: 3)).to be_present
    end

    it 'rejects a negative amount of a tier' do
      price.tier_amounts = [-0.01]

      expect(price).not_to be_valid
      expect(price.errors.where(:tier_amounts, :greater_than_or_equal_to, tier: 2)).to be_present
    end

    it 'takes up to three tiers' do
      price.tier_amounts = [0.22, 0.40]
      price.windows = (2..3).map { { tier: it, day_type: 'saturday', from: "0#{it}:00", to: "0#{it + 1}:00" } }

      expect(price).to be_valid
      expect(price.tier_count).to eq(3)
      expect(price.amount_of(3)).to eq(0.40)
    end

    it 'rejects a fourth tier' do
      price.tier_amounts = [0.22, 0.40, 0.18]

      expect(price).not_to be_valid
      expect(price.errors).to be_of_kind(:tier_amounts, :too_long)
    end

    it 'takes tiers on the grid fee, without a base fee' do
      price.name = :grid_fee

      expect(price).to be_valid

      price.amount_per_month = 10

      expect(price).not_to be_valid
      expect(price.errors).to be_of_kind(:amount_per_month, :present)
    end

    describe 'holidays' do
      it 'keeps the known holidays and the further days in the order of the year' do
        price.extra_holidays = '24.12., 31.12'
        price.known_holidays = ['', '12-25', 'easter+1', '01-01']

        expect(price.holidays).to eq(%w[01-01 easter+1 12-24 12-25 12-31])
        expect(price.extra_holidays).to eq('')
      end

      it 'gives a further day that is no known holiday as text' do
        price.known_holidays = ['01-01']
        price.extra_holidays = '17.6.'

        expect(price.holidays).to eq(%w[01-01 06-17])
        expect(price.extra_holidays).to eq('17.06.')
      end

      it 'rejects a further day that is no date' do
        price.extra_holidays = '24.12., 31.2.'

        expect(price).not_to be_valid
        expect(price.errors.where(:holidays, :invalid_days, days: '31.2.')).to be_present
        expect(price.extra_holidays).to eq('24.12., 31.2.')
      end

      it 'offers the further days of the suggestion to a price without tiers' do
        allow(described_class).to receive(:holiday_suggestion).and_return(%w[01-01 06-17])
        price.tier_count = 1
        price.validate

        expect(price.extra_holidays).to eq('17.06.')
      end

      it 'drops the holidays of a price of one tier' do
        price.holidays = %w[01-01]
        price.tier_count = 1
        price.validate

        expect(price.holidays).to eq([])
      end

      it 'ignores the further days of a price of one tier' do
        price.extra_holidays = '31.2.'
        price.tier_count = 1

        expect(price).to be_valid
      end

      it 'keeps a rule relative to Easter through the form' do
        price.holidays = %w[easter+49]
        text = price.extra_holidays
        price.extra_holidays = text

        expect(price).to be_valid
        expect(price.holidays).to eq(%w[easter+49])
      end

      it 'offers the holidays of all of Germany to a price without tiers' do
        price.tier_count = 1
        price.validate

        expect(price.holiday_choice).to eq(Price::Holiday.default)
      end

      it 'offers the holidays of the latest price with tiers of the same name, else of the other one' do
        described_class.electricity.create!(starts_at: 1.year.ago, amount_per_kwh: 0.3, tier_amounts: [0.2], windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }], holidays: %w[01-01])
        grid_fee = described_class.grid_fee.new

        expect(grid_fee.holiday_choice).to eq(%w[01-01])

        described_class.grid_fee.create!(starts_at: 2.years.ago, amount_per_kwh: 0.08, tier_amounts: [0.02], windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }], holidays: %w[12-25])

        expect(grid_fee.holiday_choice).to eq(%w[12-25])
      end
    end
  end

  describe 'amounts of some months' do
    subject(:price) do
      described_class.electricity.new(
        starts_at: Date.new(2026, 1, 1),
        value: 0.30,
        tier_amounts: [0.20],
        windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }],
        season_amounts:,
      )
    end

    let(:season_amounts) { { '11' => [0.34, nil], '12' => [0.34, nil] } }

    it 'gives the amounts of a month, the amount of the price where the month has none' do
      expect(price.amounts_in(11)).to eq([0.34, 0.20])
      expect(price.amounts_in(4)).to eq([0.30, 0.20])
      expect(price.seasons).to eq([[[11, 12], [0.34, nil]]])
    end

    it 'drops them with one tier' do
      price.tier_count = 1
      price.validate

      expect(price.season_amounts).to eq({})
    end

    it 'drops the amounts of the dropped tiers, and a month without an amount' do
      price.season_amounts = { '11' => [nil, 0.10, 0.05], '12' => [nil, nil] }
      price.validate

      expect(price.season_amounts).to eq('11' => [nil, 0.10])
    end

    context 'with an amount below zero or of another month' do
      let(:season_amounts) { { '11' => [-0.1], '13' => [0.3] } }

      it { is_expected.not_to be_valid }
    end

    context 'with a text as an amount' do
      let(:season_amounts) { { '11' => ['abc'] } }

      it { is_expected.not_to be_valid }
    end

    it 'gives the amount of the month of a date' do
      price.save!

      expect(described_class.at(name: :electricity, date: Date.new(2026, 11, 3))).to eq(0.34)
      expect(described_class.at(name: :electricity, date: Date.new(2026, 10, 3))).to eq(0.30)
    end
  end

  describe 'a change of a price' do
    let!(:first) { described_class.electricity.create!(starts_at: Date.new(2026, 1, 1), value: 0.30) }
    let!(:second) { described_class.electricity.create!(starts_at: Date.new(2026, 4, 1), value: 0.32) }

    before do
      described_class.where.not(id: [first.id, second.id]).delete_all
      [Date.new(2026, 1, 1), Date.new(2026, 3, 31), Date.new(2026, 4, 1)].each do |date|
        start = date.in_time_zone.change(hour: 10)
        ChargingSession.create!(kind: 'wallbox', origin: 'detection', started_at: start, ended_at: start + 2.hours, kwh: 10, cost: 3.0)
      end
    end

    def costs = ChargingSession.order(:started_at).pluck(:cost).map(&:to_f)

    it 'prices the sessions of the price again' do
      first.update!(value: 0.31)

      expect(costs).to eq([3.1, 3.1, 3.0])
    end

    it 'prices the sessions up to today for the last price' do
      second.update!(value: 0.33)

      expect(costs).to eq([3.0, 3.0, 3.3])
    end

    it 'prices the sessions of the old and of the new start' do
      second.update!(starts_at: Date.new(2026, 3, 31))

      expect(costs).to eq([3.0, 3.2, 3.2])
    end

    it 'prices the sessions of a removed price with the price before' do
      second.destroy!

      expect(costs).to eq([3.0, 3.0, 3.0])
    end

    it 'prices the sessions again for the amounts of some months' do
      first.update!(tier_amounts: [0.2], windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }], season_amounts: { '3' => [0.4] })

      expect(costs).to eq([3.0, 4.0, 3.0])
    end

    it 'keeps the cost for a new note' do
      first.update!(note: 'Tariff')

      expect(costs).to eq([3.0, 3.0, 3.0])
    end

    it 'leaves an offsite session alone' do
      car = Car.create!(id: 1, short_name: '1', active_from: Date.new(2025, 1, 1))
      offsite = ChargingSession.create!(kind: 'offsite', origin: 'user', car:, started_at: Time.zone.local(2026, 2, 1, 10), kwh: 10, cost: 5.0)

      first.update!(value: 0.31)

      expect(offsite.reload.cost).to eq(5.0)
    end
  end

  describe 'a dynamic price' do
    it 'has no amount, no tiers and no seasons' do
      price =
        described_class.electricity.create!(
          starts_at: Date.current,
          dynamic: true,
          amount_per_kwh: 0.30,
          amount_per_month: 12,
          tier_count: 2,
          tier_amounts: [0.20],
          windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }],
        )

      expect(price).to have_attributes(amount_per_kwh: nil, tier_amounts: [], tier_windows: [], season_amounts: {}, amount_per_month: 12)
    end

    it 'needs a factor from 0.5 to 2' do
      expect(described_class.electricity.new(starts_at: Date.current, dynamic: true, spot_factor: 1.19)).to be_valid
      expect(described_class.feed_in.new(starts_at: Date.current, dynamic: true, spot_factor: 0.5)).to be_valid

      [0, 0.19, 19].each do |spot_factor|
        price = described_class.electricity.new(starts_at: Date.current, dynamic: true, spot_factor:)

        expect(price).not_to be_valid
        expect(price.errors[:spot_factor]).to eq(['must be between 0.5 and 2'])
      end
    end

    it 'needs a surcharge of an electricity price without a credit' do
      expect(described_class.electricity.new(starts_at: Date.current, dynamic: true, spot_surcharge: -0.01)).not_to be_valid
      expect(described_class.feed_in.new(starts_at: Date.current, dynamic: true, spot_surcharge: -0.01)).to be_valid
    end

    it 'reads the price of PublicGrid or one of the configured sensors of its name' do
      expect(described_class.price_sensors(:electricity)).to eq(0 => :public_grid_price, 1 => :electricity_price_1, 2 => :electricity_price_2)
      expect(described_class.price_sensors(:feed_in)).to eq(0 => :public_grid_price, 1 => :feed_in_price_1)
      expect(described_class.electricity.new(starts_at: Date.current, dynamic: true).price_sensor).to eq(:public_grid_price)
      expect(described_class.electricity.new(starts_at: Date.current, dynamic: true, spot_sensor: 2).price_sensor).to eq(:electricity_price_2)

      price = described_class.electricity.new(starts_at: Date.current, dynamic: true, spot_sensor: 3)

      expect(price).not_to be_valid
      expect(price.errors[:spot_sensor]).to eq(['needs the sensor INFLUX_SENSOR_ELECTRICITY_PRICE_3'])
      expect(described_class.electricity.new(starts_at: Date.current, dynamic: true, spot_sensor: 6)).not_to be_valid
    end

    context 'with another currency than euro' do
      before do
        allow(Rails.application.config.x).to receive(:currency).and_return('CHF')
        Sensor::Config.setup(ENV)
      end

      after { Sensor::Config.setup(ENV) }

      it 'has no exchange price' do
        price = described_class.electricity.new(starts_at: Date.current, dynamic: true)

        expect(described_class.price_sensors(:electricity)).not_to have_key(0)
        expect(price).not_to be_valid
        expect(price.errors[:spot_sensor]).to eq(['is available for the currency euro alone'])
      end
    end

    it 'needs a surcharge of at most one euro, either way' do
      expect(described_class.electricity.new(starts_at: Date.current, dynamic: true, spot_surcharge: 1)).to be_valid
      expect(described_class.feed_in.new(starts_at: Date.current, dynamic: true, spot_surcharge: -1)).to be_valid

      [[:electricity, 20], [:feed_in, -1.5]].each do |name, spot_surcharge|
        price = described_class.public_send(name).new(starts_at: Date.current, dynamic: true, spot_surcharge:)

        expect(price).not_to be_valid
        expect(price.errors[:spot_surcharge]).to eq(['must be between -1 and 1 €, like 0.18 for 18 ct'])
      end
    end

    it 'takes the factor and the surcharge only for the price of PublicGrid' do
      public_grid = described_class.electricity.create!(starts_at: Date.current, dynamic: true, spot_factor: 1.19, spot_surcharge: 0.15)
      supplier = described_class.electricity.create!(starts_at: Date.tomorrow, dynamic: true, spot_factor: 1.19, spot_surcharge: 0.15, spot_sensor: 2)

      expect(public_grid).to be_public_grid_price
      expect(public_grid).to have_attributes(spot_factor: 1.19, spot_surcharge: 0.15)
      expect(supplier).not_to be_public_grid_price
      expect(supplier).to have_attributes(spot_factor: 1, spot_surcharge: 0)
    end

    # An older version saves an amount into a dynamic entry
    it 'becomes fixed with the amount of an older version' do
      price = described_class.electricity.create!(starts_at: Date.current, dynamic: true, spot_factor: 1.19, spot_surcharge: 0.15)
      price.update_column(:value, 0.30) # rubocop:disable Rails/SkipsModelValidations
      other = described_class.feed_in.create!(starts_at: Date.current, dynamic: true)

      described_class.adopt_rollback_amounts!

      expect(price.reload).to have_attributes(dynamic: false, amount_per_kwh: 0.30, spot_factor: 1, spot_surcharge: 0)
      expect(other.reload).to have_attributes(dynamic: true, amount_per_kwh: nil)
    end

    # The boot goes on, so an invalid amount leaves the entry as it is
    it 'stays dynamic when the amount of an older version is invalid' do
      price = described_class.electricity.create!(starts_at: Date.current, dynamic: true)
      price.update_column(:value, -0.30) # rubocop:disable Rails/SkipsModelValidations
      allow(Rails.logger).to receive(:warn)

      described_class.adopt_rollback_amounts!

      expect(price.reload).to have_attributes(dynamic: true, amount_per_kwh: -0.30)
      expect(Rails.logger).to have_received(:warn).with(/Price #{price.id} keeps its dynamic kind/)
    end

    it 'goes on when the database refuses the update' do
      price = described_class.electricity.create!(starts_at: Date.current, dynamic: true)
      price.update_column(:value, 0.30) # rubocop:disable Rails/SkipsModelValidations
      allow_any_instance_of(described_class).to receive(:update).and_raise(ActiveRecord::LockWaitTimeout) # rubocop:disable RSpec/AnyInstance
      allow(Rails.logger).to receive(:warn)

      expect { described_class.adopt_rollback_amounts! }.not_to raise_error
      expect(Rails.logger).to have_received(:warn).with(/Price #{price.id} keeps its dynamic kind/)
    end

    it 'drops the factor and the surcharge when it becomes fixed' do
      price = described_class.electricity.create!(starts_at: Date.current, dynamic: true, spot_factor: 1.19, spot_surcharge: 0.15, spot_sensor: 2)
      price.update!(dynamic: false, amount_per_kwh: 0.30)

      expect(price).to have_attributes(spot_factor: 1, spot_surcharge: 0, spot_sensor: 0)
    end

    it 'keeps the amounts of the form when the switch to dynamic fails' do
      price = described_class.electricity.create!(starts_at: Date.current, amount_per_kwh: 0.30, tier_count: 2, tier_amounts: [0.20], windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }], holidays: ['12-25'])

      expect(price.update(dynamic: true, spot_factor: 19)).to be(false)
      expect(price).to have_attributes(amount_per_kwh: 0.30, tier_count_choice: 2, tier_amounts: [0.20], spot_factor: 19, holidays: ['12-25'])
      expect(price.windows.map(&:from)).to eq([0])
      expect(price.reload).to have_attributes(dynamic: false, amount_per_kwh: 0.30)
    end

    it 'keeps the terms of the form when the switch to fixed fails' do
      price = described_class.electricity.create!(starts_at: Date.current, dynamic: true, spot_factor: 1.19, spot_surcharge: 0.15)

      expect(price.update(dynamic: false, amount_per_kwh: nil)).to be(false)
      expect(price).to have_attributes(spot_factor: 1.19, spot_surcharge: 0.15)
    end

    it 'is possible for the feed-in price' do
      expect(described_class.feed_in.new(starts_at: Date.current, dynamic: true)).to be_valid
    end

    it 'tells its kind from dynamic and the number of tiers' do
      price = described_class.electricity.new(starts_at: Date.current, amount_per_kwh: 0.30)
      expect(price.kind).to eq(:fixed)

      price.tier_amounts = [0.22]
      expect(price.kind).to eq(:tiered)

      price.kind = 'dynamic'
      expect(price).to have_attributes(dynamic: true, kind: :dynamic)

      price.kind = 'tiered'
      expect(price).to have_attributes(dynamic: false, kind: :tiered)
    end

    it 'is not possible for the grid fee' do
      price = described_class.grid_fee.new(starts_at: Date.current, amount_per_kwh: 0.08, dynamic: true)

      expect(price).not_to be_valid
      expect(price.errors.details[:dynamic]).to eq([{ error: :present }])
    end

    it 'needs its price sensor' do
      allow(Sensor::Config).to receive(:configured?).and_call_original
      allow(Sensor::Config).to receive(:configured?).with(:electricity_price_1).and_return(false)
      price = described_class.electricity.new(starts_at: Date.current, dynamic: true, spot_sensor: 1)

      expect(price).not_to be_valid
      expect(price.errors[:spot_sensor]).to eq(['needs the sensor INFLUX_SENSOR_ELECTRICITY_PRICE_1'])
    end

    it 'has no price of a date' do
      described_class.electricity.create!(starts_at: Date.current, dynamic: true)

      expect(described_class.at(name: :electricity, date: Date.current)).to be_nil
    end

    it 'is in use by its name' do
      described_class.feed_in.create!(starts_at: Date.current, dynamic: true)

      expect(described_class).to be_dynamic_in_use(:feed_in)
      expect(described_class).not_to be_dynamic_in_use(:electricity)
    end
  end

  describe '.seed!' do
    before { described_class.delete_all }

    it 'creates electricity and feed_in prices' do
      expect { described_class.seed! }.to change(described_class, :count).by(2)

      expect(described_class.electricity.first).to have_attributes(
        starts_at: Rails.configuration.x.installation_date,
        amount_per_kwh: 0.2545,
      )
      expect(described_class.feed_in.first).to have_attributes(
        starts_at: Rails.configuration.x.installation_date,
        amount_per_kwh: 0.0832,
      )
    end

    context 'when prices already exist' do
      before { described_class.seed! }

      it 'does not create duplicates or raise' do
        expect { described_class.seed! }.not_to change(described_class, :count)
      end
    end
  end

  describe 'the flat reduction of the grid fee' do
    let(:windows) { [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }] }

    it 'needs no amount per kWh' do
      expect(described_class.grid_fee.new(starts_at: Date.current, reduction_per_year: 121)).to be_valid
      expect(described_class.grid_fee.new(starts_at: Date.current)).not_to be_valid
    end

    it 'needs the amounts of tiers' do
      expect(described_class.grid_fee.new(starts_at: Date.current, reduction_per_year: 121, tier_amounts: [0.02], windows:)).not_to be_valid
      expect(described_class.grid_fee.new(starts_at: Date.current, reduction_per_year: 121, amount_per_kwh: 0.08, tier_amounts: [0.02], windows:)).to be_valid
    end

    it 'belongs to the grid fee alone and is not negative' do
      expect(described_class.electricity.new(starts_at: Date.current, amount_per_kwh: 0.3, reduction_per_year: 121)).not_to be_valid
      expect(described_class.grid_fee.new(starts_at: Date.current, reduction_per_year: -1)).not_to be_valid
    end

    it 'is in use with an amount above zero' do
      entry = described_class.grid_fee.create!(starts_at: Date.current, reduction_per_year: 0)
      expect(described_class).not_to be_reduction_in_use

      entry.update!(reduction_per_year: 121)
      expect(described_class).to be_reduction_in_use

      entry.destroy!
      expect(described_class).not_to be_reduction_in_use
    end
  end

  describe '#destroyable?' do
    before do
      described_class.delete_all
      described_class.seed!
    end

    let(:price) { described_class.electricity.first }

    it 'keeps the last price of a tariff' do
      expect(price).not_to be_destroyable
    end

    it 'allows to delete a price when the tariff has another one' do
      described_class.electricity.create!(starts_at: Date.current, amount_per_kwh: 0.3)

      expect(price).to be_destroyable
    end

    it 'is false for a new price' do
      expect(described_class.electricity.new).not_to be_destroyable
    end

    it 'allows to delete the last grid fee, which is optional' do
      grid_fee = described_class.grid_fee.create!(starts_at: Date.current, amount_per_kwh: 0.08)

      expect(grid_fee).to be_destroyable
    end
  end
end
