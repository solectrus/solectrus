describe Price::Holiday do
  describe '.easter' do
    it 'gives Easter Sunday' do
      expect([2000, 2024, 2025, 2026, 2027, 2038].map { described_class.easter(it) }).to eq(
        [
          Date.new(2000, 4, 23),
          Date.new(2024, 3, 31),
          Date.new(2025, 4, 20),
          Date.new(2026, 4, 5),
          Date.new(2027, 3, 28),
          Date.new(2038, 4, 25),
        ],
      )
    end
  end

  describe '.date' do
    it 'gives the date of each kind of rule' do
      expect(described_class.date('12-25', 2026)).to eq(Date.new(2026, 12, 25))
      expect(described_class.date('easter-2', 2026)).to eq(Date.new(2026, 4, 3))
      expect(described_class.date('easter+39', 2026)).to eq(Date.new(2026, 5, 14))
      expect(described_class.date('easter+60', 2026)).to eq(Date.new(2026, 6, 4))
    end

    it 'gives the Wednesday before November 23 for the Day of Repentance' do
      expect((2024..2027).map { described_class.date('repentance', it) }).to eq(
        [Date.new(2024, 11, 20), Date.new(2025, 11, 19), Date.new(2026, 11, 18), Date.new(2027, 11, 17)],
      )
    end

    it 'gives no February 29 in a common year' do
      expect(described_class.date('02-29', 2026)).to be_nil
      expect(described_class.date('02-29', 2028)).to eq(Date.new(2028, 2, 29))
    end
  end

  it 'gives the dates of rules in a range' do
    range = Date.new(2026, 12, 1)..Date.new(2027, 4, 30)

    expect(described_class.dates(%w[01-01 easter+1 12-25], range)).to contain_exactly(
      Date.new(2026, 12, 25),
      Date.new(2027, 1, 1),
      Date.new(2027, 3, 29),
    )
  end

  it 'parses a day as the admin writes it' do
    expect(%w[24.12. 1.5 31.2. 12-24].map { described_class.parse(it) }).to eq(['12-24', '05-01', nil, nil])
  end

  it 'writes and parses a rule relative to Easter as it is' do
    expect(%w[12-24 easter+49 repentance].map { described_class.text(it) }).to eq(%w[24.12. easter+49 repentance])
    expect(%w[easter easter-3 repentance].map { described_class.parse(it) }).to eq(%w[easter easter-3 repentance])
  end

  it 'knows the valid rules' do
    expect(%w[12-24 easter easter-2 repentance].map { described_class.valid?(it) }).to all(be true)
    expect(%w[13-01 easter+x foo].map { described_class.valid?(it) }).to all(be false)
  end

  it 'keeps a day relative to Easter in the year of its Easter' do
    expect(%w[easter-80 easter+250].map { described_class.valid?(it) }).to all(be true)
    expect(%w[easter-81 easter+251 easter+280].map { described_class.valid?(it) }).to all(be false)

    # The earliest and the latest Easter Sunday
    expect(described_class.date('easter-80', 2285)).to eq(Date.new(2285, 1, 1))
    expect(described_class.date('easter+250', 2038)).to eq(Date.new(2038, 12, 31))
  end

  it 'offers the holidays of the country, or all of them' do
    expect(described_class.offered('AT').keys).to include('austrian_national_day', 'immaculate_conception')
    expect(described_class.offered('AT').keys).not_to include('unity_day', 'swiss_national_day')
    expect(described_class.offered('FR')).to eq(described_class::KNOWN)
    expect(described_class.offered(nil)).to eq(described_class::KNOWN)
  end

  it 'starts a new price with the nationwide holidays of the country, or of Germany' do
    expect(described_class.default('CH')).to include('08-01')
    expect(described_class.default(nil)).to eq(%w[01-01 easter-2 easter+1 05-01 easter+39 easter+50 10-03 12-25 12-26])
    expect(described_class.default('AT')).to all(be_in(described_class.offered('AT').values))
  end
end
