describe Summary::RebuildReason do
  def day(number) = Date.new(2024, 1, number)

  def summaries(*days) = days.each { create_summary(date: it, values: []) }

  it 'has no reason without a change' do
    expect(described_class.for([day(1)])).to be_nil
  end

  it 'gives the reason of a reset for each day before the reset' do
    Summary.reset!(reason: :update)

    expect(described_class.for([Date.yesterday])).to eq(:update)
    expect(described_class.for([Date.current])).to be_nil
  end

  it 'gives the reason of a change for its days only' do
    summaries(day(1), day(2), day(5))
    Summary.invalidate!(day(1)..day(3), reason: :dynamic_price)

    expect(Summary.pluck(:date)).to eq([day(5)])
    expect(described_class.for([day(3), day(9)])).to eq(:dynamic_price)
    expect(described_class.for([day(5)])).to be_nil
  end

  it 'takes several ranges and lists of days' do
    summaries(day(1), day(5), day(6))
    Summary.invalidate!(day(1)..day(2), [day(5), day(6)], reason: :car)

    expect(Summary.count).to eq(0)
    expect(described_class.for([day(1)])).to eq(:car)
    expect(described_class.for([day(6)])).to eq(:car)
    expect(described_class.for([day(3)])).to be_nil
  end

  it 'prefers the newest change' do
    Summary.reset!(reason: :update)
    summaries(day(1))
    Summary.invalidate!([day(1)], reason: :dynamic_price)

    expect(described_class.for([day(1)])).to eq(:dynamic_price)
    expect(described_class.for([day(2)])).to eq(:update)
  end

  it 'ignores a change that removes no summary' do
    Summary.invalidate!(day(1)..day(3), [], day(3)..day(1), reason: :dynamic_price)

    expect(described_class.for([day(1)])).to be_nil
  end

  it 'forgets the older changes with a reset' do
    summaries(day(1))
    Summary.invalidate!([day(1)], reason: :dynamic_price)
    Summary.reset!

    expect(described_class.for([day(1)])).to be_nil
  end

  it 'refuses an unknown reason' do
    expect { described_class.add(:weather, [day(1)..day(2)]) }.to raise_error(ArgumentError)
  end
end
