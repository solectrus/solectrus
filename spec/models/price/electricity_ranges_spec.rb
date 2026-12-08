describe Price::ElectricityRanges do
  subject(:ranges) { described_class.new(Price::Schedule.new) }

  let(:day) { Date.new(2026, 10, 1) }

  before do
    Price.delete_all
    Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.30)
    Price.create!(
      name: :electricity,
      starts_at: '2026-04-01',
      amount_per_kwh: 0.32,
      tier_amounts: [0.22, 0.12],
      windows: [
        { tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' },
        { tier: 3, day_type: 'weekday', from: '13:00', to: '15:00' },
      ],
    )
  end

  def rounded(result) = result.transform_values { |list| list.map { it.round(4) } }

  def range_of(date) = rounded(ranges.call([date]))[date]

  it 'gives one amount for a day without windows' do
    expect(range_of(Date.new(2026, 2, 2))).to eq([0.30, 0.30])
  end

  it 'gives the lowest and the highest amount of a day with windows' do
    expect(range_of(Date.new(2026, 4, 8))).to eq([0.12, 0.32])
  end

  context 'with a dynamic price' do
    def add_spot_price(amount, time)
      add_influx_point(name: Sensor::Config.measurement(:public_grid_price), fields: { Sensor::Config.field(:public_grid_price) => amount }, time:)
    end

    before do
      Price.create!(name: :electricity, starts_at: day, dynamic: true, spot_factor: 1, spot_surcharge: 0.10)
      influx_batch do
        [[0, 0.10], [1, 0.30]].each { |hour, amount| add_spot_price(amount, day.in_time_zone + hour.hours) }
      end
    end

    it 'gives the lowest and the highest rate of the spot prices' do
      expect(range_of(day)).to eq([0.20, 0.40])
    end

    it 'adds the difference of the tier of the grid fee in its window' do
      Price.create!(name: :grid_fee, starts_at: day, amount_per_kwh: 0.08, tier_amounts: [0.02], windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '01:00' }])

      expect(range_of(day)).to eq([0.14, 0.40])
    end

    # The window from 00:30 has no point: the price of 00:00 holds into it
    it 'takes a price that holds into a window of the grid fee within an hour' do
      Price.create!(name: :grid_fee, starts_at: day, amount_per_kwh: 0.08, tier_amounts: [0.02], windows: [{ tier: 2, day_type: 'weekday', from: '00:30', to: '01:00' }])

      expect(range_of(day)).to eq([0.14, 0.40])
    end

    context 'with a change of the daylight saving time' do
      # A Saturday, and the Sunday with 25 hours
      let(:before_change) { Date.new(2026, 10, 24) }
      let(:change) { Date.new(2026, 10, 25) }

      before do
        influx_batch do
          add_spot_price(0.90, before_change.in_time_zone.change(hour: 23, min: 30))
          add_spot_price(0.10, change.in_time_zone)
          add_spot_price(0.50, change.in_time_zone.change(hour: 23, min: 45))
        end
      end

      it 'cuts the days at local midnight' do
        expect(rounded(ranges.call([before_change, change]))).to eq(before_change => [1.0, 1.0], change => [0.20, 0.60])
      end

      it 'finds the window of the grid fee by the clock' do
        Price.create!(name: :grid_fee, starts_at: change, amount_per_kwh: 0.08, tier_amounts: [0.20], windows: [{ tier: 2, day_type: 'sunday', from: '23:00', to: '24:00' }])

        expect(range_of(change)).to eq([0.20, 0.72])
      end
    end

    it 'leaves out a day without spot prices' do
      expect(ranges.call([day.next_day])).to eq({})
    end
  end
end
