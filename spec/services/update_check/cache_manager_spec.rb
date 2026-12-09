describe UpdateCheck::CacheManager do
  subject(:cache_manager) { described_class.new }

  include_context 'with cache'

  let(:test_data) { { version: 'v1.3.0', registration_status: 'complete' } }
  let(:cache_key) { cache_manager.cache_key }
  let(:fresh_until) { 1.hour.from_now }
  let(:usable_until) { 25.hours.from_now }

  before do
    allow(Rails.configuration.x.git).to receive(:commit_version).and_return(
      'abc123',
    )
  end

  describe '#get' do
    subject(:result) { cache_manager.get }

    context 'when no cache exists' do
      it { is_expected.to be_nil }
    end

    context 'when only local cache exists and is valid' do
      before do
        cache_manager.set(test_data, fresh_until:, usable_until:)
        Rails.cache.clear # Clear Rails cache but keep local cache
      end

      it 'returns the wrapped entry from local cache' do
        expect(result).to include(
          data: test_data,
          fresh_until: be_within(1.second).of(fresh_until),
          usable_until: be_within(1.second).of(usable_until),
        )
      end
    end

    context 'when only Rails cache exists' do
      before do
        cache_manager.set(test_data, fresh_until:, usable_until:)
        # Clear local cache only
        cache_manager.instance_variable_get(:@local_cache).clear
      end

      it 'returns the wrapped entry from Rails cache' do
        expect(result[:data]).to eq(test_data)
      end

      it 'populates local cache for subsequent calls' do
        expect(result[:data]).to eq(test_data)

        Rails.cache.clear

        expect(cache_manager.get[:data]).to eq(test_data)
      end
    end

    context 'when local cache is expired but Rails cache is valid' do
      before { cache_manager.set(test_data, fresh_until:, usable_until:) }

      it 'returns data from Rails cache' do
        travel 6.minutes do
          expect(result[:data]).to eq(test_data)
        end
      end
    end

    context 'when both caches are expired' do
      before do
        cache_manager.set(
          test_data,
          fresh_until: 1.second.from_now,
          usable_until: 2.seconds.from_now,
        )
        travel 6.minutes
      end

      it { is_expected.to be_nil }
    end
  end

  describe '#set' do
    it 'stores wrapped entry in both caches' do
      cache_manager.set(test_data, fresh_until:, usable_until:)

      expect(Rails.cache.read(cache_key)).to include(data: test_data)
      expect(cache_manager.get[:data]).to eq(test_data)
    end

    it 'stores the commit version beside the answer' do
      cache_manager.set(test_data, fresh_until:, usable_until:)

      expect(cache_manager.get[:version]).to eq('abc123')
    end

    it 'sets Rails cache TTL to usable_until' do
      cache_manager.set(test_data, fresh_until:, usable_until:)

      travel 24.hours do
        expect(Rails.cache.read(cache_key)).to be_present
      end

      travel 26.hours do
        expect(Rails.cache.read(cache_key)).to be_nil
      end
    end

    it 'sets 5-minute expiration for local cache regardless of usable_until' do
      cache_manager.set(
        test_data,
        fresh_until:,
        usable_until: 1.day.from_now,
      )

      travel 4.minutes do
        expect(cache_manager.cached_local?).to be true
      end

      travel 6.minutes do
        expect(cache_manager.cached_local?).to be false
      end
    end
  end

  describe '#expire' do
    before { cache_manager.set(test_data, fresh_until:, usable_until:) }

    it 'keeps the answer usable, but no longer fresh' do
      freeze_time do
        cache_manager.expire

        expect(cache_manager.get).to include(data: test_data, fresh_until: Time.current, usable_until:)
        expect(Rails.cache.read(cache_key)).to include(fresh_until: Time.current)
      end
    end

    context 'without an answer' do
      before { cache_manager.delete }

      it { expect { cache_manager.expire }.not_to raise_error }
    end

    # The store can keep an entry beyond its end. Written again, it would have
    # no end at all.
    context 'when the answer is no longer usable' do
      let(:entry) { { data: test_data, fresh_until: 2.hours.ago, usable_until: 1.minute.ago } }

      before do
        cache_manager.delete
        Rails.cache.write(cache_key, entry)
      end

      it 'leaves it alone' do
        allow(Rails.cache).to receive(:write).and_call_original

        cache_manager.expire

        expect(Rails.cache).not_to have_received(:write)
      end
    end
  end

  describe '#delete' do
    before { cache_manager.set(test_data, fresh_until:, usable_until:) }

    it 'removes data from both caches' do
      expect(cache_manager.cached?).to be true

      cache_manager.delete

      expect(cache_manager.cached?).to be false
      expect(Rails.cache.read(cache_key)).to be_nil
    end
  end

  describe 'retry throttle' do
    it 'is not throttled by default' do
      expect(cache_manager.retry_throttled?).to be false
    end

    it 'becomes throttled after throttle_retry!' do
      cache_manager.throttle_retry!(15.minutes)
      expect(cache_manager.retry_throttled?).to be true
    end

    it 'expires after the given duration' do
      cache_manager.throttle_retry!(15.minutes)

      travel 14.minutes do
        expect(cache_manager.retry_throttled?).to be true
      end

      travel 16.minutes do
        expect(cache_manager.retry_throttled?).to be false
      end
    end

    it 'can be cleared explicitly' do
      cache_manager.throttle_retry!(15.minutes)
      cache_manager.clear_retry_throttle

      expect(cache_manager.retry_throttled?).to be false
    end
  end

  describe '#cached_local?' do
    subject { cache_manager.cached_local? }

    context 'when no local cache exists' do
      it { is_expected.to be false }
    end

    context 'when local cache exists and is valid' do
      before { cache_manager.set(test_data, fresh_until:, usable_until:) }

      it { is_expected.to be true }
    end

    context 'when local cache exists but is expired' do
      before do
        cache_manager.set(test_data, fresh_until:, usable_until:)
        travel 6.minutes # Local cache expires after 5 minutes
      end

      it { is_expected.to be false }
    end
  end

  describe '#cached_rails?' do
    subject { cache_manager.cached_rails? }

    context 'when no Rails cache exists' do
      it { is_expected.to be false }
    end

    context 'when Rails cache exists and is valid' do
      before { cache_manager.set(test_data, fresh_until:, usable_until:) }

      it { is_expected.to be true }
    end

    context 'when Rails cache exists but is expired' do
      before do
        cache_manager.set(
          test_data,
          fresh_until: 30.seconds.from_now,
          usable_until: 1.minute.from_now,
        )
        travel 2.minutes
      end

      it { is_expected.to be false }
    end
  end

  describe '#cached?' do
    subject(:cached?) { cache_manager.cached? }

    context 'when no cache exists' do
      it { is_expected.to be false }
    end

    context 'when both caches exist' do
      before { cache_manager.set(test_data, fresh_until:, usable_until:) }

      it { is_expected.to be true }
    end

    context 'when local cache is expired but Rails cache is valid' do
      before { cache_manager.set(test_data, fresh_until:, usable_until:) }

      it 'returns true because Rails cache is still valid' do
        travel 6.minutes do
          expect(cached?).to be true
        end
      end
    end

    context 'when both caches are expired' do
      before do
        cache_manager.set(
          test_data,
          fresh_until: 1.second.from_now,
          usable_until: 2.seconds.from_now,
        )
        travel 6.minutes
      end

      it { is_expected.to be false }
    end
  end

  # An update must not bring back a sponsoring page the admin just dismissed.
  describe '#skip_prompt!' do
    it 'outlives an update' do
      cache_manager.skip_prompt!(7.days)

      allow(Rails.configuration.x.git).to receive(:commit_version).and_return(
        'def456',
      )

      expect(cache_manager.skipped_prompt?).to be true
    end
  end

  describe '#cache_key' do
    subject(:cache_key) { cache_manager.cache_key }

    # The answer of the previous version must stay reachable after an update.
    it 'does not change with the commit version' do
      expect { allow(Rails.configuration.x.git).to receive(:commit_version).and_return('def456') }
        .not_to(change(cache_manager, :cache_key))
    end
  end
end
