describe UserAgentBuilder, with_setup_id: 0 do
  let(:user_agent) { described_class.instance }

  describe '#to_s' do
    before do
      allow(Etc).to receive(:uname).and_return(
        sysname: 'Linux',
        release: '6.1.0',
        machine: 'aarch64',
      )

      allow(Rails.configuration.x.git).to receive(:commit_version).and_return(
        'v1.3.0',
      )

      allow(AppDigest).to receive(:current).and_return(nil)

      # Default: all optional service tokens disabled so each context can
      # opt-in to exactly the one it wants to verify
      allow(ServiceVersions).to receive_messages(
        influxdb: nil,
        postgresql: nil,
        redis: nil,
      )

      allow(UpdateCheck).to receive(:profile_code).and_return(0)
      allow(ServiceVersions).to receive(:reload!)
    end

    it 'starts with the application, version and system info' do
      expect(user_agent.to_s).to start_with(
        'SOLECTRUS/v1.3.0 (Linux; aarch64; 6.1.0; 0)',
      )
    end

    # A database can be updated while the app runs
    it 'reads the versions again for each report' do
      user_agent.to_s
      expect(ServiceVersions).to have_received(:reload!)
    end

    # An installation has one, a working copy has not.
    context 'with a digest of the installation' do
      before { allow(AppDigest).to receive(:current).and_return('1a2b3c4d') }

      it 'names it beside the application' do
        expect(user_agent.to_s).to start_with('SOLECTRUS-1a2b3c4d/v1.3.0')
      end
    end

    it 'includes the profile code' do
      expect(user_agent.to_s).to include('FEATURES/0')
    end

    context 'with a non-zero profile code' do
      before { allow(UpdateCheck).to receive(:profile_code).and_return(1) }

      it 'includes it in the user agent' do
        expect(user_agent.to_s).to include('FEATURES/1')
      end
    end

    context 'when Helios is available' do
      before { allow(HeliosCheck).to receive(:version).with(cached: false).and_return('v0.1.1-4-g6bebca2') }

      it 'appends a helios token with version' do
        expect(user_agent.to_s).to include('HELIOS/v0.1.1-4-g6bebca2')
      end
    end

    context 'when InfluxDB version is available' do
      before { allow(ServiceVersions).to receive(:influxdb).and_return(Gem::Version.new('2.8.0')) }

      it 'appends an influxdb token with version' do
        expect(user_agent.to_s).to include('INFLUXDB/2.8.0')
      end
    end

    context 'when PostgreSQL version is available' do
      before { allow(ServiceVersions).to receive(:postgresql).and_return(Gem::Version.new('16.1')) }

      it 'appends a postgresql token with version' do
        expect(user_agent.to_s).to include('POSTGRESQL/16.1')
      end
    end

    context 'when Redis version is available' do
      before { allow(ServiceVersions).to receive(:redis).and_return(Gem::Version.new('7.4.0')) }

      it 'appends a redis token with version' do
        expect(user_agent.to_s).to include('REDIS/7.4.0')
      end
    end

    # A variant of Redis, which the update server does not judge
    context 'when the cache runs on Valkey' do
      before { allow(ServiceVersions).to receive(:redis).and_return('valkey-8.1.4') }

      it { expect(user_agent.to_s).to include('REDIS/valkey-8.1.4') }
    end

    context 'when all service versions are available' do
      before do
        allow(HeliosCheck).to receive(:version).with(cached: false).and_return('v0.1.1-4-g6bebca2')
        allow(ServiceVersions).to receive_messages(
          influxdb: Gem::Version.new('2.8.0'),
          postgresql: Gem::Version.new('16.1'),
          redis: Gem::Version.new('7.4.0'),
        )
      end

      it 'appends all service tokens with versions' do
        expect(user_agent.to_s)
          .to include('HELIOS/v0.1.1-4-g6bebca2')
          .and include('INFLUXDB/2.8.0')
          .and include('POSTGRESQL/16.1')
          .and include('REDIS/7.4.0')
      end
    end
  end
end
