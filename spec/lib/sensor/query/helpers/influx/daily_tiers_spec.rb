describe Sensor::Query::Helpers::Influx::DailyTiers do
  subject(:tiers) { described_class.new(dates, %i[grid_import_power house_power], schedule: Price::Schedule.new) }

  # A Thursday, a Saturday and a Sunday
  let(:dates) { [Date.new(2026, 10, 1), Date.new(2026, 10, 3), Date.new(2026, 10, 4)] }

  before do
    travel_to Time.zone.local(2026, 10, 10, 12)
    Price.delete_all
    Price.create!(
      name: :electricity,
      starts_at: '2026-01-01',
      amount_per_kwh: 0.32,
      tier_amounts: [0.22, 0.12],
      windows: [
        { tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' },
        { tier: 2, day_type: 'weekday', from: '22:00', to: '24:00' },
        { tier: 3, day_type: 'weekday', from: '13:00', to: '15:00' },
        { tier: 2, day_type: 'sunday', from: '00:00', to: '24:00' },
      ],
    )

    # 1000 W of grid import every five minutes of the days
    influx_batch do
      dates.each do |date|
        (0...288).each do |slot|
          add_influx_point(
            name: Sensor::Config.measurement(:grid_import_power),
            fields: { Sensor::Config.field(:grid_import_power) => 1000 },
            time: date.in_time_zone + (slot * 5).minutes,
          )
        end
      end
    end
  end

  it 'plans the days with tiers' do
    expect(tiers.plans.keys).to eq([Date.new(2026, 10, 1), Date.new(2026, 10, 4)])
  end

  # Tier 1 and tier 2 have two windows each, and tier 1 wins the tie
  it 'queries all tiers but the one with the most windows' do
    plan = tiers.plans[Date.new(2026, 10, 1)]

    expect(plan.derived).to eq(electricity: 1)
    day = Time.zone.local(2026, 10, 1)
    expect(plan.queried).to eq(
      [:electricity, 2] => [[day, day + 6.hours], [day + 22.hours, day + 24.hours]],
      [:electricity, 3] => [[day + 13.hours, day + 15.hours]],
    )
  end

  it 'queries nothing for a tier over the whole day' do
    expect(tiers.plans[Date.new(2026, 10, 4)]).to eq(described_class::Plan.new(queried: {}, derived: { electricity: 2 }))
  end

  context 'with a grid fee of tiers' do
    before do
      Price.create!(
        name: :grid_fee,
        starts_at: '2026-01-01',
        amount_per_kwh: 0.08,
        tier_amounts: [0.02],
        windows: [{ tier: 2, day_type: 'saturday', from: '10:00', to: '16:00' }],
      )
    end

    it 'plans each price on its own' do
      day = Time.zone.local(2026, 10, 3)

      expect(tiers.plans.keys).to eq(dates)
      expect(tiers.plans[Date.new(2026, 10, 1)].derived).to eq(electricity: 1)
      expect(tiers.plans[Date.new(2026, 10, 3)]).to eq(
        described_class::Plan.new(queried: { [:grid_fee, 2] => [[day + 10.hours, day + 16.hours]] }, derived: { grid_fee: 1 }),
      )
    end
  end

  it 'gives the energy of the windows' do
    result = tiers.call

    # 00:00-05:55 and 22:00-23:55 for tier 2, 13:00-14:55 for tier 3: the
    # samples of a window alone
    expect(result[Date.new(2026, 10, 1)][[:electricity, 2]][:grid_import_power]).to be_within(0.01).of(7_833.33)
    expect(result[Date.new(2026, 10, 1)][[:electricity, 3]][:grid_import_power]).to be_within(0.01).of(1_916.67)
    expect(result[Date.new(2026, 10, 1)][[:electricity, 2]][:house_power]).to eq(0.0)
    expect(result[Date.new(2026, 10, 4)]).to eq({})
  end
end
