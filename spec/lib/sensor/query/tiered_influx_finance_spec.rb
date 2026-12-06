# The finance sensors from InfluxDB with a tariff of tiers (#6250): the
# hourly totals price each tier at its amount, a point of a chart takes the
# amount of the tier of its bucket
describe 'Finance from InfluxDB with price tiers' do # rubocop:disable RSpec/DescribeClass
  # A Thursday, tier 2 from 22:00
  let(:now) { Time.zone.local(2026, 10, 1, 23, 0) }

  # 1000 W of grid import every minute of the last two hours, by the minutes
  # before now
  let(:grid_import) { (0..120).index_with(1000) }

  before do
    travel_to now
    Price.delete_all
    Price.create!(
      name: :electricity,
      starts_at: '2026-01-01',
      amount_per_kwh: 0.30,
      tier_amounts: [0.10],
      windows: [{ tier: 2, day_type: 'weekday', from: '22:00', to: '24:00' }],
    )

    influx_batch do
      grid_import.each do |minute, watt|
        add_influx_point(
          name: Sensor::Config.measurement(:grid_import_power),
          fields: { Sensor::Config.field(:grid_import_power) => watt },
          time: now - minute.minutes,
        )
      end
    end
  end

  describe Sensor::Query::Helpers::Influx::Total do
    subject(:data) do
      described_class.new(Timeframe.new('P2H')) do |q|
        q.sum :grid_import_power
        q.sum :grid_energy_costs
      end.call
    end

    it 'prices each tier at its amount' do
      # The samples of 22:00-22:59 are tier 2 (59 minutes). Tier 1 is the rest
      # of the total, with the segment between the samples around 22:00.
      tier2 = 1000 * 59 / 60.0
      tier1 = data.grid_import_power - tier2

      expect(data.grid_energy_costs).to be_within(0.0001).of(((tier1 * 0.30) + (tier2 * 0.10)) / 1000)
    end

    it 'takes the amounts of the month' do
      Price.electricity.sole.update!(season_amounts: { '10' => [0.40, 0.05] })
      tier2 = 1000 * 59 / 60.0
      tier1 = data.grid_import_power - tier2

      expect(data.grid_energy_costs).to be_within(0.0001).of(((tier1 * 0.40) + (tier2 * 0.05)) / 1000)
    end

    # 1000 W before 22:00 and 3000 W after it, every ten minutes from 21:05.
    # The segment between 21:55 and 22:05 is split at 22:00, where the value
    # is 2000 W.
    context 'with samples around a boundary' do
      let(:grid_import) { (5..115).step(10).index_with { it > 60 ? 1000 : 3000 } }

      it 'splits the segment at the boundary' do
        tier2 = (3000 * 50 / 60.0) + ((2000 + 3000) / 2.0 * 5 / 60)
        tier1 = data.grid_import_power - tier2

        expect(tier1).to be_within(0.01).of((1000 * 50 / 60.0) + ((1000 + 2000) / 2.0 * 5 / 60))
        expect(data.grid_energy_costs).to be_within(0.0001).of(((tier1 * 0.30) + (tier2 * 0.10)) / 1000)
      end
    end

    # The grid fee lowers the price from 22:30 by 0.06 (0.02 against 0.08),
    # on top of tier 2 of the electricity price
    context 'with a grid fee of tiers' do
      before do
        Price.create!(
          name: :grid_fee,
          starts_at: '2026-01-01',
          amount_per_kwh: 0.08,
          tier_amounts: [0.02],
          windows: [{ tier: 2, day_type: 'weekday', from: '22:30', to: '24:00' }],
        )
      end

      it 'adds the difference of the tier of the grid fee' do
        tier2 = 1000 * 59 / 60.0
        tier1 = data.grid_import_power - tier2
        grid_fee_tier2 = 1000 * 29 / 60.0

        expect(data.grid_energy_costs).to be_within(0.0001).of(((tier1 * 0.30) + (tier2 * 0.10) - (grid_fee_tier2 * 0.06)) / 1000)
      end
    end

    # The house power of InfluxDB holds the heat pump, which the test
    # configuration excludes from the house (INFLUX_EXCLUDE_FROM_HOUSE_POWER)
    context 'with a consumer excluded from the house' do
      subject(:data) do
        described_class.new(Timeframe.new('P2H')) do |q|
          q.sum :house_power
          q.sum :heatpump_power
          q.sum :traditional_costs
        end.call
      end

      before do
        influx_batch do
          (0..120).each do |minute|
            time = now - minute.minutes
            add_influx_point(name: Sensor::Config.measurement(:house_power), fields: { Sensor::Config.field(:house_power) => 1000 }, time:)
            add_influx_point(name: Sensor::Config.measurement(:heatpump_power), fields: { Sensor::Config.field(:heatpump_power) => 400 }, time:)
          end
        end
      end

      it 'prices the consumption of each tier once' do
        total = data.house_power + data.heatpump_power
        tier2 = 1000 * 59 / 60.0

        expect(data.traditional_costs).to be_within(0.0001).of((((total - tier2) * 0.30) + (tier2 * 0.10)) / 1000)
      end
    end

    # The same amount in both tiers must give the figures of one tier, also
    # for a sensor whose calculation is not linear, like the battery savings.
    # The battery charges with a grid share before 22:00 and discharges with
    # one after it.
    context 'with the same amount in each tier' do
      subject(:data) do
        described_class.new(Timeframe.new('P2H')) do |q|
          q.sum :grid_import_power
          q.sum :house_power
          q.sum :grid_energy_costs
          q.sum :traditional_costs
          q.sum :battery_savings
        end.call
      end

      let(:figures) { %i[grid_energy_costs traditional_costs battery_savings] }

      before do
        stub_feature(:power_splitter)
        Price.electricity.sole.update!(tier_amounts: [0.30])
        Price.create!(name: :feed_in, starts_at: '2026-01-01', amount_per_kwh: 0.08)

        influx_batch do
          (0..120).each do |minute|
            time = now - minute.minutes
            evening = time < Time.zone.local(2026, 10, 1, 22)
            {
              house_power: 1200,
              battery_charging_power: evening ? 2000 : 0,
              battery_charging_power_grid: evening ? 500 : 0,
              battery_discharging_power: evening ? 0 : 1500,
              battery_discharging_power_grid: evening ? 0 : 300,
            }.each do |sensor, watt|
              add_influx_point(name: Sensor::Config.measurement(sensor), fields: { Sensor::Config.field(sensor) => watt }, time:)
            end
          end
        end
      end

      it 'gives the figures of one tier' do
        tiered = figures.index_with { data.public_send(it) }
        Price.electricity.sole.update!(tier_count: 1)
        single = described_class.new(Timeframe.new('P2H')) { |q| figures.each { q.sum(it) } }.call

        expect(tiered[:battery_savings]).not_to be_zero
        figures.each { expect(tiered[it]).to be_within(0.000001).of(single.public_send(it)) }
      end
    end

    # Self-consumption before 22:00, more feed-in than PV after it
    context 'with a sensor without the electricity price' do
      subject(:data) do
        described_class.new(Timeframe.new('P2H')) do |q|
          q.sum :inverter_power
          q.sum :grid_export_power
          q.sum :opportunity_costs
        end.call
      end

      before do
        Price.create!(name: :feed_in, starts_at: '2026-01-01', amount_per_kwh: 0.08)

        influx_batch do
          (0..120).each do |minute|
            time = now - minute.minutes
            evening = time < Time.zone.local(2026, 10, 1, 22)
            add_influx_point(name: Sensor::Config.measurement(:inverter_power_1), fields: { Sensor::Config.field(:inverter_power_1) => evening ? 1000 : 0 }, time:)
            add_influx_point(name: Sensor::Config.measurement(:grid_export_power), fields: { Sensor::Config.field(:grid_export_power) => evening ? 0 : 500 }, time:)
          end
        end
      end

      it 'prices the whole timeframe at once, like the daily sums' do
        expected = [data.inverter_power - data.grid_export_power, 0].max * 0.08 / 1000

        expect(data.opportunity_costs).to be_within(0.0001).of(expected)
      end
    end
  end

  describe Sensor::Query::Series do
    subject(:data) { described_class.new(%i[grid_import_power grid_costs], Timeframe.new('P2H')).call }

    it 'gives each point the amount of the tier of its bucket' do
      costs = data.grid_costs(:avg, :avg).compact

      expect(costs.select { |time, _| time <= Time.zone.local(2026, 10, 1, 22) }.values).to all(be_within(0.0001).of(0.30))
      expect(costs.select { |time, _| time > Time.zone.local(2026, 10, 1, 22, 5) }.values).to all(be_within(0.0001).of(0.10))
    end

    it 'gives each point the amount of its month' do
      Price.electricity.sole.update!(season_amounts: { '10' => [nil, 0.05] })
      costs = data.grid_costs(:avg, :avg).compact

      expect(costs.select { |time, _| time > Time.zone.local(2026, 10, 1, 22, 5) }.values).to all(be_within(0.0001).of(0.05))
    end

    context 'with a grid fee of tiers' do
      before do
        Price.create!(
          name: :grid_fee,
          starts_at: '2026-01-01',
          amount_per_kwh: 0.08,
          tier_amounts: [0.02],
          windows: [{ tier: 2, day_type: 'weekday', from: '22:30', to: '24:00' }],
        )
      end

      it 'gives each point the difference of the tier of the grid fee as well' do
        costs = data.grid_costs(:avg, :avg).compact

        expect(costs.select { |time, _| time > Time.zone.local(2026, 10, 1, 22, 35) }.values).to all(be_within(0.0001).of(0.04))
      end
    end
  end

  # A new electricity price and a new feed-in price from Friday 00:00. The
  # timeframe from Thursday 21:00 to Friday 01:00 has tier 1 of the old
  # price (21:00-22:00), tier 2 of the old price (22:00-24:00) and tier 1 of
  # the new price (00:00-01:00). 1000 W of grid import and 500 W of feed-in.
  context 'with a change of the prices in the timeframe' do
    let(:now) { Time.zone.local(2026, 10, 2, 1, 0) }
    let(:grid_import) { (0..240).index_with(1000) }

    before do
      Price.create!(
        name: :electricity,
        starts_at: '2026-10-02',
        amount_per_kwh: 0.40,
        tier_amounts: [0.20],
        windows: [{ tier: 2, day_type: 'weekday', from: '22:00', to: '24:00' }],
      )
      Price.create!(name: :feed_in, starts_at: '2026-01-01', amount_per_kwh: 0.08)
      Price.create!(name: :feed_in, starts_at: '2026-10-02', amount_per_kwh: 0.05)

      influx_batch do
        (0..240).each do |minute|
          add_influx_point(name: Sensor::Config.measurement(:grid_export_power), fields: { Sensor::Config.field(:grid_export_power) => 500 }, time: now - minute.minutes)
        end
      end
    end

    describe Sensor::Query::Helpers::Influx::Total do
      subject(:data) do
        described_class.new(Timeframe.new('P4H')) do |q|
          q.sum :grid_import_power
          q.sum :grid_energy_costs
          q.sum :grid_revenue
        end.call
      end

      # The samples end at 00:59, so the new price has 59 minutes
      it 'prices each part with its prices' do
        expect(data.grid_energy_costs).to be_within(0.0001).of(((1000 * 0.30) + (2000 * 0.10) + (1000 * 59 / 60.0 * 0.40)) / 1000)
        expect(data.grid_revenue).to be_within(0.0001).of(((500 * 3 * 0.08) + (500 * 59 / 60.0 * 0.05)) / 1000)
      end

      it 'keeps the energy of the timeframe' do
        expect(data.grid_import_power).to be_within(0.01).of(1000 * 239 / 60.0)
      end
    end

    describe Sensor::Query::Series do
      subject(:data) { described_class.new(%i[grid_export_power grid_revenue], Timeframe.new('P4H')).call }

      it 'gives each point the prices of its date' do
        revenue = data.grid_revenue(:avg, :avg).compact

        expect(revenue.select { |time, _| time < Time.zone.local(2026, 10, 1, 23, 55) }.values).to all(be_within(0.0001).of(0.04))
        expect(revenue.select { |time, _| time > Time.zone.local(2026, 10, 2, 0, 10) }.values).to all(be_within(0.0001).of(0.025))
      end
    end
  end
end
