# The figures of the finance sensors on a fixed set of summaries and prices,
# with a tariff of one tier. They were recorded before the price tiers came
# (#6250) and must not move: the tiers change the formulas of the finance
# sensors, but a tariff without tiers gives the same money as before.
#
# battery_savings is the one exception. It now adds the grid energy that
# leaves the battery and takes away the grid energy that went into it, so
# its figures moved once, on purpose.
#
# RECORD=1 writes the figures as they are now into the file.
describe 'Figures of the finance sensors' do # rubocop:disable RSpec/DescribeClass
  let(:file) { Rails.root.join('spec', 'lib', 'sensor', 'finance_figures.json') }

  let(:fields) do
    %i[
      inverter_power
      grid_import_power
      grid_export_power
      house_power
      house_power_grid
      heatpump_power
      heatpump_power_grid
      wallbox_power
      wallbox_power_grid
      battery_charging_power
      battery_charging_power_grid
      battery_discharging_power
      battery_discharging_power_grid
      custom_power_01
      custom_power_01_grid
    ]
  end

  # Days of three months and of the year before
  let(:days) do
    [Date.new(2024, 12, 30), Date.new(2024, 12, 31)] +
      (Date.new(2025, 1, 1)..Date.new(2025, 1, 31)).to_a +
      (Date.new(2025, 2, 1)..Date.new(2025, 2, 28)).step(3).to_a +
      [Date.new(2025, 3, 1), Date.new(2025, 3, 2)]
  end

  let(:sensors) do
    %i[
      grid_energy_costs
      grid_base_fee
      grid_costs
      grid_revenue
      grid_balance
      traditional_costs
      opportunity_costs
      total_costs
      solar_price
      savings
      battery_savings
      house_costs
      house_costs_grid
      house_costs_pv
      heatpump_costs
      heatpump_costs_grid
      heatpump_costs_pv
      wallbox_costs
      wallbox_costs_grid
      wallbox_costs_pv
      custom_01_costs
      custom_01_costs_grid
      custom_01_costs_pv
      house_without_custom_costs
    ]
  end

  before do
    stub_feature(:heatpump, :car, :power_splitter, :custom_consumer, :finance_top10)
    travel_to Time.zone.local(2025, 3, 10, 12)

    Price.create!(name: :electricity, starts_at: '2024-01-01', amount_per_kwh: 0.3012)
    Price.create!(name: :electricity, starts_at: '2025-02-10', amount_per_kwh: 0.2789, amount_per_month: 12.5)
    Price.create!(name: :feed_in, starts_at: '2024-01-01', amount_per_kwh: 0.0811)

    # Values from a fixed seed. A grid share stays within its consumer, as the
    # corrector keeps it.
    random = Random.new(6250)
    days.each do |date|
      values = fields.index_with { (random.rand * 20_000).round(1) }
      values.each_key do |field|
        next unless field.end_with?('_grid')

        values[field] = (values[field.to_s.delete_suffix('_grid').to_sym] * random.rand).round(1)
      end
      create_summary(date:, values: values.map { |field, value| [field, :sum, value] })
    end
  end

  # { "totals" => { timeframe => { sensor => value } },
  #   "ranking" => { "sensor/period" => [[date, value], ...] } }
  def figures
    totals =
      %w[2025-01-15 2025-01 2025-02 2025 2024].index_with do |timeframe|
        data = Sensor::Query::Total.new(Timeframe.new(timeframe)) { |q| sensors.each { q.sum it } }.call
        sensors.to_h { [it.to_s, data.public_send(it)] }
      end
    ranking =
      %i[grid_costs grid_revenue savings total_costs].product(%w[day month]).to_h do |sensor, period|
        list = Sensor::Query::Ranking.new(sensor, period: period.to_sym, start: Date.new(2024, 1, 1), stop: Date.new(2025, 12, 31)).call
        ["#{sensor}/#{period}", list.map { [it[:date].iso8601, it[:value]] }]
      end

    { 'totals' => totals, 'ranking' => ranking }
  end

  it 'gives the recorded figures' do
    current = figures
    File.write(file, "#{JSON.pretty_generate(current)}\n") if ENV['RECORD']
    recorded = JSON.parse(file.read)

    expect(current['totals']).to eq(recorded['totals'])
    expect(current['ranking']).to eq(recorded['ranking'])
  end
end
