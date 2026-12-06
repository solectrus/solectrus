# The finance sensors on days with a tariff of more than one tier (#6250):
# every kWh costs the amount of its tier
describe 'Finance sensors with price tiers' do # rubocop:disable RSpec/DescribeClass
  let(:date) { Date.new(2026, 10, 1) }
  let(:timeframe) { Timeframe.new(date.iso8601) }
  # The grid fee of tiers and its energy, in a context of its own
  let(:grid_fee) { nil }
  let(:grid_fee_values) { [] }

  before do
    stub_feature(:heatpump, :car, :power_splitter, :finance_top10)
    travel_to Time.zone.local(2026, 10, 10, 12)
    Price.delete_all
    Price.create!(name: :feed_in, starts_at: '2026-01-01', amount_per_kwh: 0.08)
    Price.create!(
      name: :electricity,
      starts_at: '2026-01-01',
      amount_per_kwh: 0.30,
      tier_amounts: [0.20, 0.10],
      windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }, { tier: 3, day_type: 'weekday', from: '13:00', to: '15:00' }],
    )
    Price.create!(name: :grid_fee, starts_at: '2026-01-01', **grid_fee) if grid_fee

    create_summary(
      date:,
      values: [
        [:grid_import_power, :sum, 10_000],
        [:grid_import_power, :sum_tier2, 4_000],
        [:grid_import_power, :sum_tier3, 1_000],
        [:house_power, :sum, 8_000],
        [:house_power, :sum_tier2, 2_000],
        [:house_power, :sum_tier3, 1_000],
        [:house_power_grid, :sum, 5_500],
        [:house_power_grid, :sum_tier2, 1_500],
        [:house_power_grid, :sum_tier3, 1_000],
        [:wallbox_power, :sum, 5_000],
        [:wallbox_power, :sum_tier2, 3_000],
        [:wallbox_power, :sum_tier3, 0],
        [:wallbox_power_grid, :sum, 4_000],
        [:wallbox_power_grid, :sum_tier2, 1_500],
        [:wallbox_power_grid, :sum_tier3, 500],
        [:heatpump_power, :sum, 0],
        [:heatpump_power_grid, :sum, 0],
        [:battery_charging_power, :sum, 3_000],
        [:battery_charging_power_grid, :sum, 1_000],
        [:battery_charging_power_grid, :sum_tier2, 1_000],
        [:battery_discharging_power, :sum, 2_500],
        [:battery_discharging_power, :sum_tier3, 500],
        [:battery_discharging_power_grid, :sum, 500],
        [:battery_discharging_power_grid, :sum_tier3, 500],
        [:grid_export_power, :sum, 0],
        [:inverter_power, :sum, 0],
        *grid_fee_values,
      ],
    )
  end

  def totals(*sensors)
    data = Sensor::Query::Total.new(timeframe) { |q| sensors.each { q.sum it } }.call
    sensors.index_with { data.public_send(it) }
  end

  it 'prices each tier at its amount' do
    figures = totals(:grid_energy_costs, :house_costs_grid, :wallbox_costs_grid, :traditional_costs)

    # tier 1: 5 kWh at 0.30, tier 2: 4 kWh at 0.20, tier 3: 1 kWh at 0.10
    expect(figures[:grid_energy_costs]).to be_within(1e-9).of(2.40)
    expect(figures[:house_costs_grid]).to be_within(1e-9).of((3 * 0.30) + (1.5 * 0.20) + (1 * 0.10))
    expect(figures[:wallbox_costs_grid]).to be_within(1e-9).of((2 * 0.30) + (1.5 * 0.20) + (0.5 * 0.10))
    expect(figures[:traditional_costs]).to be_within(1e-9).of((7 * 0.30) + (5 * 0.20) + (1 * 0.10))
  end

  # The grid shares of the consumers add up to the grid import and the grid
  # discharge of the battery in each tier, as the corrector keeps them
  it 'gives the grid energy costs as the costs of the consumers minus the grid term of the battery' do
    figures = totals(:grid_energy_costs, :house_costs_grid, :wallbox_costs_grid, :heatpump_costs_grid, :battery_savings)
    consumers = figures.values_at(:house_costs_grid, :wallbox_costs_grid, :heatpump_costs_grid).sum
    # The PV share of the discharge (2 kWh in tier 1) minus the PV share of the
    # charge at the feed-in price
    pv_part = (2 * 0.30) - (2 * 0.08)
    # 0.5 kWh of grid energy out in tier 3, 1 kWh in in tier 2
    grid_term = figures[:battery_savings] - pv_part

    expect(grid_term).to be_within(1e-9).of((0.5 * 0.10) - (1 * 0.20))
    expect(consumers - grid_term).to be_within(1e-9).of(figures[:grid_energy_costs])
  end

  # The grid fee is a layer on top: its tier 1 adds nothing, its tier 2
  # (NT, 0.02 against 0.08) lowers the price by 0.06, its tier 3 (HT, 0.12)
  # raises it by 0.04
  context 'with a grid fee of tiers' do
    let(:grid_fee) do
      {
        amount_per_kwh: 0.08,
        tier_amounts: [0.02, 0.12],
        windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '04:00' }, { tier: 3, day_type: 'weekday', from: '17:00', to: '20:00' }],
      }
    end
    let(:grid_fee_values) do
      [
        [:grid_import_power, :sum_grid_fee_tier2, 3_000],
        [:grid_import_power, :sum_grid_fee_tier3, 2_000],
        [:house_power_grid, :sum_grid_fee_tier2, 1_000],
        [:house_power_grid, :sum_grid_fee_tier3, 1_500],
        [:wallbox_power_grid, :sum_grid_fee_tier2, 2_000],
        [:wallbox_power_grid, :sum_grid_fee_tier3, 500],
      ]
    end

    it 'adds the difference of each tier of the grid fee' do
      figures = totals(:grid_energy_costs, :house_costs_grid, :wallbox_costs_grid)

      expect(figures[:grid_energy_costs]).to be_within(1e-9).of(2.40 - (3 * 0.06) + (2 * 0.04))
      expect(figures[:house_costs_grid]).to be_within(1e-9).of((3 * 0.30) + (1.5 * 0.20) + (1 * 0.10) - (1 * 0.06) + (1.5 * 0.04))
      expect(figures[:wallbox_costs_grid]).to be_within(1e-9).of((2 * 0.30) + (1.5 * 0.20) + (0.5 * 0.10) - (2 * 0.06) + (0.5 * 0.04))
    end

    it 'takes the amounts of the grid fee in its month' do
      Price.grid_fee.sole.update!(season_amounts: { '10' => [nil, 0.05] })

      expect(totals(:grid_energy_costs)[:grid_energy_costs]).to be_within(1e-9).of(2.40 - (3 * 0.03) + (2 * 0.04))
    end

    it 'ranks the days with the grid fee' do
      ranking = Sensor::Query::Ranking.new(:grid_costs, period: :day, start: date, stop: date).call

      expect(ranking.first[:value]).to be_within(1e-9).of(2.40 - (3 * 0.06) + (2 * 0.04))
    end
  end

  it 'ranks the days by the money of their tiers' do
    ranking = Sensor::Query::Ranking.new(:grid_costs, period: :day, start: date, stop: date).call

    expect(ranking.first[:value]).to be_within(1e-9).of(2.40)
  end

  # Each day takes the amounts of its own price: October 2 a price without
  # tiers, October 3 a price of two tiers
  context 'with a month of more than one price' do
    let(:timeframe) { Timeframe.new('2026-10') }

    before do
      Price.create!(name: :electricity, starts_at: '2026-10-02', amount_per_kwh: 0.40)
      Price.create!(
        name: :electricity,
        starts_at: '2026-10-03',
        amount_per_kwh: 0.35,
        tier_amounts: [0.25],
        windows: [{ tier: 2, day_type: 'saturday', from: '00:00', to: '06:00' }],
      )

      create_summary(date: Date.new(2026, 10, 2), values: [[:grid_import_power, :sum, 2_000]])
      create_summary(date: Date.new(2026, 10, 3), values: [[:grid_import_power, :sum, 3_000], [:grid_import_power, :sum_tier2, 1_000]])
    end

    it 'prices each day by the tiers of its price' do
      expect(totals(:grid_energy_costs)[:grid_energy_costs]).to be_within(1e-9).of((2 * 0.40) + 2.40 + (2 * 0.35) + (1 * 0.25))
    end
  end

  # October has amounts of its own: 0.40 in tier 1 and 0.05 in tier 3.
  # September 1 has the amounts of the price.
  context 'with amounts of some months' do
    let(:timeframe) { Timeframe.new('2026') }

    before do
      Price.electricity.sole.update!(season_amounts: { '10' => [0.40, nil, 0.05] })
      create_summary(date: Date.new(2026, 9, 1), values: [[:grid_import_power, :sum, 2_000], [:grid_import_power, :sum_tier2, 1_000]])
    end

    it 'prices each day by the amounts of its month' do
      october = (5 * 0.40) + (4 * 0.20) + (1 * 0.05)
      september = (1 * 0.30) + (1 * 0.20)

      expect(totals(:grid_energy_costs)[:grid_energy_costs]).to be_within(1e-9).of(october + september)
    end

    it 'ranks the days by the amounts of their month' do
      ranking = Sensor::Query::Ranking.new(:grid_costs, period: :day, start: Date.new(2026, 9, 1), stop: date).call

      expect(ranking.first[:value]).to be_within(1e-9).of((5 * 0.40) + (4 * 0.20) + (1 * 0.05))
    end
  end
end
