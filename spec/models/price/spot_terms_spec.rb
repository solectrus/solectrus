describe Price::SpotTerms do
  subject(:terms) { described_class.new(factor: 1.19, surcharge: 0.15, sensor: :electricity_price_1) }

  it 'gives the rate of a spot price' do
    expect(terms.rate(0.10)).to be_within(1e-9).of(0.269)
    expect(terms.rate(nil)).to be_nil
  end

  it 'gives the money at the rates from the money at the spot prices' do
    expect(terms.money(2.5, 10)).to be_within(1e-9).of((2.5 * 1.19) + 1.5)
  end
end
