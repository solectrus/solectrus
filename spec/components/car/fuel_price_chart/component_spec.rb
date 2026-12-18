describe Car::FuelPriceChart::Component, type: :component do
  def chart(lines, extremes, **)
    described_class.new(lines:, extremes:, days: 365, **)
  end

  # The figures above the chart, each with its texts
  def figures(component)
    render_inline(component).css('.grid > div').map { it.xpath('.//text()').map { it.text.strip }.compact_blank.join(' ') }
  end

  let(:petrol) { [[Date.new(2026, 1, 5), 2.0], [Date.new(2026, 2, 2), 1.5]] }
  let(:diesel) { [[Date.new(2026, 1, 5), 1.8], [Date.new(2026, 2, 2), 1.6]] }

  it 'marks the lowest and the highest price on a single line' do
    component = chart({ 'Petrol' => petrol }, [petrol.last, petrol.first])

    expect(component.chart_data[:marks]).to be(true)
    # The figures remain for a screen reader, which reads no chart
    expect(figures(component)).to eq(['Lowest € 1.50/l Feb 2026', 'Highest € 2.00/l Jan 2026'])
    expect(page).to have_css('.grid.sr-only')
  end

  it 'names a single price above the line' do
    component = chart({ 'Petrol' => petrol }, [[Date.new(2026, 1, 5), 1.501], [Date.new(2026, 2, 2), 1.499]])

    expect(component.chart_data[:marks]).to be(false)
    expect(figures(component)).to eq(['Price € 1.50/l'])
  end

  # 0.1145 EUR/kWh is 11.45 ct/kWh, without the binary residue of the product
  it 'shows the prices in cents with their symbol' do
    gas = [[Date.new(2026, 1, 1), 0.1145], [Date.new(2026, 2, 1), 0.1145]]
    component = chart({ 'Gas' => gas }, [gas.first, gas.last], unit: 'kWh', subunit: 'ct')

    expect(figures(component)).to eq(['Price 11.45 ct/kWh'])
    expect(component.chart_data[:lines].sole[:points].pluck(:y)).to eq([11.45, 11.45])
  end

  # The marks of two lines would cover each other
  it 'names the lowest and the highest price of more lines above them' do
    component = chart({ 'Petrol' => petrol, 'Diesel' => diesel }, [petrol.last, petrol.first])

    expect(component.chart_data[:marks]).to be(false)
    expect(figures(component)).to eq(['Lowest € 1.50/l Feb 2026', 'Highest € 2.00/l Jan 2026'])
  end
end
