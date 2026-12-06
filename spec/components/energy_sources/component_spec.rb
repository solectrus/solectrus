describe EnergySources::Component, type: :component do
  before do
    stub_feature(:power_splitter)
    travel_to Time.zone.local(2026, 12, 1, 12)
    Price.delete_all
    Price.create!(
      name: :electricity,
      starts_at: '2026-01-01',
      amount_per_kwh: 0.32,
      tier_amounts: [0.22],
      tier_labels: %w[HT NT],
      windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }],
    )
    create_summary(
      date: Date.new(2026, 4, 6),
      values: [[:heatpump_power, :sum, 12_345], [:heatpump_power_grid, :sum, 6_000], [:heatpump_power_grid, :sum_tier2, 4_567]],
    )
  end

  def labels
    page.all('.label-value-row > span:first-child').map { it.text.strip }
  end

  it 'lists the PV share, then the grid share with its tiers below it' do
    render_inline(described_class.new(timeframe: Timeframe.new('2026-04'), sensor_name: :heatpump_power, total: 12_345))

    expect(labels).to eq([I18n.t('splitter.pv_short'), I18n.t('splitter.grid_short'), 'NT', 'HT'])
    expect(page.all('.sensor-value-number').map(&:text)).to eq(%w[6.345 6.000 4.567 1.433])
    expect(page).to have_css('.label-value-part', count: 2)
  end

  it 'renders nothing without tiers' do
    render_inline(described_class.new(timeframe: Timeframe.new('2025-12'), sensor_name: :heatpump_power, total: 12_345))

    expect(page).to have_no_css('.label-value-row')
  end
end
