# The build of the summaries on days with a dynamic price (#2150, #4947):
# the money of each energy at the amounts of its quarter hours
describe Sensor::Summarizer do
  let(:date) { Date.new(2026, 10, 1) }

  before do
    travel_to Time.zone.local(2026, 10, 10, 12)
    stub_feature(:power_splitter)
    Price.delete_all
    Price.create!(name: :feed_in, starts_at: '2026-01-01', amount_per_kwh: 0.08)
    Price.create!(name: :electricity, starts_at: '2026-01-01', dynamic: true)

    # 1000 W of grid import into the house every five minutes, all of it from
    # the grid
    sensors = %i[grid_import_power house_power house_power_grid]
    influx_batch do
      (0...288).each do |slot|
        time = date.in_time_zone + (slot * 5).minutes
        sensors.each { add_point(it, 1000, time) }
      end
    end
  end

  def add_point(sensor, value, time)
    add_influx_point(name: Sensor::Config.measurement(sensor), fields: { Sensor::Config.field(sensor) => value }, time:)
  end

  # An amount every `step` from `from` to `to` on the day
  def add_prices(amount, from: 0, to: 24, step: 15.minutes)
    influx_batch do
      time = date.in_time_zone + from.hours
      while time < date.in_time_zone + to.hours
        add_point(:public_grid_price, amount, time)
        time += step
      end
    end
  end

  def value(field, aggregation)
    SummaryValue.find_by(date:, field:, aggregation:)&.value
  end

  def grid_energy_costs(timeframe = Timeframe.new(date.iso8601))
    Sensor::Query::Total.new(timeframe) { it.sum :grid_energy_costs }.call.grid_energy_costs
  end

  context 'with a cheap morning' do
    before do
      add_prices(0.20, to: 12)
      add_prices(0.40, from: 12)
    end

    it 'stores the money of each sensor at the amounts of its quarter hours' do
      described_class.call(date)

      # The energy is even over the day, so it costs the mean amount
      expect(value('grid_import_power', 'sum_dynamic')).to be_within(0.1).of(value('grid_import_power', 'sum') * 0.30)
      expect(value('house_power_grid', 'sum_dynamic')).to be_within(0.1).of(value('house_power_grid', 'sum') * 0.30)
      expect(value('grid_export_power', 'sum_feed_in_dynamic')).to be_nil
    end

    it 'prices the day from the stored money' do
      described_class.call(date)

      expect(grid_energy_costs).to be_within(1e-6).of(value('grid_import_power', 'sum') * 0.30 / 1000)
    end

    # 12:00 to 18:00 has the amount of the afternoon
    it 'prices the hours of a timeframe at the amounts of their quarter hours' do
      travel_to date.in_time_zone + 18.hours

      data = Sensor::Query::Total.new(Timeframe.new('P6H')) { |q| %i[grid_energy_costs grid_import_power].each { q.sum it } }.call

      expect(data.grid_energy_costs).to be_within(1e-9).of(data.grid_import_power * 0.40 / 1000)
    end
  end

  # The same amount in each quarter hour gives the money of a fixed price
  it 'gives the money of a fixed price for the same amount in each quarter hour' do
    add_prices(0.30)
    described_class.call(date)
    dynamic = grid_energy_costs

    Price.electricity.sole.update!(dynamic: false, amount_per_kwh: 0.30)
    described_class.call(date)

    expect(dynamic).to be_within(1e-6).of(grid_energy_costs)
  end

  # A collector of hourly prices writes one amount for four quarter hours
  it 'holds an hourly amount for its hour' do
    add_prices(0.30, step: 1.hour)
    described_class.call(date)

    expect(value('grid_import_power', 'sum_dynamic')).to be_within(0.1).of(value('grid_import_power', 'sum') * 0.30)
  end

  # The collector stopped at noon, and its last amount holds for its quarter
  # hour alone: 24 quarter hours at 0.20 and 24 at 0.40. The rest of the day
  # takes their mean, not the last known amount.
  it 'prices the quarter hours without an amount at the mean of the day' do
    add_prices(0.20, to: 6)
    add_prices(0.40, from: 6, to: 12)
    described_class.call(date)

    mean = ((24 * 0.20) + (24 * 0.40)) / 48
    expected = ((24 * 0.20) + (24 * 0.40) + (mean * 48)) / 96
    expect(value('grid_import_power', 'sum_dynamic')).to be_within(0.1).of(value('grid_import_power', 'sum') * expected)
  end

  # At 00:20 of today, the quarter hour of 00:15 has five of its minutes: a
  # quarter of the energy so far, not a half
  it 'weights the current quarter hour of today by its minutes so far' do
    today = Date.new(2026, 10, 10)
    travel_to today.in_time_zone.change(min: 20)
    sensors = %i[grid_import_power house_power house_power_grid]
    influx_batch do
      [0, 5, 10, 15].each { |minute| sensors.each { add_point(it, 1000, today.in_time_zone + minute.minutes) } }
      add_point(:public_grid_price, 0.20, today.in_time_zone)
      add_point(:public_grid_price, 0.40, today.in_time_zone + 15.minutes)
    end
    described_class.call(today)

    money, energy = %w[sum_dynamic sum].map { SummaryValue.find_by(date: today, field: 'grid_import_power', aggregation: it).value }
    expect(money / energy).to be_within(0.005).of(0.25)
  end

  it 'stores no money for a day without any amount' do
    described_class.call(date)

    expect(value('grid_import_power', 'sum')).to be_positive
    expect(value('grid_import_power', 'sum_dynamic')).to be_nil
    expect(grid_energy_costs).to be_nil
  end
end
