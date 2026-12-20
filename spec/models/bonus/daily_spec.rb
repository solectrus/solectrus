describe Bonus::Daily do
  let(:february) { Date.new(2025, 2, 1) }

  # { [date, category] => amount }
  def amounts(dates = february.all_month)
    ApplicationRecord.connection.select_rows(described_class.sql(dates)).each_with_object(Hash.new(0)) do |(date, category, amount), result|
      result[[date.to_date, category.to_sym]] += amount
    end
  end

  before { travel_to Time.zone.local(2025, 3, 10, 12) }

  it 'is empty without a bonus' do
    expect(amounts).to be_empty
  end

  it 'shares the amount out by the grid energy of the consumer' do
    month_of_summaries(february) { |date| { wallbox_power_grid: { 5 => 30_000, 6 => 10_000 }.fetch(date.day, 0), grid_import_power: 1000 } }
    create_bonus(:car, february, 40)

    expect(amounts[[Date.new(2025, 2, 5), :car]]).to be_within(0.0001).of(30)
    expect(amounts[[Date.new(2025, 2, 6), :car]]).to be_within(0.0001).of(10)
    expect(amounts[[Date.new(2025, 2, 7), :car]]).to eq(0)
  end

  it 'gives each day the same part without grid energy in the period' do
    month_of_summaries(february) { { grid_import_power: 1000 } }
    create_bonus(:battery, february, 28)

    expect(amounts.values).to all(be_within(0.0001).of(1))
  end

  it 'adds up several bonuses of the same consumer and period' do
    month_of_summaries(february) { { heatpump_power_grid: 1000 } }
    create_bonus(:heatpump, february, 10)
    create_bonus(:heatpump, february, 18)

    expect(amounts.values.sum).to be_within(0.0001).of(28)
  end

  it 'shares the amount out over a period from one month to the next' do
    period = Date.new(2025, 1, 12)..Date.new(2025, 2, 11)
    energy = { 20 => 30_000, 5 => 10_000 }
    period.each { |date| create_summary(date:, values: [[:wallbox_power_grid, :sum, energy.fetch(date.day, 0)]]) }
    create_summary(date: Date.new(2025, 2, 20), values: [[:wallbox_power_grid, :sum, 50_000]])
    create_bonus(:car, period.begin, 40, period_end: period.end)

    expect(amounts(period)[[Date.new(2025, 1, 20), :car]]).to be_within(0.0001).of(30)
    expect(amounts[[Date.new(2025, 2, 5), :car]]).to be_within(0.0001).of(10)
    expect(amounts).not_to have_key([Date.new(2025, 2, 20), :car])
  end

  it 'adds up two periods that overlap' do
    month_of_summaries(february) { { heatpump_power_grid: 1000 } }
    create_bonus(:heatpump, february, 28)
    create_bonus(:heatpump, Date.new(2025, 2, 10), 4, period_end: Date.new(2025, 2, 11))

    expect(amounts[[Date.new(2025, 2, 9), :heatpump]]).to be_within(0.0001).of(1)
    expect(amounts[[Date.new(2025, 2, 10), :heatpump]]).to be_within(0.0001).of(3)
  end

  it 'counts only a period with a summary for each day' do
    month_of_summaries(february) { { grid_import_power: 1000 } }
    create_bonus(:heatpump, february, 28)
    Summary.find(Date.new(2025, 2, 10)).delete

    expect(amounts).to be_empty
  end

  it 'starts the month of the installation with its first day' do
    (Date.new(2020, 11, 27)..Date.new(2020, 11, 30)).each { create_summary(date: it, values: [[:grid_import_power, :sum, 1000]]) }
    month = Date.new(2020, 11, 1)
    create_bonus(:heatpump, month, 8)

    expect(amounts(month.all_month).values).to eq([2.0] * 4)
  end

  it 'leaves out a bonus of the contract' do
    month_of_summaries(february) { { grid_import_power: 1000 } }
    create_bonus(:contract, february, 120, period_end: Date.new(2026, 1, 31))

    expect(amounts).to be_empty
  end
end
