describe Car::DayTimeline::NoCharge do
  def at(hour, minute = 0) = Time.zone.local(2026, 6, 15, hour, minute)

  def ruled_out?(soc, odometer = [[at(0), 100]], **) = described_class.new(soc:, odometer:, **).call

  it 'rules out a charge where the state of charge only falls' do
    expect(ruled_out?([[at(0), 33], [at(14), 33], [at(14, 10), 30]])).to be true
  end

  it 'does not rule it out with a rise' do
    expect(ruled_out?([[at(0), 33], [at(14), 30], [at(18), 34]])).to be false
  end

  it 'takes a rise of one point as noise' do
    expect(ruled_out?([[at(0), 33], [at(14), 32], [at(15), 33], [at(16), 32]])).to be true
  end

  it 'does not rule out a slow charge with a rise of one point at a time' do
    expect(ruled_out?([[at(0), 33], [at(1), 34], [at(2), 35]])).to be false
  end

  it 'rules out nothing without two readings' do
    expect(ruled_out?([])).to be false
    expect(ruled_out?([[at(0), 33]])).to be false
  end

  it 'needs only one reading on the running day' do
    expect(ruled_out?([], today: true)).to be false
    expect(ruled_out?([[at(0), 33]], today: true)).to be true
    expect(ruled_out?([[at(0), 33], [at(14), 60]], today: true)).to be false
  end

  context 'with a drive in a gap of the readings' do
    let(:soc) { [[at(14), 60], [at(17), 58]] }

    it 'rules out a charge after a short distance' do
      expect(ruled_out?(soc, [[at(14), 100], [at(17), 103]])).to be true
    end

    it 'does not rule it out after a distance that takes more than the fall' do
      expect(ruled_out?(soc, [[at(14), 100], [at(17), 180]])).to be false
    end

    # An offline car can send a 0
    it 'skips a wrong reading of the odometer' do
      expect(ruled_out?(soc, [[at(14), 100], [at(16), 180], [at(17), 0], [at(18), 180]])).to be false
    end

    it 'does not rule it out without a reading of the odometer before it' do
      expect(ruled_out?(soc, [[at(17), 180]])).to be false
    end

    it 'does not rule it out without the odometer' do
      expect(ruled_out?(soc, nil)).to be false
      expect(ruled_out?([[at(14), 60], [at(17), 59]], nil)).to be true
    end

    it 'rules it out where the readings are close' do
      expect(ruled_out?([[at(14), 60], [at(14, 30), 58]], [[at(14), 100], [at(14, 30), 140]])).to be true
    end
  end
end
