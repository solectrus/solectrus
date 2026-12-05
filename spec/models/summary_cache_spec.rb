describe Summary do
  describe '.cache_fetch' do
    let(:dates) { Date.new(2026, 7, 1)..Date.new(2026, 7, 3) }
    let(:cache) { ActiveSupport::Cache::MemoryStore.new }

    before do
      allow(Rails).to receive(:cache).and_return(cache)
      travel_to Time.zone.local(2026, 7, 10, 12)
      [Date.new(2026, 7, 1), Date.new(2026, 7, 3)].each { create_summary(date: it) }
    end

    def fetch = described_class.cache_fetch('key', dates:) { 42 }

    it 'does not write the cache while a day has no summary' do
      expect(fetch).to eq(42)
      expect(cache.exist?('key')).to be false
    end

    it 'writes the cache when every day has a summary' do
      create_summary(date: Date.new(2026, 7, 2))

      expect(fetch).to eq(42)
      expect(cache.read('key')).to eq(42)
    end

    it 'reads a cached value, also nil' do
      cache.write('key', nil)

      expect(fetch).to be_nil
    end
  end
end
