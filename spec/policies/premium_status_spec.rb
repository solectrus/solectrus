describe PremiumStatus do
  include_context 'with signature verification'

  let(:fields) { {} }

  before do
    allow(UpdateCheck.instance).to receive(:latest).and_return(sign_data(fields))
  end

  describe '.reason' do
    subject(:reason) { described_class.reason }

    %w[intro development whatever].each do |name|
      context "when the server grants #{name}" do
        let(:fields) { { premium_reason: name } }

        it { is_expected.to eq(name.to_sym) }
      end
    end

    context 'without a grant' do
      it { is_expected.to be_nil }
    end
  end

  describe '.active?' do
    subject(:active?) { described_class.active? }

    context 'without a grant' do
      it { is_expected.to be(false) }
    end

    context 'with a grant without an end' do
      let(:fields) { { premium_reason: 'whatever' } }

      it { is_expected.to be(true) }
    end

    context 'with a grant whose end has passed' do
      let(:fields) { { premium_reason: 'intro', premium_ends_at: 1.minute.ago.iso8601 } }

      it { is_expected.to be(false) }
    end

    context 'with a grant that ends in the future' do
      let(:fields) { { premium_reason: 'free_trial', premium_ends_at: 1.minute.from_now.iso8601 } }

      it { is_expected.to be(true) }
    end
  end

  describe '.ends_at' do
    subject(:ends_at) { described_class.ends_at }

    let(:deadline) { 2.days.from_now.change(usec: 0) }

    %w[intro free_trial whatever].each do |name|
      context "when #{name} has an end" do
        let(:fields) { { premium_reason: name, premium_ends_at: deadline.iso8601 } }

        it { is_expected.to eq(deadline) }
      end
    end

    context 'with an unlimited grant' do
      let(:fields) { { premium_reason: 'sponsoring' } }

      it { is_expected.to be_nil }
    end

    context 'without a grant' do
      it { is_expected.to be_nil }
    end
  end
end
