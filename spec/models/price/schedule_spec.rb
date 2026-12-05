describe Price::Schedule do
  subject(:schedule) { described_class.new }

  before do
    Price.delete_all
    Price.create!(name: :feed_in, starts_at: '2026-01-01', amount_per_kwh: 0.08)
    Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.30)
    Price.create!(
      name: :electricity,
      starts_at: '2026-04-01',
      amount_per_kwh: 0.32,
      tier_amounts: [0.22, 0.12],
      tier_labels: %w[HT NT],
      holidays: %w[05-01 easter+1],
      windows: [
        { tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' },
        { tier: 2, day_type: 'weekday', from: '22:00', to: '24:00' },
        { tier: 2, day_type: 'weekday', from: '06:30', to: '07:00', months: [10, 11, 12] },
        { tier: 2, day_type: 'sunday', from: '00:00', to: '24:00' },
        { tier: 3, day_type: 'weekday', from: '13:00', to: '15:00' },
      ],
    )
  end

  describe '#at and #amounts' do
    it 'gives the amounts of the price of the date' do
      expect(schedule.at(:electricity, Date.new(2026, 2, 1))).to eq(0.30)
      expect(schedule.amounts(:electricity, Date.new(2026, 2, 1))).to eq([0.30])
      expect(schedule.amounts(:electricity, Date.new(2026, 4, 1))).to eq([0.32, 0.22, 0.12])
      expect(schedule.at(:feed_in, Date.new(2026, 4, 1))).to eq(0.08)
    end

    it 'gives the amounts of the month of the date' do
      Price.electricity.find_by!(starts_at: '2026-04-01').update!(season_amounts: { '11' => [0.40, nil, 0.10] })
      schedule = described_class.new

      expect(schedule.amounts(:electricity, Date.new(2026, 11, 2))).to eq([0.40, 0.22, 0.10])
      expect(schedule.amounts(:electricity, Date.new(2026, 10, 2))).to eq([0.32, 0.22, 0.12])
      expect(schedule.amount_at(:electricity, Time.zone.local(2026, 11, 4, 12))).to eq(0.40)
    end

    it 'gives nil before the first price' do
      expect(schedule.at(:electricity, Date.new(2025, 12, 31))).to be_nil
      expect(schedule.amount_at(:electricity, Time.zone.local(2025, 12, 31, 12))).to be_nil
    end
  end

  describe '#windows_on' do
    it 'gives the windows of a tier in the months that apply' do
      expect(schedule.windows_on(:electricity, Date.new(2026, 10, 7))).to eq(2 => [[0, 360], [390, 420], [1320, 1440]], 3 => [[780, 900]])
      expect(schedule.windows_on(:electricity, Date.new(2026, 4, 8))).to eq(2 => [[0, 360], [1320, 1440]], 3 => [[780, 900]])
    end

    it 'has no window on a Saturday without windows' do
      expect(schedule.windows_on(:electricity, Date.new(2026, 4, 11))).to eq({})
    end

    it 'treats a holiday of the price as a Sunday' do
      # May 1 and Easter Monday, April 6
      expect(schedule.windows_on(:electricity, Date.new(2026, 5, 1))).to eq(2 => [[0, 1440]])
      expect(schedule.windows_on(:electricity, Date.new(2026, 4, 6))).to eq(2 => [[0, 1440]])
      expect(schedule.windows_on(:electricity, Date.new(2027, 3, 29))).to eq(2 => [[0, 1440]])
    end

    it 'is empty with a price of one tier' do
      expect(schedule.windows_on(:electricity, Date.new(2026, 2, 2))).to eq({})
    end
  end

  describe '#tier_at and #amount_at' do
    it 'finds the tier of a time' do
      expect(schedule.tier_at(:electricity, Time.zone.local(2026, 4, 8, 5, 59))).to eq(2)
      expect(schedule.tier_at(:electricity, Time.zone.local(2026, 4, 8, 6, 0))).to eq(1)
      expect(schedule.tier_at(:electricity, Time.zone.local(2026, 4, 8, 14, 0))).to eq(3)
      expect(schedule.tier_at(:electricity, Time.zone.local(2026, 4, 8, 23, 59, 59))).to eq(2)
    end

    it 'keeps a price without windows in tier 1' do
      expect(schedule.windows_on(:feed_in, Date.new(2026, 4, 8))).to eq({})
      expect(schedule.tier_at(:feed_in, Time.zone.local(2026, 4, 8, 3))).to eq(1)
    end

    it 'gives the amount of the tier' do
      expect(schedule.amount_at(:electricity, Time.zone.local(2026, 4, 8, 3))).to eq(0.22)
      expect(schedule.amount_at(:electricity, Time.zone.local(2026, 4, 8, 12))).to eq(0.32)
      expect(schedule.amount_at(:electricity, Time.zone.local(2026, 4, 8, 14))).to eq(0.12)
      expect(schedule.amount_at(:feed_in, Time.zone.local(2026, 4, 8, 3))).to eq(0.08)
    end
  end

  # The grid fee of section 14a EnWG, module 3: NT in the night, HT in the
  # evening, on top of the electricity price
  describe 'a grid fee of tiers' do
    before do
      Price.create!(
        name: :grid_fee,
        starts_at: '2026-04-01',
        amount_per_kwh: 0.08,
        tier_amounts: [0.02, 0.12],
        windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '05:00' }, { tier: 3, day_type: 'weekday', from: '17:00', to: '20:00' }],
      )
    end

    it 'gives the amounts of both prices' do
      expect(schedule.tier_amounts(Date.new(2026, 4, 8))).to eq(electricity: [0.32, 0.22, 0.12], grid_fee: [0.08, 0.02, 0.12])
      expect(schedule.tier_amounts(Date.new(2026, 2, 1))).to eq(electricity: [0.30], grid_fee: nil)
    end

    it 'gives the electricity price with the difference of the tier of the grid fee' do
      expect(schedule.electricity_amount_at(Time.zone.local(2026, 4, 8, 3))).to be_within(1e-9).of(0.22 - 0.06)
      expect(schedule.electricity_amount_at(Time.zone.local(2026, 4, 8, 5))).to be_within(1e-9).of(0.22)
      expect(schedule.electricity_amount_at(Time.zone.local(2026, 4, 8, 18))).to be_within(1e-9).of(0.32 + 0.04)
      expect(schedule.electricity_amount_at(Time.zone.local(2026, 2, 2, 3))).to eq(0.30)
    end

    it 'gives the ranges of tier 2 and up of both prices by their aggregation' do
      day = Time.zone.local(2026, 4, 8)

      expect(schedule.stored_ranges(day + 4.hours, day + 18.hours)).to eq(
        sum_tier2: [[day + 4.hours, day + 6.hours]],
        sum_tier3: [[day + 13.hours, day + 15.hours]],
        sum_grid_fee_tier2: [[day + 4.hours, day + 5.hours]],
        sum_grid_fee_tier3: [[day + 17.hours, day + 18.hours]],
      )
    end

    it 'has tiers on a day with windows of either price' do
      expect(schedule.tiered_on?(Date.new(2026, 4, 11))).to be(false)
      expect(schedule.tiered_on?(Date.new(2026, 4, 8))).to be(true)
    end
  end

  describe '#segments' do
    it 'cuts a time range at the tier boundaries' do
      from = Time.zone.local(2026, 4, 8, 20)
      to = Time.zone.local(2026, 4, 9, 7)

      expect(schedule.segments(:electricity, from, to)).to eq(
        [
          [from, Time.zone.local(2026, 4, 8, 22), 1],
          [Time.zone.local(2026, 4, 8, 22), Time.zone.local(2026, 4, 9), 2],
          [Time.zone.local(2026, 4, 9), Time.zone.local(2026, 4, 9, 6), 2],
          [Time.zone.local(2026, 4, 9, 6), to, 1],
        ],
      )
    end

    it 'gives one segment without tiers' do
      from = Time.zone.local(2026, 2, 2, 10)
      to = Time.zone.local(2026, 2, 2, 11)

      expect(schedule.segments(:electricity, from, to)).to eq([[from, to, 1]])
    end

    it 'takes the windows of the local day for a time in UTC' do
      from = Time.zone.local(2026, 4, 9, 0, 15).utc
      to = Time.zone.local(2026, 4, 9, 0, 45).utc

      expect(schedule.segments(:electricity, from, to)).to eq([[from, to, 2]])
    end
  end

  describe 'a day with a change of the daylight saving time' do
    it 'ends a window at 24:00 at the start of the next day' do
      from = Time.zone.local(2026, 10, 25, 23)
      to = Time.zone.local(2026, 10, 26, 0, 30)

      expect(schedule.segments(:electricity, from, to).first).to eq([from, Time.zone.local(2026, 10, 26), 2])
    end

    it 'ends a window inside the gap of the change to summer time where the gap ends' do
      Price.create!(
        name: :electricity,
        starts_at: '2026-03-29',
        amount_per_kwh: 0.30,
        tier_amounts: [0.20],
        windows: [{ tier: 2, day_type: 'sunday', from: '00:00', to: '02:30' }],
      )
      from = Time.zone.local(2026, 3, 29)
      to = Time.zone.local(2026, 3, 29, 4)
      gap_end = Time.zone.local(2026, 3, 29, 3)

      expect(schedule.segments(:electricity, from, to)).to eq([[from, gap_end, 2], [gap_end, to, 1]])
      expect(schedule.tier_at(:electricity, gap_end + 15.minutes)).to eq(1)
    end
  end
end
