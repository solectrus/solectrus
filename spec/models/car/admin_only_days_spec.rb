describe Car::AdminOnlyDays do
  before { travel_to Time.zone.local(2026, 6, 15, 10) }

  it 'ends the data of a visitor with the day before yesterday' do
    expect(described_class.public_timeframe(Timeframe.new('2026-06')).effective_ending_date).to eq(Date.new(2026, 6, 13))
  end

  it 'hides the last hours and a period that starts after the latest public day' do
    expect(%w[P24H day 2026-06-14 2026-06-14..2026-06-15 week].map { described_class.hide?(Timeframe.new(it)) }).to all(be(true))
  end

  it 'hides neither the live view nor a period with a public day' do
    expect(%w[now 2026-06-13 2026-06 all].map { described_class.hide?(Timeframe.new(it)) }).to all(be(false))
  end

  it 'applies to the sensors of a car' do
    expect(%i[car_battery_soc_1 car_distance car_charging house_power wallbox_power].map { described_class.apply_to?(Sensor::Registry[it]) }).to eq([true, true, true, false, false])
  end
end
