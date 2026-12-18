describe Currency do
  describe '.code' do
    subject { described_class.code }

    before { allow(Rails.configuration.x).to receive(:currency).and_return('CHF') }

    it { is_expected.to eq('CHF') }
  end

  describe '.eur?' do
    it 'is true with the default currency' do
      expect(described_class).to be_eur
    end

    context 'with another currency' do
      before { allow(Rails.configuration.x).to receive(:currency).and_return('CHF') }

      it { expect(described_class).not_to be_eur }
    end
  end

  describe '.symbol' do
    subject { described_class.symbol }

    context 'when the configured currency has a known symbol' do
      before { allow(Rails.configuration.x).to receive(:currency).and_return('USD') }

      it { is_expected.to eq('$') }
    end

    context 'when the configured currency has no known symbol' do
      before { allow(Rails.configuration.x).to receive(:currency).and_return('CHF') }

      it 'falls back to the code itself' do
        is_expected.to eq('CHF')
      end
    end

    context 'with the default currency' do
      it { is_expected.to eq('€') }
    end

    context 'with an explicit code' do
      it { expect(described_class.symbol('GBP')).to eq('£') }
      it { expect(described_class.symbol('SEK')).to eq('SEK') }
    end
  end

  describe '.subunit_symbol' do
    it { expect(described_class.subunit_symbol).to eq('ct') }
    it { expect(described_class.subunit_symbol('USD')).to eq('¢') }
    it { expect(described_class.subunit_symbol('GBP')).to eq('p') }
    it { expect(described_class.subunit_symbol('CHF')).to be_nil }
  end

  describe '.to_subunit' do
    it { expect(described_class.to_subunit(0.1145)).to eq(11.45) }
    it { expect(described_class.to_subunit(0.115421)).to eq(11.54) }
  end

  describe '.input_value' do
    it { expect(described_class.input_value(BigDecimal('13.9'))).to eq('13.90') }
    it { expect(described_class.input_value(BigDecimal(5))).to eq('5.00') }
    it { expect(described_class.input_value(BigDecimal('110.71'))).to eq('110.71') }
    it { expect(described_class.input_value(BigDecimal('0.30912'))).to eq('0.30912') }
    it { expect(described_class.input_value(BigDecimal('-229.1'))).to eq('-229.10') }
    it { expect(described_class.input_value(nil)).to be_nil }
  end
end
