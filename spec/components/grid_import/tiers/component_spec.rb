describe GridImport::Tiers::Component, type: :component do
  before do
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
    create_summary(date: Date.new(2026, 4, 6), values: [[:grid_import_power, :sum, 12_345], [:grid_import_power, :sum_tier2, 4_567]])
  end

  def rows
    page.all('.label-value-row').map { it.all('span').map(&:text) }
  end

  it 'lists the energy of each tier, tier 1 last' do
    render_inline(described_class.new(timeframe: Timeframe.new('2026-04')))

    expect(rows.map(&:first)).to eq(%w[NT HT])
    expect(page.all('.sensor-value-number').map(&:text)).to eq(%w[4.567 7.778])
  end

  # A summary of the day with the energy of the grid fee comes after the
  # grid fee, which deletes the summaries of its days
  context 'with a grid fee of tiers' do
    before do
      Price.create!(
        name: :grid_fee,
        starts_at: '2026-01-01',
        amount_per_kwh: 0.08,
        tier_amounts: [0.02],
        tier_labels: %w[ST NT],
        windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '04:00' }],
      )
      create_summary(
        date: Date.new(2026, 4, 6),
        values: [[:grid_import_power, :sum, 12_345], [:grid_import_power, :sum_tier2, 4_567], [:grid_import_power, :sum_grid_fee_tier2, 3_000]],
      )
    end

    it 'lists the tiers of each price in a group with its title' do
      render_inline(described_class.new(timeframe: Timeframe.new('2026-04')))

      expect(page.all('.tooltip-group').map { it.first('div').text }).to eq(['By electricity price', 'By grid fee'])
      expect(rows.map(&:first)).to eq(%w[NT HT NT ST])
      expect(page.all('.sensor-value-number').map(&:text)).to eq(%w[4.567 7.778 3.000 9.345])
    end
  end

  it 'renders nothing without energy' do
    render_inline(described_class.new(timeframe: Timeframe.new('2026-05')))

    expect(page).to have_no_css('.tooltip-group')
  end
end
