# The finance sensors from InfluxDB with a dynamic price (#2150, #4947): the
# hourly totals price each quarter hour at its amount, a point of a chart
# takes the amount of its bucket
describe 'Finance from InfluxDB with a dynamic price' do # rubocop:disable RSpec/DescribeClass
  let(:now) { Time.zone.local(2026, 10, 1, 23, 0) }
  let(:evening) { Time.zone.local(2026, 10, 1, 22) }

  # 0.10 per kWh before 22:00, 0.40 after it
  let(:amount) { ->(time) { time < evening ? 0.10 : 0.40 } }
  let(:last_price) { now }

  before do
    travel_to now
    Price.delete_all
    Price.create!(name: :electricity, starts_at: '2026-01-01', dynamic: true)
    Price.create!(name: :feed_in, starts_at: '2026-01-01', amount_per_kwh: 0.08)

    influx_batch do
      # 1000 W of grid import every minute of the last two hours
      (0..120).each { add_point(:grid_import_power, 1000, now - it.minutes) }

      time = now - 3.hours
      while time < last_price
        add_point(:public_grid_price, amount.call(time), time)
        time += 15.minutes
      end
    end
  end

  def add_point(sensor, value, time)
    add_influx_point(name: Sensor::Config.measurement(sensor), fields: { Sensor::Config.field(sensor) => value }, time:)
  end

  def totals(*sensors)
    Sensor::Query::Helpers::Influx::Total.new(Timeframe.new('P2H')) { |q| sensors.each { q.sum it } }.call
  end

  describe Sensor::Query::Helpers::Influx::Total do
    # The power is even, so each hour holds half of the energy
    it 'prices each quarter hour at its amount' do
      data = totals(:grid_import_power, :grid_energy_costs)

      expect(data.grid_energy_costs).to be_within(1e-9).of(data.grid_import_power / 2 * (0.10 + 0.40) / 1000)
    end

    it 'takes the factor and the surcharge of the entry' do
      Price.electricity.sole.update!(spot_factor: 1.19, spot_surcharge: 0.15)
      data = totals(:grid_import_power, :grid_energy_costs)

      expected = (data.grid_import_power / 2 * (0.10 + 0.40) * 1.19) + (data.grid_import_power * 0.15)
      expect(data.grid_energy_costs).to be_within(1e-9).of(expected / 1000)
    end

    # The collector stopped at 21:30, and its last amount holds for an hour.
    # The quarter hours from 22:15 on take the mean of the day, 0.10.
    context 'without the amounts of a quarter hour' do
      let(:last_price) { Time.zone.local(2026, 10, 1, 21, 30) }

      it 'prices them at the mean of the day' do
        data = totals(:grid_import_power, :grid_energy_costs)

        expect(data.grid_energy_costs).to be_within(1e-9).of(data.grid_import_power * 0.10 / 1000)
      end
    end

    # The same amount in each quarter hour must give the figures of a fixed
    # price, also for a sensor whose calculation is not linear, like the
    # battery savings. The battery charges with a grid share before 22:00
    # and discharges with one after it.
    context 'with the same amount in each quarter hour' do
      let(:amount) { ->(_time) { 0.30 } }
      let(:figures) { %i[grid_energy_costs traditional_costs battery_savings] }

      before do
        stub_feature(:power_splitter)
        influx_batch do
          (0..120).each do |minute|
            time = now - minute.minutes
            {
              house_power: 1200,
              battery_charging_power: time < evening ? 2000 : 0,
              battery_charging_power_grid: time < evening ? 500 : 0,
              battery_discharging_power: time < evening ? 0 : 1500,
              battery_discharging_power_grid: time < evening ? 0 : 300,
            }.each { |sensor, watt| add_point(sensor, watt, time) }
          end
        end
      end

      it 'gives the figures of a fixed price' do
        dynamic = totals(*figures)
        Price.electricity.sole.update!(dynamic: false, amount_per_kwh: 0.30)
        fixed = totals(*figures)

        expect(dynamic.battery_savings).not_to be_zero
        figures.each { expect(dynamic.public_send(it)).to be_within(1e-6).of(fixed.public_send(it)) }
      end
    end

    # 0.05 per kWh before 22:00, -0.05 after it: a negative amount costs
    # money for the feed-in, so the even feed-in earns nothing
    context 'with a dynamic feed-in price' do
      before do
        Price.feed_in.sole.update!(amount_per_kwh: nil, dynamic: true, spot_sensor: 1)
        influx_batch do
          (0..120).each { add_point(:grid_export_power, 500, now - it.minutes) }
          (1..12).each do
            time = now - (it * 15).minutes
            add_point(:feed_in_price_1, time < evening ? 0.05 : -0.05, time)
          end
        end
      end

      it 'prices each quarter hour at its amount' do
        data = totals(:grid_export_power, :grid_revenue)

        expect(data.grid_revenue).to be_within(1e-9).of(0)
        expect(data.grid_export_power).to be_positive
      end
    end
  end

  describe Sensor::Query::Series do
    subject(:data) { described_class.new(%i[grid_import_power grid_costs], Timeframe.new('P2H')).call }

    it 'gives each point the amount of its bucket' do
      costs = data.grid_costs(:avg, :avg).compact

      expect(costs.select { |time, _| time <= evening }.values).to all(be_within(0.0001).of(0.10))
      expect(costs.select { |time, _| time > evening + 5.minutes }.values).to all(be_within(0.0001).of(0.40))
    end

    it 'gives each point the rate of its bucket' do
      Price.electricity.sole.update!(spot_factor: 1.19, spot_surcharge: 0.15)
      costs = data.grid_costs(:avg, :avg).compact

      expect(costs.select { |time, _| time <= evening }.values).to all(be_within(0.0001).of((0.10 * 1.19) + 0.15))
    end

    context 'without the amounts of a quarter hour' do
      let(:last_price) { Time.zone.local(2026, 10, 1, 21, 30) }

      it 'gives the points without an amount the mean of the day' do
        costs = data.grid_costs(:avg, :avg)

        expect(costs.select { |time, _| time > Time.zone.local(2026, 10, 1, 22, 35) }.values).to all(be_within(0.0001).of(0.10))
      end
    end
  end
end
