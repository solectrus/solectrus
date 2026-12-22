describe Price::Invalidation do
  let!(:first) { Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.30) }
  let!(:tiered) do
    Price.create!(
      name: :electricity,
      starts_at: '2026-03-01',
      amount_per_kwh: 0.30,
      tier_amounts: [0.20],
      windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }],
    )
  end
  let!(:last) { Price.create!(name: :electricity, starts_at: '2026-06-01', amount_per_kwh: 0.32) }

  let(:days) { [Date.new(2026, 2, 15), Date.new(2026, 3, 15), Date.new(2026, 5, 31), Date.new(2026, 6, 15)] }

  before do
    travel_to Time.zone.local(2026, 7, 1, 12)
    Price.where.not(id: [first.id, tiered.id, last.id]).delete_all
    days.each { create_summary(date: it, values: [[:grid_import_power, :sum, 1000]]) }
  end

  def summary_dates = Summary.order(:date).pluck(:date)

  it 'keeps the summaries when an amount changes' do
    tiered.update!(tier_amounts: [0.18])

    expect(summary_dates).to eq(days)
  end

  it 'deletes the summaries of the days of a price whose windows change' do
    tiered.update!(windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '07:00' }])

    expect(summary_dates).to eq([Date.new(2026, 2, 15), Date.new(2026, 6, 15)])
  end

  # The progress of the build tells it to the user
  it 'names the price tiers or the dynamic price as the reason' do
    tiered.update!(windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '07:00' }])
    last.update!(dynamic: true)

    expect(Summary::RebuildReason.for([Date.new(2026, 3, 15)])).to eq(:price_tiers)
    expect(Summary::RebuildReason.for([Date.new(2026, 6, 15)])).to eq(:dynamic_price)
  end

  it 'keeps the summaries when the windows come in another order' do
    windows = [
      { tier: 2, day_type: 'weekday', from: '00:00', to: '06:00', months: [1, 2, 3] },
      { tier: 2, day_type: 'weekday', from: '00:00', to: '06:00', months: (4..12).to_a },
    ]
    tiered.update!(windows:)
    days.each { create_summary(date: it, values: []) unless Summary.exists?(date: it) }

    tiered.update!(windows: windows.reverse)

    expect(summary_dates).to eq(days)
  end

  it 'deletes the summaries of the days that a moved price leaves or gains' do
    last.update!(starts_at: '2026-05-15')

    expect(summary_dates).to eq([Date.new(2026, 2, 15), Date.new(2026, 3, 15)])
  end

  it 'deletes the summaries of the days of a price that loses its tiers' do
    tiered.update!(tier_count: 1)

    expect(summary_dates).to eq([Date.new(2026, 2, 15), Date.new(2026, 6, 15)])
  end

  it 'keeps the summaries when a price without tiers next to none changes' do
    last.update!(starts_at: '2026-06-02')
    tiered.update!(tier_count: 1)
    days.each { create_summary(date: it, values: []) }

    last.update!(starts_at: '2026-06-03')

    expect(summary_dates).to eq(days)
  end

  # The price with tiers is older than the price before the new one, so no
  # day changes its tiers
  it 'keeps the summaries when a price without tiers follows one without tiers' do
    create_summary(date: Date.new(2026, 6, 25), values: [[:grid_import_power, :sum, 1000]])

    Price.create!(name: :electricity, starts_at: '2026-06-20', amount_per_kwh: 0.33)

    expect(summary_dates).to eq(days + [Date.new(2026, 6, 25)])
  end

  # February 15 is a day of the price before, which has no tiers
  it 'deletes the summaries of the days that become a holiday of the price' do
    tiered.update!(holidays: %w[02-15 03-15])

    expect(summary_dates).to eq([Date.new(2026, 2, 15), Date.new(2026, 5, 31), Date.new(2026, 6, 15)])
  end

  it 'deletes the summaries of the days that stop being a holiday of the price' do
    tiered.update!(holidays: %w[03-15 05-31])
    days.each { create_summary(date: it, values: [[:grid_import_power, :sum, 1000]]) unless Summary.exists?(date: it) }

    tiered.update!(holidays: %w[03-15])

    expect(summary_dates).to eq(days - [Date.new(2026, 5, 31)])
  end

  # The grid fee has tiers of its own, which the summaries store as well
  describe 'a grid fee' do
    let!(:grid_fee) do
      Price.create!(name: :grid_fee, starts_at: '2026-05-01', amount_per_kwh: 0.08, tier_amounts: [0.02], windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '05:00' }])
    end

    before { days.each { create_summary(date: it, values: [[:grid_import_power, :sum, 1000]]) unless Summary.exists?(date: it) } }

    it 'deletes the summaries of its days when its windows change' do
      grid_fee.update!(windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }])

      expect(summary_dates).to eq([Date.new(2026, 2, 15), Date.new(2026, 3, 15)])
    end

    it 'keeps the summaries when its amount changes' do
      grid_fee.update!(tier_amounts: [0.01])

      expect(summary_dates).to eq(days)
    end

    # Its tiers are no neighbor of an electricity price
    it 'keeps the summaries when an electricity price without tiers moves past it' do
      tiered.update!(tier_count: 1)
      days.each { create_summary(date: it, values: []) unless Summary.exists?(date: it) }

      last.update!(starts_at: '2026-06-02')

      expect(summary_dates).to eq(days)
    end

    it 'deletes the summaries of its days when it goes' do
      grid_fee.destroy!

      expect(summary_dates).to eq([Date.new(2026, 2, 15), Date.new(2026, 3, 15)])
    end
  end

  # A dynamic price has its money in the summaries (see PriceDynamic)
  describe 'a dynamic price' do
    it 'deletes the summaries of the days of a price that becomes dynamic' do
      last.update!(dynamic: true)

      expect(summary_dates).to eq(days.first(3))
    end

    it 'deletes the summaries of the days of a new dynamic price' do
      Price.create!(name: :electricity, starts_at: '2026-02-01', dynamic: true)

      expect(summary_dates).to eq(days.drop(1))
    end

    it 'deletes the summaries of the days of a dynamic feed-in price that goes' do
      Price.create!(name: :feed_in, starts_at: '2026-01-01', amount_per_kwh: 0.08)
      dynamic = Price.create!(name: :feed_in, starts_at: '2026-06-01', dynamic: true)
      days.each { create_summary(date: it, values: [[:grid_import_power, :sum, 1000]]) unless Summary.exists?(date: it) }

      dynamic.destroy!

      expect(summary_dates).to eq(days.first(3))
    end

    it 'deletes the summaries of the days of a dynamic price that reads another sensor' do
      last.update!(dynamic: true)
      days.each { create_summary(date: it, values: [[:grid_import_power, :sum, 1000]]) unless Summary.exists?(date: it) }

      last.update!(spot_sensor: 2)

      expect(summary_dates).to eq(days.first(3))
    end

    it 'keeps the summaries when the base fee of a dynamic price changes' do
      last.update!(dynamic: true)
      days.each { create_summary(date: it, values: [[:grid_import_power, :sum, 1000]]) unless Summary.exists?(date: it) }

      last.update!(amount_per_month: 15)

      expect(summary_dates).to eq(days)
    end

    it 'keeps the summaries when a fixed feed-in price changes' do
      feed_in = Price.create!(name: :feed_in, starts_at: '2026-01-01', amount_per_kwh: 0.08)

      feed_in.update!(amount_per_kwh: 0.07)

      expect(summary_dates).to eq(days)
    end
  end
end
