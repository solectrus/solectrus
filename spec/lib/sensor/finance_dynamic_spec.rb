# The finance sensors on days with a dynamic price (#2150, #4947): the summary
# stores the money of each energy at the amounts of its quarter hours, in Wh
# times money per kWh (see Sensor::SummaryDynamic)
describe 'Finance sensors with a dynamic price' do # rubocop:disable RSpec/DescribeClass
  let(:date) { Date.new(2026, 10, 1) }
  let(:timeframe) { Timeframe.new(date.iso8601) }

  before do
    stub_feature(:heatpump, :car, :power_splitter, :finance_top10)
    travel_to Time.zone.local(2026, 10, 10, 12)
    Price.delete_all
    Price.create!(name: :electricity, starts_at: '2026-01-01', dynamic: true)
    Price.create!(name: :feed_in, starts_at: '2026-01-01', dynamic: true)

    create_summary(
      date:,
      values: [
        [:grid_import_power, :sum, 10_000],
        [:grid_import_power, :sum_dynamic, 2_500],
        [:house_power, :sum, 8_000],
        [:house_power, :sum_dynamic, 2_000],
        [:house_power, :sum_feed_in_dynamic, -200],
        [:house_power_grid, :sum, 5_000],
        [:house_power_grid, :sum_dynamic, 1_400],
        [:house_power_grid, :sum_feed_in_dynamic, 100],
        [:wallbox_power, :sum, 0],
        [:wallbox_power_grid, :sum, 0],
        [:heatpump_power, :sum, 0],
        [:heatpump_power_grid, :sum, 0],
        [:grid_export_power, :sum, 6_000],
        [:grid_export_power, :sum_feed_in_dynamic, 300],
        [:inverter_power, :sum, 9_000],
        [:inverter_power, :sum_feed_in_dynamic, 500],
        [:battery_charging_power, :sum, 0],
        [:battery_discharging_power, :sum, 0],
      ],
    )
  end

  def totals(*sensors)
    data = Sensor::Query::Total.new(timeframe) { |q| sensors.each { q.sum it } }.call
    sensors.index_with { data.public_send(it) }
  end

  it 'takes the stored money of the electricity price' do
    figures = totals(:grid_energy_costs, :house_costs_grid, :traditional_costs)

    expect(figures[:grid_energy_costs]).to be_within(1e-9).of(2.5)
    expect(figures[:house_costs_grid]).to be_within(1e-9).of(1.4)
    expect(figures[:traditional_costs]).to be_within(1e-9).of(2.0)
  end

  it 'takes the stored money of the feed-in price' do
    figures = totals(:grid_revenue, :opportunity_costs)

    expect(figures[:grid_revenue]).to be_within(1e-9).of(0.3)
    expect(figures[:opportunity_costs]).to be_within(1e-9).of(0.2)
  end

  # A negative amount gives a negative money of the PV share, so the money
  # is the difference without a clamp
  it 'keeps a negative money of the PV share' do
    expect(totals(:house_costs_pv)[:house_costs_pv]).to be_within(1e-9).of(-0.3)
  end

  it 'gives the same cost in Ruby' do
    expect(Price::Schedule.new.electricity_cost(date, 10, { sum_dynamic: 2.5 })).to be_within(1e-9).of(2.5)
  end

  # An exchange price: the VAT on top, and the other parts of the price as a
  # surcharge. The feed-in price pays a fee to the direct marketer.
  context 'with a factor and a surcharge' do
    before do
      Price.electricity.sole.update!(spot_factor: 1.19, spot_surcharge: 0.15)
      Price.feed_in.sole.update!(spot_surcharge: -0.01)
    end

    it 'prices the money at the spot prices with the factor and the surcharge' do
      figures = totals(:grid_energy_costs, :grid_revenue, :opportunity_costs)

      expect(figures[:grid_energy_costs]).to be_within(1e-9).of((2.5 * 1.19) + (10 * 0.15))
      expect(figures[:grid_revenue]).to be_within(1e-9).of(0.3 - (6 * 0.01))
      # The PV share of 3 kWh pays the fee as well
      expect(figures[:opportunity_costs]).to be_within(1e-9).of(0.2 - (3 * 0.01))
    end

    it 'gives the same cost in Ruby' do
      expect(Price::Schedule.new.electricity_cost(date, 10, { sum_dynamic: 2.5 })).to be_within(1e-9).of((2.5 * 1.19) + (10 * 0.15))
    end
  end

  # A day without the amounts of its quarter hours stores no money
  context 'with a day without the amounts' do
    let(:timeframe) { Timeframe.new('2026-10-02') }

    before do
      create_summary(date: Date.new(2026, 10, 2), values: [[:grid_import_power, :sum, 4_000], [:grid_export_power, :sum, 0]])
    end

    it 'gives the day no money' do
      figures = totals(:grid_energy_costs, :grid_revenue)

      expect(figures[:grid_energy_costs]).to be_nil
      expect(figures[:grid_revenue]).to eq(0)
    end

    # The fee falls due without the money of the energy
    it 'keeps the base fee in the grid costs' do
      Price.electricity.sole.update!(amount_per_month: 31)

      expect(totals(:grid_costs)[:grid_costs]).to be_within(1e-9).of(1)
    end
  end

  # October 2 has a fixed price again, which multiplies its energy
  context 'with a fixed price after a dynamic one' do
    let(:timeframe) { Timeframe.new('2026-10') }

    before do
      Price.create!(name: :electricity, starts_at: '2026-10-02', amount_per_kwh: 0.40)
      create_summary(date: Date.new(2026, 10, 2), values: [[:grid_import_power, :sum, 2_000]])
    end

    it 'prices each day by its price' do
      expect(totals(:grid_energy_costs)[:grid_energy_costs]).to be_within(1e-9).of((2 * 0.40) + 2.5)
    end
  end

  # The grid fee of tiers adds its differences on top: its tier 2 (0.02
  # against 0.08) lowers the price by 0.06
  context 'with a grid fee of tiers' do
    before do
      Price.create!(
        name: :grid_fee,
        starts_at: '2026-01-01',
        amount_per_kwh: 0.08,
        tier_amounts: [0.02],
        windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '04:00' }],
      )
      # The new price removed the summary
      create_summary(date:, values: [[:grid_import_power, :sum, 10_000], [:grid_import_power, :sum_dynamic, 2_500], [:grid_import_power, :sum_grid_fee_tier2, 3_000]])
    end

    it 'adds the difference of each tier of the grid fee' do
      expect(totals(:grid_energy_costs)[:grid_energy_costs]).to be_within(1e-9).of(2.5 - (3 * 0.06))
      expect(Price::Schedule.new.electricity_cost(date, 10, { sum_dynamic: 2.5, sum_grid_fee_tier2: 3 })).to be_within(1e-9).of(2.5 - (3 * 0.06))
    end
  end
end
