describe ServiceVersions do
  describe '.fetch_influxdb' do
    subject(:fetch_influxdb) { described_class.fetch_influxdb }

    before { allow(Influx).to receive(:version).and_return(raw_version) }

    context 'when Influx reports a recent version' do
      let(:raw_version) { 'v2.8.0' }

      it { is_expected.to eq(Gem::Version.new('2.8.0')) }

      # The report reads it under the lock of UpdateCheck
      it 'asks with a short timeout' do
        fetch_influxdb
        expect(Influx).to have_received(:version).with(timeout: 2)
      end

      # At boot, for a remote InfluxDB that is slow to connect
      it 'asks with the default timeouts when told so' do
        described_class.fetch_influxdb(timeout: nil)
        expect(Influx).to have_received(:version).with(timeout: nil)
      end
    end

    context 'when Influx reports a version without v-prefix' do
      let(:raw_version) { '2.8.0' }

      it { is_expected.to eq(Gem::Version.new('2.8.0')) }
    end

    context 'when the health probe raises' do
      let(:raw_version) { nil }

      before do
        allow(Influx).to receive(:version).and_raise(StandardError, 'boom')
        allow(Rails.logger).to receive(:error)
      end

      it { is_expected.to be_nil }
    end
  end

  describe '.fetch_postgresql' do
    subject { described_class.fetch_postgresql }

    context 'when the connection returns a server_version string' do
      before do
        allow(ApplicationRecord.connection).to receive(:select_value)
          .with('SHOW server_version')
          .and_return('16.1 (Debian 16.1-1.pgdg120+1)')
      end

      it { is_expected.to eq(Gem::Version.new('16.1')) }
    end

    context 'when the connection raises' do
      before do
        allow(ApplicationRecord.connection).to receive(:select_value)
          .with('SHOW server_version')
          .and_raise(ActiveRecord::ConnectionNotEstablished)
      end

      it { is_expected.to be_nil }
    end
  end

  describe '.reload!' do
    before do
      allow(described_class).to receive_messages(
        fetch_influxdb: Gem::Version.new('2.8.0'),
        fetch_postgresql: Gem::Version.new('17.7'),
        fetch_redis_info: { 'redis_version' => '8.2.1' },
      )
    end

    # The versions read at boot are shared by every other spec
    around do |example|
      original = described_class.const_get(:VERSIONS).get
      example.run
    ensure
      described_class.const_get(:VERSIONS).set(original)
    end

    it 'reads the versions again' do
      described_class.reload!

      expect(described_class.postgresql).to eq(Gem::Version.new('17.7'))
      expect(described_class.redis).to eq(Gem::Version.new('8.2.1'))
    end

    # A short outage of InfluxDB
    it 'keeps the known version when a reading fails' do
      described_class.reload!
      allow(described_class).to receive(:fetch_influxdb).and_return(nil)
      described_class.reload!

      expect(described_class.influxdb).to eq(Gem::Version.new('2.8.0'))
    end
  end

  describe '.warn_if_old_influxdb' do
    before do
      allow(Rails.logger).to receive(:warn)
      allow(described_class).to receive(:influxdb).and_return(version)
    end

    context 'with a version below the recommended one' do
      let(:version) { Gem::Version.new('2.6.0') }

      it 'logs a warning' do
        described_class.warn_if_old_influxdb
        expect(Rails.logger).to have_received(:warn).with(/upgrading to 2.10/)
      end
    end

    context 'with the recommended version' do
      let(:version) { Gem::Version.new('2.10') }

      it 'logs nothing' do
        described_class.warn_if_old_influxdb
        expect(Rails.logger).not_to have_received(:warn)
      end
    end
  end

  describe '.at_least?' do
    subject { described_class.at_least?(:influxdb, '2.2') }

    context 'when the version is greater' do
      before { allow(described_class).to receive(:influxdb).and_return(Gem::Version.new('2.8.0')) }

      it { is_expected.to be true }
    end

    context 'when the version is exactly equal' do
      before { allow(described_class).to receive(:influxdb).and_return(Gem::Version.new('2.2')) }

      it { is_expected.to be true }
    end

    context 'when the version is older' do
      before { allow(described_class).to receive(:influxdb).and_return(Gem::Version.new('2.1.0')) }

      it { is_expected.to be false }
    end

    context 'when the version is unknown' do
      before { allow(described_class).to receive(:influxdb).and_return(nil) }

      it { is_expected.to be false }
    end

    context 'when the cache runs on Valkey' do
      before { allow(described_class).to receive(:redis).and_return('valkey-8.1.4') }

      it { expect(described_class.at_least?(:redis, '7.2')).to be false }
    end
  end

  describe '.fetch_redis' do
    subject { described_class.fetch_redis }

    context 'when Rails.cache is a Redis cache' do
      let(:redis) { instance_double(Redis, info: { 'redis_version' => '7.4.0' }) }
      let(:pool) { instance_double(ConnectionPool) }
      let(:redis_cache) do
        instance_double(ActiveSupport::Cache::RedisCacheStore, redis: pool)
      end

      before do
        allow(Rails).to receive(:cache).and_return(redis_cache)
        allow(pool).to receive(:with).and_yield(redis)
      end

      it { is_expected.to eq(Gem::Version.new('7.4.0')) }
    end

    # Valkey reports a fixed redis_version for compatibility
    context 'when the server is Valkey' do
      let(:info) do
        { 'redis_version' => '7.2.4', 'server_name' => 'valkey', 'valkey_version' => '8.1.4' }
      end

      it { expect(described_class.fetch_redis(info)).to eq('valkey-8.1.4') }
    end

    context 'when the version is no version' do
      it { expect(described_class.fetch_redis('redis_version' => 'unknown')).to be_nil }
    end

    context 'with a real Redis', :redis do
      it { is_expected.to be >= Gem::Version.new('7.2') }
    end

    context 'when Rails.cache is not Redis-backed' do
      it { is_expected.to be_nil }
    end

    context 'when querying Redis raises' do
      let(:pool) { instance_double(ConnectionPool) }
      let(:redis_cache) do
        instance_double(ActiveSupport::Cache::RedisCacheStore, redis: pool)
      end

      before do
        allow(Rails).to receive(:cache).and_return(redis_cache)
        allow(pool).to receive(:with).and_raise(Redis::CannotConnectError)
      end

      it { is_expected.to be_nil }
    end

    # .fetch_redis reads the answer outside the rescue
    context 'when INFO answers no hash' do
      let(:pool) { instance_double(ConnectionPool) }
      let(:redis_cache) do
        instance_double(ActiveSupport::Cache::RedisCacheStore, redis: pool)
      end

      before do
        allow(Rails).to receive(:cache).and_return(redis_cache)
        allow(pool).to receive(:with).and_return([{ 'redis_version' => '7.4.0' }])
      end

      it { is_expected.to be_nil }
    end
  end
end
