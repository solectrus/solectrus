describe Price::QuarterMoney do
  let(:quarters) { Array.new(3) { Time.zone.local(2026, 1, 15) + (it * 15).minutes } }
  let(:amounts) { quarters.zip([0.10, 0.30, 1.00]).to_h }

  def money(energy, shape) = described_class.call(energy, shape, quarters) { amounts[it] }

  it 'splits the energy by the shape' do
    expect(money(4.0, quarters.zip([3.0, 1.0, 0.0]).to_h)).to be_within(1e-9).of((3 * 0.10) + (1 * 0.30))
  end

  it 'spreads the energy evenly over the quarter hours with a mean where the shape is zero' do
    expect(money(4.0, quarters.first(2).index_with(0.0))).to be_within(1e-9).of((2 * 0.10) + (2 * 0.30))
  end

  it 'spreads the energy evenly over all quarter hours without a shape' do
    expect(money(3.0, {})).to be_within(1e-9).of(0.10 + 0.30 + 1.00)
  end

  it 'gives no money with a quarter hour without an amount' do
    amounts[quarters.last] = nil

    expect(money(3.0, {})).to be_nil
  end

  it 'gives no money without an energy' do
    expect(money(nil, {})).to be_nil
  end
end
