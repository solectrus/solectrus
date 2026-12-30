# What the bonuses of the supplier (see Bonus) change in the finance sensors
describe 'Finance sensors with a bonus' do # rubocop:disable RSpec/DescribeClass
  let(:february) { Date.new(2025, 2, 1) }
  let(:sensors) do
    %i[
      grid_energy_costs
      grid_costs
      total_costs
      solar_price
      traditional_costs
      savings
      battery_savings
      house_costs
      house_without_custom_costs
      heatpump_costs
      wallbox_costs
      custom_01_costs
    ]
  end

  before do
    stub_feature(:heatpump, :car, :power_splitter, :custom_consumer, :finance_top10)
    travel_to Time.zone.local(2025, 3, 10, 12)
    Price.delete_all
    Price.create!(name: :electricity, starts_at: '2024-01-01', amount_per_kwh: 0.30, amount_per_month: 14)
    Price.create!(name: :feed_in, starts_at: '2024-01-01', amount_per_kwh: 0.08)

    month_of_summaries(february) do |date|
      {
        inverter_power: 10_000,
        # The consumers, and what the battery lost of its grid energy
        grid_import_power: date.day.even? ? 10_500 : 6500,
        grid_export_power: 2000,
        house_power: 8000,
        house_power_grid: 4000,
        heatpump_power: 4000,
        heatpump_power_grid: 2000,
        wallbox_power: 6000,
        wallbox_power_grid: date.day.even? ? 4000 : 0,
        battery_charging_power: 3000,
        battery_charging_power_grid: 1000,
        battery_discharging_power: 2500,
        battery_discharging_power_grid: 500,
        custom_power_01: 2000,
        custom_power_01_grid: 1000,
      }
    end
  end

  def figures(timeframe = '2025-02', names = sensors)
    data = Sensor::Query::Total.new(Timeframe.new(timeframe)) { |q| names.each { q.sum it } }.call
    names.index_with { data.public_send(it) }
  end

  # { sensor => change } of each sensor that the bonus changes
  def change_by(category, amount, timeframe: '2025-02', **)
    before = figures(timeframe)
    create_bonus(category, february, amount, **)
    figures(timeframe).to_h { |name, value| [name, (value.to_f - before[name].to_f).round(4)] }.reject { |_, change| change.zero? }
  end

  # Each bonus lowers the grid costs. The one of a consumer lowers the costs of
  # this consumer alone, and only the one of the battery changes the savings.
  {
    car: { traditional_costs: -10, wallbox_costs: -10 },
    heatpump: { traditional_costs: -10, heatpump_costs: -10 },
    battery: { savings: 10, battery_savings: 10 },
  }.each do |category, changes|
    it "changes the figures of the #{category}" do
      expect(change_by(category, 10)).to eq(grid_energy_costs: -10, grid_costs: -10, total_costs: -10, solar_price: -10, **changes)
    end
  end

  # One year from February 1 has 365 days
  it 'lowers the base fee with a bonus of the contract, and so the costs of the house' do
    expect(change_by(:contract, 365, period_end: Date.new(2026, 1, 31))).to eq(grid_costs: -28, total_costs: -28, solar_price: -28, traditional_costs: -28, house_costs: -28, house_without_custom_costs: -28)
  end

  it 'adds up two bonuses of the contract on the same day' do
    create_bonus(:contract, february, 28)
    create_bonus(:contract, Date.new(2025, 2, 27), 10, period_end: Date.new(2025, 3, 8))

    expect(figures('2025-02', %i[contract_bonus grid_base_fee])).to eq(contract_bonus: 30, grid_base_fee: -16)
  end

  it 'shares the bonus of the contract out over its period, also without a base fee' do
    Price.electricity.sole.update!(amount_per_month: nil)
    create_bonus(:contract, february, 365, period_end: Date.new(2026, 1, 31))
    create_bonus(:contract, Date.new(2024, 2, 1), 366, period_end: Date.new(2025, 1, 31))
    create_summary(date: Date.new(2025, 1, 31), values: [[:grid_import_power, :sum, 1000]])
    create_summary(date: Date.new(2024, 1, 31), values: [[:grid_import_power, :sum, 1000]])

    expect(figures('2025-02', [:grid_base_fee])).to eq(grid_base_fee: -28)
    expect(figures('2025-01-31', [:grid_base_fee])).to eq(grid_base_fee: -1)
    expect(figures('2024-01-31', [:grid_base_fee])).to eq(grid_base_fee: 0)
  end

  # 336 per year are 28 per month, so 1 for each day of February
  describe 'with a flat reduction of the grid fee' do
    let(:names) { %i[grid_base_fee grid_fee_reduction contract_bonus] }

    it 'lowers the base fee, and so the costs of the house, but not the savings' do
      before = figures
      Price.grid_fee.create!(starts_at: '2025-01-01', reduction_per_year: 365)
      changes = figures.to_h { |name, value| [name, (value.to_f - before[name].to_f).round(4)] }.reject { |_, change| change.zero? }

      expect(changes).to eq(grid_costs: -28, total_costs: -28, solar_price: -28, traditional_costs: -28, house_costs: -28, house_without_custom_costs: -28)
    end

    it 'applies from its start and adds up with a bonus of the contract' do
      Price.grid_fee.create!(starts_at: '2025-02-15', reduction_per_year: 365)
      create_bonus(:contract, february, 28)

      expect(figures('2025-02', names).transform_values { it.round(4) }).to eq(grid_base_fee: 14 - 14 - 28, grid_fee_reduction: 14, contract_bonus: 28)
    end

    it 'shares the amount out over the days of a leap year' do
      Price.grid_fee.create!(starts_at: '2024-01-01', reduction_per_year: 366)
      create_summary(date: Date.new(2024, 2, 1), values: [[:grid_import_power, :sum, 1000]])

      expect(figures('2024-02-01', %i[grid_fee_reduction])[:grid_fee_reduction]).to be_within(0.0001).of(1)
    end

    it 'applies without a base fee' do
      Price.electricity.sole.update!(amount_per_month: nil)
      Price.grid_fee.create!(starts_at: '2025-01-01', reduction_per_year: 365)

      expect(figures('2025-02', names).transform_values { it.round(4) }).to eq(grid_base_fee: -28, grid_fee_reduction: 28, contract_bonus: 0)
    end

    # An entry with the reduction alone has no amount per kWh
    it 'keeps the energy costs next to the tiers of an earlier entry' do
      Price.grid_fee.create!(starts_at: '2024-01-01', amount_per_kwh: 0.08, tier_amounts: [0.02], windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }])
      Price.grid_fee.create!(starts_at: '2025-01-01', reduction_per_year: 365)

      expect(Price::Schedule.new.electricity_amount_at(february.in_time_zone)).to eq(0.30)
      # The end of the tiers deletes the summaries from its day on
      create_summary(date: february, values: [[:grid_import_power, :sum, 10_000]])
      expect(figures(february.iso8601, %i[grid_energy_costs grid_base_fee])).to match(grid_energy_costs: be_within(0.001).of(3), grid_base_fee: be_within(0.001).of(-0.5))
    end

    it 'has its part in the last hours' do
      travel_to Time.zone.local(2025, 2, 10)
      Price.grid_fee.create!(starts_at: '2025-01-01', reduction_per_year: 365)
      add_influx_point(name: Sensor::Config.measurement(:grid_import_power), fields: { Sensor::Config.field(:grid_import_power) => 2000.0 }, time: 1.hour.ago)

      expect(figures('P24H', %i[grid_base_fee grid_fee_reduction])).to match(grid_base_fee: be_within(0.001).of(-0.5), grid_fee_reduction: be_within(0.001).of(1))
    end
  end

  # The month, its days and a range over its end give the same costs
  it 'gives the same costs for a month and for the sum of its days' do
    names = %i[grid_costs house_costs house_without_custom_costs custom_01_costs heatpump_costs wallbox_costs battery_savings]
    create_bonus(:heatpump, february, 23.8)
    create_bonus(:car, february, 10)
    create_bonus(:contract, february, 120, period_end: Date.new(2026, 1, 31))
    create_summary(date: Date.new(2025, 3, 1), values: [[:grid_import_power, :sum, 1000]])
    month = figures('2025-02', names - %i[house_without_custom_costs])
    days = february.all_month.map { figures(it.iso8601, month.keys) }

    month.each { |name, value| expect(days.sum { it[name].to_f }).to be_within(0.001).of(value) }
    expect(figures('2025-02-01..2025-03-01', [:wallbox_costs])).to match(wallbox_costs: be_within(0.001).of(month[:wallbox_costs]))
  end

  # Only the pages of the consumers need a sponsorship
  it 'lowers the grid costs without a sponsorship' do
    stub_feature
    create_bonus(:battery, february, 23.8)
    create_bonus(:car, february, 10)

    expect(figures('2025-02', [:grid_energy_costs])).to match(grid_energy_costs: be_within(0.001).of((238 * 0.30) - 33.8))
  end

  # 14 days with the same grid energy share the bonus
  it 'gives a day its part' do
    expect(change_by(:car, 28, timeframe: '2025-02-10')).to include(wallbox_costs: -2, grid_costs: -2)
  end

  it 'names the amount of all bonuses and of each consumer' do
    create_bonus(:battery, february, 10)
    create_bonus(:car, february, 28)

    amounts = figures('2025-02', %i[grid_bonus wallbox_bonus heatpump_bonus])
    expect(amounts.transform_values { it.round(3) }).to eq(grid_bonus: 38, wallbox_bonus: 28, heatpump_bonus: 0)
  end

  it 'names the amount of the contract on its own' do
    create_bonus(:contract, february, 365, period_end: Date.new(2026, 1, 31))

    expect(figures('2025-02', %i[contract_bonus grid_bonus])).to eq(contract_bonus: 28, grid_bonus: 0)
  end

  it 'changes no other month' do
    create_summary(date: Date.new(2025, 1, 31), values: [[:grid_import_power, :sum, 1000]])

    expect(change_by(:battery, 10, timeframe: '2025-01')).to be_empty
  end

  it 'counts in the ranking' do
    savings = -> { Sensor::Query::Ranking.new(:savings, period: :month, start: february, stop: february.end_of_month).call.sole[:value] }
    before = savings.call
    create_bonus(:battery, february, 10)

    expect(savings.call).to be_within(0.001).of(before + 10)
  end

  # The last hours calculate from InfluxDB, where a bonus has no part
  it 'leaves the last hours without a bonus' do
    travel_to Time.zone.local(2025, 3, 1)
    add_influx_point(name: Sensor::Config.measurement(:grid_import_power), fields: { Sensor::Config.field(:grid_import_power) => 2000.0 }, time: 2.hours.ago)
    add_influx_point(name: Sensor::Config.measurement(:grid_import_power), fields: { Sensor::Config.field(:grid_import_power) => 2000.0 }, time: 1.hour.ago)
    costs = -> { figures('P24H', %i[grid_energy_costs grid_bonus]) }
    before = costs.call
    create_bonus(:battery, february, 28)

    expect(before[:grid_energy_costs]).to be_within(0.01).of(0.6)
    expect(costs.call).to eq(before.merge(grid_bonus: 0))
  end

  # It does not depend on the energy, so the last hours have their part
  it 'has the bonus of the contract in the last hours' do
    travel_to Time.zone.local(2025, 3, 10)
    add_influx_point(name: Sensor::Config.measurement(:grid_import_power), fields: { Sensor::Config.field(:grid_import_power) => 2000.0 }, time: 1.hour.ago)
    fee = -> { figures('P24H', %i[grid_base_fee contract_bonus]) }
    before = fee.call
    create_bonus(:contract, february, 365, period_end: Date.new(2026, 1, 31))

    expect(before[:contract_bonus]).to eq(0)
    expect(fee.call).to match(contract_bonus: be_within(0.001).of(1), grid_base_fee: be_within(0.001).of(before[:grid_base_fee].to_f - 1))
  end
end
