# The build of the summaries on days with a tariff of more than one tier
# (#6250)
describe Sensor::Summarizer do
  let(:thursday) { Date.new(2026, 10, 1) }
  let(:friday) { Date.new(2026, 10, 2) }

  before do
    travel_to Time.zone.local(2026, 10, 10, 12)
    stub_feature(:power_splitter)
    Price.delete_all
    Price.create!(name: :feed_in, starts_at: '2026-01-01', amount_per_kwh: 0.08)
    Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.32)

    # 1000 W of grid import into the house every five minutes, all of it from
    # the grid
    sensors = %i[grid_import_power house_power house_power_grid]
    influx_batch do
      [thursday, friday].each do |date|
        (0...288).each do |slot|
          time = date.in_time_zone + (slot * 5).minutes
          sensors.each do |sensor|
            add_influx_point(name: Sensor::Config.measurement(sensor), fields: { Sensor::Config.field(sensor) => 1000 }, time:)
          end
        end
      end
    end
  end

  def tier_value(date, field, aggregation)
    SummaryValue.find_by(date:, field:, aggregation:)&.value
  end

  context 'with a price of two tiers' do
    before do
      Price.create!(
        name: :electricity,
        starts_at: '2026-10-01',
        amount_per_kwh: 0.32,
        tier_amounts: [0.22],
        windows: [
          { tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' },
          { tier: 2, day_type: 'weekday', from: '22:00', to: '24:00' },
        ],
      )
    end

    it 'stores the energy of tier 2 in a batch of days' do
      described_class.call(thursday..friday)

      # The day tier 06:00-21:55 is queried, tier 2 is the rest of the day
      expect(tier_value(thursday, 'grid_import_power', 'sum')).to be_within(0.1).of(23_916.7)
      expect(tier_value(thursday, 'grid_import_power', 'sum_tier2')).to be_within(0.1).of(8_000.0)
      expect(tier_value(friday, 'house_power_grid', 'sum_tier2')).to be_within(0.1).of(8_000.0)
      expect(tier_value(thursday, 'grid_import_power', 'sum_tier3')).to be_nil
    end

    it 'stores the same energy for a day on its own' do
      described_class.call(thursday)

      expect(tier_value(thursday, 'house_power', 'sum_tier2')).to be_within(0.1).of(8_000.0)
    end

    # The house power of InfluxDB holds the heat pump, which the test
    # configuration excludes from the house (INFLUX_EXCLUDE_FROM_HOUSE_POWER)
    context 'with a consumer excluded from the house' do
      before do
        influx_batch do
          (0...288).each do |slot|
            time = thursday.in_time_zone + (slot * 5).minutes
            add_influx_point(name: Sensor::Config.measurement(:heatpump_power), fields: { Sensor::Config.field(:heatpump_power) => 400 }, time:)
          end
        end
      end

      it 'takes the consumer away from each tier of the house' do
        described_class.call(thursday)

        expect(tier_value(thursday, 'heatpump_power', 'sum_tier2')).to be_within(0.1).of(3_200.0)
        expect(tier_value(thursday, 'house_power', 'sum_tier2')).to be_within(0.1).of(4_800.0)
      end
    end

    it 'removes the tiers of a day that loses them' do
      described_class.call(thursday)
      Price.tiered.update_all(tier_windows: [{ tier: 2, day_type: 'saturday', from: '00:00', to: '06:00' }]) # rubocop:disable Rails/SkipsModelValidations
      Summary.where(date: thursday).update_all(updated_at: 1.year.ago) # rubocop:disable Rails/SkipsModelValidations

      described_class.call(thursday)

      expect(tier_value(thursday, 'house_power', 'sum_tier2')).to be_nil
    end

    it 'writes nothing when the tariff changes during the build' do
      changed = false
      allow(Sensor::SummaryBuilder).to receive(:new).and_wrap_original do |original, *args, **kwargs|
        unless changed
          changed = true
          Price.tiered.sole.update!(windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '03:00' }])
        end
        original.call(*args, **kwargs)
      end

      expect(described_class.call(thursday)).to eq(0)
      expect(Summary.where(date: thursday)).to be_empty

      expect(described_class.call(thursday)).to eq(1)
      expect(tier_value(thursday, 'house_power', 'sum_tier2')).to be_within(0.1).of(2_916.7)
    end
  end

  context 'with a price of one tier' do
    it 'stores no tiers' do
      described_class.call(thursday..friday)

      expect(SummaryValue.where(aggregation: %w[sum_tier2 sum_tier3])).to be_empty
    end
  end
end
