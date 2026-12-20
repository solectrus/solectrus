describe Bonus::SessionDiscount do
  let(:car) { Car.configured.first }
  let(:february) { Date.new(2025, 2, 1) }

  before do
    stub_feature(:car, :power_splitter)
    travel_to Time.zone.local(2025, 3, 10, 12)
    Price.delete_all
    Price.create!(name: :electricity, starts_at: '2024-01-01', amount_per_kwh: 0.30)
    Price.create!(name: :feed_in, starts_at: '2024-01-01', amount_per_kwh: 0.08)
  end

  def session(day, kwh:, kwh_grid:, car: self.car, guest: false)
    start = Time.zone.local(2025, 2, day, 12)
    ChargingSession.create!(kind: :wallbox, origin: :detection, car:, guest:, started_at: start, ended_at: start + 1.hour, kwh:, kwh_grid:).tap { ChargingSession.reprice(february.all_month) }
  end

  def costs = ChargingSession.order(:started_at).pluck(:cost, :cost_grid).map { |pair| pair.map(&:to_f) }

  it 'lowers the cost of each session by its grid energy' do
    session(5, kwh: 10, kwh_grid: 10)
    session(6, kwh: 40, kwh_grid: 30)
    expect(costs).to eq([[3.0, 3.0], [9.8, 9.0]])

    bonus = create_bonus(:car, february, 4, car:)
    expect(costs).to eq([[2.0, 2.0], [6.8, 6.0]])

    bonus.destroy!
    expect(costs).to eq([[3.0, 3.0], [9.8, 9.0]])
  end

  it 'lowers the full cost of a session without a grid share' do
    session(5, kwh: 10, kwh_grid: nil)
    create_bonus(:car, february, 1, car:)

    expect(ChargingSession.sole).to have_attributes(cost: 2, cost_grid: nil)
  end

  it 'takes all of the energy without grid energy in the period' do
    session(5, kwh: 10, kwh_grid: 0)
    create_bonus(:car, february, 1, car:)

    expect(costs).to eq([[-0.2, -1.0]])
  end

  it 'counts the sessions in the period alone, and two bonuses add up' do
    session(5, kwh: 10, kwh_grid: 10)
    session(20, kwh: 10, kwh_grid: 10)
    bonus = create_bonus(:car, Date.new(2025, 1, 12), 1, car:, period_end: Date.new(2025, 2, 11))
    expect(costs).to eq([[2.0, 2.0], [3.0, 3.0]])

    create_bonus(:car, february, 1, car:)
    expect(costs).to eq([[1.5, 1.5], [2.5, 2.5]])

    bonus.update!(period_end: Date.new(2025, 2, 20))
    expect(costs).to eq([[2.0, 2.0], [2.0, 2.0]])
  end

  it 'moves with the period of the bonus' do
    session(5, kwh: 10, kwh_grid: 10)
    bonus = create_bonus(:car, february, 1, car:)
    expect(costs).to eq([[2.0, 2.0]])

    bonus.update!(period_start: Date.new(2025, 1, 1), period_end: Date.new(2025, 1, 31))
    expect(costs).to eq([[3.0, 3.0]])
  end

  it 'leaves a guest charge and a session of nobody alone' do
    session(5, kwh: 10, kwh_grid: 10, car: nil, guest: true)
    session(6, kwh: 10, kwh_grid: 10, car: nil)
    session(7, kwh: 10, kwh_grid: 10)
    create_bonus(:car, february, 1, car:)

    expect(costs).to eq([[3.0, 3.0], [3.0, 3.0], [2.0, 2.0]])
  end

  it 'shares the bonus out again when a session changes its car' do
    guest = session(5, kwh: 10, kwh_grid: 10)
    session(6, kwh: 10, kwh_grid: 10)
    create_bonus(:car, february, 2, car:)
    expect(costs).to eq([[2.0, 2.0], [2.0, 2.0]])

    guest.update!(car: nil, guest: true)
    expect(costs).to eq([[3.0, 3.0], [1.0, 1.0]])
  end

  it 'shares the bonus out again when the period of the car leaves out a session' do
    session(5, kwh: 10, kwh_grid: 10)
    session(20, kwh: 10, kwh_grid: 10)
    create_bonus(:car, february, 2, car:)
    expect(costs).to eq([[2.0, 2.0], [2.0, 2.0]])

    car.update!(active_until: Date.new(2025, 2, 14))
    expect(costs).to eq([[1.0, 1.0], [3.0, 3.0]])
  end

  # Two changes at once would each miss the energy of the other
  it 'waits for another change of the sessions' do
    changed = session(5, kwh: 10, kwh_grid: 10)
    allow(Price::Invalidation).to receive(:lock)

    changed.update!(note: 'Trip')
    expect(Price::Invalidation).not_to have_received(:lock)

    changed.update!(car: nil)
    expect(Price::Invalidation).to have_received(:lock).once
  end

  it 'shares the bonus out again after a build of a day' do
    session(6, kwh: 10, kwh_grid: 10)
    create_bonus(:car, february, 2, car:)
    start = Time.zone.local(2025, 2, 5, 12)
    found = ChargingSession::Detection::Session.new(started_at: start, ended_at: start + 1.hour, kwh: 10, kwh_grid: 10, cost: 3, cost_grid: 3, car_id: car.id, socs: {})

    ChargingSession::Detection::Persistence.new.call({ start.to_date => [found] })

    expect(costs).to eq([[2.0, 2.0], [2.0, 2.0]])
  end

  it 'keeps the bonus after a change of a price' do
    session(5, kwh: 10, kwh_grid: 10)
    create_bonus(:car, february, 1, car:)

    Price.electricity.sole.update!(amount_per_kwh: 0.40)

    expect(costs).to eq([[3.0, 3.0]])
  end

  it 'writes only the sessions whose cost changes' do
    session(5, kwh: 10, kwh_grid: 10)
    session(6, kwh: 10, kwh_grid: 0)
    create_bonus(:car, february, 1, car:)
    allow(ChargingSession).to receive(:upsert_all).and_call_original

    ChargingSession.reprice(february.all_month)
    expect(ChargingSession).not_to have_received(:upsert_all)

    Bonus.sole.update!(amount: 2)
    expect(ChargingSession).to have_received(:upsert_all).once.with([a_hash_including(cost: 1.0)], any_args)
    expect(costs).to eq([[1.0, 1.0], [0.8, 0.0]])
  end

  it 'reads the energy of all bonuses with one query' do
    january = Date.new(2025, 1, 1)
    start = Time.zone.local(2025, 1, 31, 23, 30)
    ChargingSession.create!(kind: :wallbox, origin: :detection, car:, started_at: start, ended_at: start + 10.minutes, kwh: 10, kwh_grid: 5)
    session(1, kwh: 20, kwh_grid: 20)
    create_bonus(:car, january, 5, car:)
    create_bonus(:car, february, 4, car:)
    discount = described_class.new(january..february.end_of_month)
    allow(ChargingSession).to receive(:wallbox).and_call_original

    expect(discount.call(car.id, start.to_date, 2, 1)).to eq(1)
    expect(discount.call(car.id, february, 20, 10)).to eq(2)
    expect(ChargingSession).to have_received(:wallbox).once
  end

  it 'shares a bonus by the energy of its whole period, also for a part of it' do
    session(5, kwh: 10, kwh_grid: 10)
    session(20, kwh: 10, kwh_grid: 10)
    create_bonus(:car, february, 2, car:)
    create_bonus(:car, Date.new(2025, 1, 1), 5, car:)

    day = Date.new(2025, 2, 5)
    expect(described_class.new(day..day).call(car.id, day, 10, 10)).to eq(1)
  end

  it 'prices no session again after a build of days without a session' do
    create_bonus(:car, february, 2, car:)
    allow(ChargingSession).to receive(:reprice)

    ChargingSession::Detection::Persistence.new.call({ Date.new(2025, 2, 5) => [] })
    expect(ChargingSession).not_to have_received(:reprice)
  end

  it 'shares the bonus out again when a build removes a session' do
    session(5, kwh: 10, kwh_grid: 10)
    session(6, kwh: 10, kwh_grid: 10)
    create_bonus(:car, february, 2, car:)

    ChargingSession::Detection::Persistence.new.call({ Date.new(2025, 2, 5) => [] })
    expect(costs).to eq([[1.0, 1.0]])
  end

  it 'counts for the car without PV as well' do
    session(5, kwh: 10, kwh_grid: 10)
    session(6, kwh: 40, kwh_grid: 30)
    create_bonus(:car, february, 4, car:)
    ledger = Car::Ledger.new([car], february.all_month).without_pv

    expect(ledger.daily_sessions(car, Date.new(2025, 2, 6)).cost).to be_within(0.001).of(12 - 3)
  end
end
