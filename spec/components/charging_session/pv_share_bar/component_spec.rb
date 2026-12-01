describe ChargingSession::PvShareBar::Component, type: :component do
  it 'splits the bar into PV and grid' do
    result = render_inline(described_class.new(percent: 75))

    expect(result.css('.bg-car-pv').first['style']).to eq('flex: 75.0 1 0%')
    expect(result.css('.bg-car-grid').first['style']).to eq('flex: 25.0 1 0%')
    expect(result.text).to include('75%')
  end

  it 'says what it shows' do
    result = render_inline(described_class.new(percent: 75))

    expect(result.css('.sr-only').text.strip).to eq('75 % from PV')
  end

  it 'leaves out the empty part' do
    result = render_inline(described_class.new(percent: 100))

    expect(result.css('.bg-car-grid')).to be_empty
  end
end
