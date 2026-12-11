describe UpdateCheck::Grant do
  include_context 'with signature verification'

  let(:answer) do
    sign_data(version: 'audit', registration_status: 'complete')
  end

  before do
    allow(UpdateCheck.instance).to receive(:latest).and_return(answer)
  end

  def expect_locked
    expect(PremiumStatus).not_to be_active
    expect(ApplicationPolicy).not_to be_heatpump
    expect(Sensor::Config).not_to be_granted
    expect(Sensor::HomePage).not_to be_granted
  end

  it 'does not grant features for an unsigned replacement of latest' do
    answer.replace(registration_status: 'complete', premium_reason: 'sponsoring')

    expect_locked
  end

  it 'does not grant features when premium fields are changed after verification' do
    expect_locked
    answer.merge!(premium_reason: 'sponsoring', premium_ends_at: nil)

    expect_locked
  end

  it 'accepts an authentic grant' do
    answer.replace(sign_data(version: 'audit', premium_reason: 'sponsoring'))

    expect(PremiumStatus).to be_active
    expect(Sensor::Config).to be_granted
    expect(Sensor::HomePage).to be_granted
  end

  it 'rejects the signed answer of another installation' do
    answer.replace(sign_data(premium_reason: 'sponsoring', setup_id: 'another-installation'))

    expect_locked
  end

  it 'stops accepting a cached grant at the end of the signed offline window' do
    answer.replace(sign_data(premium_reason: 'sponsoring', expires_at: 1.minute.from_now.iso8601))
    expect(PremiumStatus).to be_active

    travel 25.hours do
      expect_locked
    end
  end

  it 'checks the current installation even after memoizing a valid grant' do
    answer.replace(sign_data(premium_reason: 'sponsoring'))
    expect(PremiumStatus).to be_active

    Setting.setup_id += 1

    expect_locked
  end

  it 'keeps no mutable references to a verified answer' do
    answer.replace(sign_data(premium_reason: 'sponsoring', features: [{ name: 'heatpump' }]))
    verified = described_class.read(answer)

    expect { verified[:premium_reason].replace('anything') }.to raise_error(FrozenError)
    expect { verified[:features].first[:name].replace('anything') }.to raise_error(FrozenError)
    expect { verified[:features] << 'anything' }.to raise_error(FrozenError)

    answer[:features].first[:name].replace('changed after verification')

    expect_locked
  end

  it 'reuses signature verification only for equal content' do
    described_class.read(answer)
    allow(UpdateCheck::SignatureVerifier).to receive(:new).and_call_original

    described_class.read(answer.deep_dup)

    expect(UpdateCheck::SignatureVerifier).not_to have_received(:new)

    answer[:premium_reason] = 'sponsoring'
    expect_locked

    expect(UpdateCheck::SignatureVerifier).to have_received(:new).at_least(:once)
  end

  describe '.active?' do
    {
      'a grant without an end' => [{ premium_reason: 'sponsoring' }, true],
      'a grant that runs' => [{ premium_reason: 'free_trial', premium_ends_at: 1.day.from_now.iso8601 }, true],
      'a grant that ended' => [{ premium_reason: 'free_trial', premium_ends_at: 1.day.ago.iso8601 }, false],
      'a grant this release cannot name' => [{ premium_reason: 'whatever' }, true],
      'no grant' => [{}, false],
    }.each do |name, (fields, expected)|
      it "is #{expected} with #{name}" do
        answer.replace(sign_data(registration_status: 'complete', **fields))

        expect(described_class.active?).to be(expected)
      end
    end

    it 'is false without an answer' do
      allow(UpdateCheck.instance).to receive(:latest).and_return(UpdateCheck::Refresh::UNKNOWN)

      expect(described_class.active?).to be(false)
    end
  end

  context 'when the Docker image runs' do
    let(:integrity) { instance_double(ImageIntegrity, verify!: true) }

    before do
      allow(described_class.instance).to receive(:docker_image?).and_return(true)
      allow(ImageIntegrity).to receive(:new).with(Rails.root).and_return(integrity)
      answer.replace(sign_data(version: 'audit', premium_reason: 'sponsoring'))
    end

    it 'accepts an authentic grant in the signed files of the build' do
      expect(PremiumStatus).to be_active
      expect(Sensor::Config).to be_granted
      expect(Sensor::HomePage).to be_granted
    end

    it 'does not grant features in changed application files, and logs why' do
      allow(integrity).to receive(:verify!).and_raise(ImageIntegrity::Invalid, 'Application files differ from the signed image')
      allow(Rails.logger).to receive(:error)

      expect_locked
      expect(Rails.logger).to have_received(:error)
        .with('Sponsor features stay locked: Application files differ from the signed image').once
    end

    it 'checks the files once per process' do
      3.times { described_class.read(answer) }

      expect(integrity).to have_received(:verify!).once
    end
  end

  # The update server signs every field but the notifications. The client must
  # keep its answer as it came, or no grant verifies.
  context 'with the recorded answer of the update server', :recorded_answer, vcr: { cassette_name: 'version' } do
    include_context 'with remote update check'

    before { allow(UpdateCheck.instance).to receive(:latest).and_call_original }

    it 'verifies it' do
      expect(described_class.read(UpdateCheck.instance.latest)).to include(
        premium_reason: 'intro',
        setup_id: RECORDED_SETUP_ID.to_s,
      )
    end
  end

  it 'does not check application files outside the Docker image' do
    allow(ImageIntegrity).to receive(:new)
    answer.replace(sign_data(version: 'audit', premium_reason: 'sponsoring'))

    expect(PremiumStatus).to be_active
    expect(ImageIntegrity).not_to have_received(:new)
  end

  it 'rejects malformed or absent replacement answers' do
    [nil, [], { signature: 123, premium_reason: 'sponsoring' }].each do |replacement|
      expect(described_class.read(replacement)).to eq(UpdateCheck::Refresh::UNKNOWN)
    end
  end
end
