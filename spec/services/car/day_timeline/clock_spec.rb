describe Car::DayTimeline::Clock do
  subject(:clock) { described_class.new(Timeframe.new('2026-06-15')) }

  def at(hour, minute = 0) = Time.zone.local(2026, 6, 15, hour, minute)

  it 'ends the day at 24:00' do
    expect(clock.range(at(22, 5), at(0) + 1.day)).to eq("22:05\u202F–\u202F24:00")
  end

  it 'tells the times at the edges of the day' do
    expect([at(0), at(0, 5)].map { clock.starts_before?(it) }).to eq([true, false])
    expect([at(23, 55), at(0) + 1.day].map { clock.ends_after?(it) }).to eq([false, true])
  end

  # The clock changed on this day, so it has 23 hours
  context 'with a day of the change to summer time' do
    subject(:clock) { described_class.new(Timeframe.new('2026-03-29')) }

    it 'has the local day' do
      expect(clock.ending - clock.beginning).to eq(23.hours)
    end
  end
end
