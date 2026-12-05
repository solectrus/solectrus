# The costs of a charging session and the figures without PV of the car and
# of the heat pump with a tariff of tiers (#6250): every kWh costs the
# amount of its tier
describe 'Price tiers in sessions and comparisons' do # rubocop:disable RSpec/DescribeClass
  let(:amounts) { [0.30, 0.20, 0.10] }

  before do
    Price.delete_all
    Price.create!(name: :feed_in, starts_at: '2025-01-01', amount_per_kwh: 0.08)
    Price.create!(
      name: :electricity,
      starts_at: '2025-01-01',
      amount_per_kwh: amounts.first,
      tier_amounts: amounts.drop(1).compact,
      windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }, { tier: 3, day_type: 'weekday', from: '13:00', to: '15:00' }],
    )
  end

  describe ChargingSession::Cost do
    subject(:cost) { described_class.new.call(Date.new(2026, 1, 13), 10.0, kwh_grid, { sum_tier2: 4.0, sum_tier3: 1.0 }, { sum_tier2: 3.0, sum_tier3: nil }) }

    context 'with a grid share' do
      let(:kwh_grid) { 6.0 }

      it 'prices the grid share by its tiers and the rest at the feed-in price' do
        grid = (3 * 0.30) + (3 * 0.20)

        expect(cost).to eq([(grid + (4 * 0.08)).round(2), grid.round(2)])
      end
    end

    context 'without the power splitter' do
      let(:kwh_grid) { nil }

      it 'prices all the energy by its tiers' do
        expect(cost).to eq([((5 * 0.30) + (4 * 0.20) + (1 * 0.10)).round(2), nil])
      end
    end
  end

  describe 'ChargingSession::Cost with a grid fee of tiers' do
    subject(:cost) { ChargingSession::Cost.new.call(Date.new(2026, 1, 13), 10.0, nil, { sum_tier2: 4.0, sum_grid_fee_tier2: 5.0 }) }

    before do
      Price.create!(name: :grid_fee, starts_at: '2025-01-01', amount_per_kwh: 0.08, tier_amounts: [0.02], windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }])
    end

    it 'adds the difference of the tier of the grid fee' do
      expect(cost).to eq([((6 * 0.30) + (4 * 0.20) - (5 * 0.06)).round(2), nil])
    end
  end

  describe 'a change of the amount of a tier' do
    let!(:session) do
      start = Time.zone.local(2026, 1, 13, 3)
      ChargingSession.create!(kind: :wallbox, origin: :detection, started_at: start, ended_at: start + 1.hour, kwh: 10, kwh_tiers: { sum_tier2: 10 }, cost: 2)
    end

    it 'prices the session again from its stored energy' do
      Price.tiered.first.update!(tier_amounts: [0.15])

      expect(session.reload.cost).to eq(1.5)
    end
  end

  describe Car::Ledger::WithoutPv do
    subject(:without_pv) { Car::Ledger.new([car], Date.new(2026, 1, 1)..Date.new(2026, 1, 31)).without_pv }

    let(:car) { Car.create!(id: 1) }

    before do
      start = Time.zone.local(2026, 1, 13, 3)
      ChargingSession.create!(kind: :wallbox, origin: :detection, car:, started_at: start, ended_at: start + 1.hour, kwh: 10, kwh_tiers: { sum_tier2: 6 }, kwh_grid: 0, cost: 0)
    end

    it 'gives the grid all the energy of the wallbox at the amounts of its tiers' do
      expect(without_pv.daily_sessions(car, Date.new(2026, 1, 13)).cost).to be_within(1e-9).of((4 * 0.30) + (6 * 0.20))
    end
  end

  describe Heatpump::Comparison do
    subject(:comparison) { described_class.new(Timeframe.new('2026-01-13'), heating:) }

    include_context 'with heat pump comparison'

    let(:heating) { Heatpump::Heating.new(fuel_type: 'gas', efficiency: 90, fixed_costs: 0) }
    let(:prices) { { 'gas' => [[Date.new(2026, 1, 1), 0.10]] } }

    before do
      travel_to Time.zone.local(2026, 1, 20, 12)
      heat_day(Date.new(2026, 1, 13))
      SummaryValue.create!(date: Date.new(2026, 1, 13), field: :heatpump_power, aggregation: :sum_tier2, value: 1_000)
      SummaryValue.create!(date: Date.new(2026, 1, 13), field: :heatpump_power, aggregation: :sum_tier3, value: 500)
    end

    it 'prices the energy of the heat pump without PV by its tiers' do
      expect(comparison.cost_without_pv).to be_within(1e-9).of((1.5 * 0.30) + (1 * 0.20) + (0.5 * 0.10))
    end

    # A new grid fee of tiers deletes the summaries of its days, so the day
    # comes again with it
    context 'with a grid fee of tiers' do
      before do
        Price.create!(name: :grid_fee, starts_at: '2025-01-01', amount_per_kwh: 0.08, tier_amounts: [0.02], windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }])
        heat_day(Date.new(2026, 1, 13))
        { sum_tier2: 1_000, sum_tier3: 500, sum_grid_fee_tier2: 2_000 }.each do |aggregation, value|
          SummaryValue.create!(date: Date.new(2026, 1, 13), field: :heatpump_power, aggregation:, value:)
        end
      end

      it 'lowers the price of the energy in the cheap tier of the grid fee' do
        expect(comparison.cost_without_pv).to be_within(1e-9).of((1.5 * 0.30) + (1 * 0.20) + (0.5 * 0.10) - (2 * 0.06))
      end
    end
  end
end
