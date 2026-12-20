# == Schema Information
#
# Table name: summaries
#
#  date       :date             not null, primary key
#  created_at :datetime         not null
#  updated_at :datetime         not null
#
# Indexes
#
#  index_summaries_on_updated_at  (updated_at)
#
describe Summary do
  it 'can be created' do
    summary =
      described_class
        .create!(date: Date.current)
        .tap do |s|
          s.values.create! field: 'battery_charging_power',
                           aggregation: 'sum',
                           value: 42
        end

    expect(summary.date).to eq(Date.current)
    expect(summary.values.count).to eq(1)
    expect(summary.values.first.value).to eq(42)
    expect(summary.values.first.summary).to eq(summary)
  end

  describe '#threshold_date' do
    subject { described_class.threshold_date }

    let(:date) { Date.current }

    context 'when before required distance' do
      before { travel_to date.beginning_of_day + 5.minutes }

      it { is_expected.to eq(Date.yesterday) }
    end

    context 'when after required distance' do
      before { travel_to date.beginning_of_day + 10.hours }

      it { is_expected.to eq(Date.current) }
    end
  end

  shared_examples 'fresh and stale' do |is_fresh|
    it 'returns correct fresh?' do
      if is_fresh
        expect(summary).to be_fresh
      else
        expect(summary).not_to be_fresh
      end
    end

    it 'returns correct stale?' do
      if is_fresh
        expect(summary).not_to be_stale
      else
        expect(summary).to be_stale
      end
    end
  end

  describe 'single summary' do
    let(:summary) { described_class.create!(date:, updated_at:) }

    before { travel_to Time.new(2024, 7, 1, 12, 0, 0, '+02:00') }

    context 'when date is in the past, updated on next day' do
      let(:date) { 5.days.ago.to_date }
      let(:updated_at) { (date + 1.day).middle_of_day }

      it_behaves_like 'fresh and stale', true
    end

    context 'when date is in the past, updated on the same day' do
      let(:date) { 5.days.ago.to_date }
      let(:updated_at) { date.middle_of_day }

      it_behaves_like 'fresh and stale', false
    end

    context 'when date is today, updated a few minutes ago' do
      let(:date) { Date.current }
      let(:updated_at) { 3.minutes.ago }

      it_behaves_like 'fresh and stale', true
    end

    context 'when date is today, updated out of tolerance' do
      let(:date) { Date.current }
      let(:updated_at) { 10.minutes.ago }

      it_behaves_like 'fresh and stale', false
    end

    context 'when date is in the future, updated within tolerance' do
      let(:date) { Date.tomorrow }
      let(:updated_at) { 3.minutes.ago }

      it_behaves_like 'fresh and stale', true
    end

    context 'when date is long ago, updated some days later' do
      let(:date) { 1.year.ago.to_date }
      let(:updated_at) { (date + 5.days).middle_of_day }

      it_behaves_like 'fresh and stale', true
    end

    context 'when date is yesterday, updated today shortly after midnight' do
      let(:date) { Date.yesterday }
      let(:updated_at) { date.beginning_of_day + 1.day + 5.minutes }

      it_behaves_like 'fresh and stale', false
    end

    context 'when date is yesterday, updated after required distance' do
      let(:date) { Date.yesterday }
      let(:updated_at) { date.beginning_of_day + 1.day + 10.hours }

      it_behaves_like 'fresh and stale', true
    end

    context 'when date is today, updated shortly after midnight' do
      let(:date) { Date.current }
      let(:updated_at) { date.beginning_of_day + 5.minutes }

      it_behaves_like 'fresh and stale', false
    end

    context 'when date is in the future, updated out of tolerance' do
      let(:date) { Date.tomorrow }
      let(:updated_at) { 10.minutes.ago }

      it_behaves_like 'fresh and stale', false
    end
  end

  shared_examples 'Freshness tests' do |fresh_percentage, missing_or_stale_days|
    it 'returns correct fresh_percentage' do
      expect(described_class.fresh_percentage(timeframe)).to eq(
        fresh_percentage,
      )
    end

    it 'returns correct missing_or_stale_days' do
      expect(
        described_class.missing_or_stale_days(
          from: timeframe.effective_beginning_date,
          to: timeframe.effective_ending_date,
        ),
      ).to eq(missing_or_stale_days)
    end
  end

  describe 'multiple summaries' do
    subject { described_class.fresh_percentage(timeframe) }

    let(:timeframe) { Timeframe.new('2023-02') }

    context 'when all summaries are present and fresh' do
      before do
        (timeframe.beginning.to_date..timeframe.ending.to_date).each do |date|
          described_class.create!(date:, updated_at: date + 2.days)
        end
      end

      it_behaves_like 'Freshness tests', 100, []
    end

    context 'when all summaries are present, but some are stale and some are fresh' do
      before do
        (timeframe.beginning.to_date..timeframe.ending.to_date).each do |date|
          described_class.create!(
            date:,
            updated_at: date.day <= 7 ? date.middle_of_day : date + 2.days,
          )
        end
      end

      it_behaves_like 'Freshness tests',
                      75,
                      (Date.new(2023, 2, 1)..Date.new(2023, 2, 7)).to_a
    end

    context 'when no summaries are present' do
      it { is_expected.to eq(0) }

      it_behaves_like 'Freshness tests',
                      0,
                      (Date.new(2023, 2, 1)..Date.new(2023, 2, 28)).to_a
    end
  end

  describe '.current_tolerance_minutes' do
    subject { described_class.current_tolerance_minutes(from:, to:) }

    context 'with a single day' do
      let(:from) { Date.new(2024, 7, 1) }
      let(:to) { Date.new(2024, 7, 1) }

      it { is_expected.to eq(Summary::CURRENT_TOLERANCE) }
    end

    context 'with a week' do
      let(:from) { Date.new(2024, 7, 1) }
      let(:to) { Date.new(2024, 7, 7) }

      it { is_expected.to eq(7 * Summary::CURRENT_TOLERANCE) }
    end

    context 'with a range exceeding the cap' do
      let(:from) { Date.new(2024, 1, 1) }
      let(:to) { Date.new(2024, 7, 1) }

      it { is_expected.to eq(Summary::MAX_CURRENT_TOLERANCE) }
    end
  end

  describe 'dynamic current-day tolerance in .missing_or_stale_days' do
    # Today's summary exists but was last calculated 30 minutes ago. This is
    # stale for a day view (5 min tolerance) but acceptable for a long
    # timeframe like the running year (capped at MAX_CURRENT_TOLERANCE).
    before do
      travel_to Time.new(2024, 7, 1, 12, 0, 0, '+02:00')
      described_class.create!(date: Date.current, updated_at: 30.minutes.ago)
    end

    it 'marks today stale in a day view (tight tolerance)' do
      expect(
        described_class.missing_or_stale_days(
          from: Date.current,
          to: Date.current,
        ),
      ).to eq([Date.current])
    end

    it 'accepts a slightly stale today in a long timeframe (scaled tolerance)' do
      expect(
        described_class.missing_or_stale_days(
          from: Date.new(2024, 1, 1),
          to: Date.current,
        ),
      ).not_to include(Date.current)
    end
  end

  # A bonus counts only with a summary for each day of its period
  describe 'a month with a bonus of the supplier' do
    let(:february) { Date.new(2025, 2, 1) }
    let(:gap) { Date.new(2025, 2, 10) }

    before do
      travel_to Time.zone.local(2025, 3, 10, 12)
      (Date.new(2025, 1, 1)..Date.new(2025, 2, 28)).each { create_summary(date: it) }
      described_class.where(date: [gap, Date.new(2025, 1, 10)]).delete_all
    end

    def days_to_build(timeframe) = described_class.missing_or_stale_days_for(Timeframe.new(timeframe))

    it 'needs the missing days of the whole period for a part of it' do
      expect(days_to_build('2025-02-20')).to be_empty

      create_bonus(:battery, february, 10)
      expect(days_to_build('2025-02-20')).to eq([gap])
      expect(days_to_build('2025-01-28..2025-02-03')).to eq([gap])
      expect(days_to_build('2025-01-20')).to be_empty
    end

    it 'needs only the named dates for a page that shows no bonus' do
      create_bonus(:battery, february, 10)
      timeframe = Timeframe.new('2025-02-20')

      expect(described_class.missing_or_stale_days_for(timeframe, bonuses: Bonus.none)).to be_empty
      expect(described_class.missing_or_stale_days_for(timeframe, dates: gap..Date.new(2025, 2, 20), bonuses: Bonus.none)).to eq([gap])
    end

    it 'needs no other day for a bonus of the contract' do
      create_bonus(:contract, february, 10, period_end: Date.new(2026, 1, 31))

      expect(days_to_build('2025-02-20')).to be_empty
    end

    it 'keeps the share of the fresh days of the timeframe' do
      create_bonus(:battery, february, 10)

      expect(described_class.fresh_percentage(Timeframe.new('2025-02-20'))).to eq(100)
    end

    it 'starts the month of the installation with its first day' do
      month = Date.new(2020, 11, 1)
      create_bonus(:battery, month, 10)

      expect(days_to_build('2020-11-30')).to eq((Date.new(2020, 11, 27)..Date.new(2020, 11, 30)).to_a)
    end
  end

  describe '.reset!' do
    before do
      create_summary(
        date: Date.current,
        values: [['battery_charging_power', 'sum', 42]],
      )
    end

    it 'deletes all summaries with values' do
      expect { described_class.reset! }.to change(described_class, :count).from(
        1,
      ).to(0).and change(SummaryValue, :count).from(1).to(0)
    end
  end
end
