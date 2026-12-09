describe Banner::OutdatedStack::Component, type: :component do
  subject(:component) { described_class.new(entries:, helios:) }

  let(:helios) { false }
  let(:entries) { [{ component: 'postgresql', version: '17.7', reason: 'upgrade_available' }] }

  before { render_inline(component) }

  context 'with several components' do
    let(:entries) do
      [
        { component: 'influxdb', version: '2.7.12', reason: 'end_of_life' },
        { component: 'postgresql', version: '16.16', reason: 'upgrade_available' },
        { component: 'redis', version: '8.10.2', reason: 'patch_available' },
      ]
    end

    it 'names the release line of each, the name in bold' do
      expect(page).to have_text('InfluxDB 2.7, PostgreSQL 16, and Redis 8.10 are outdated.')
      expect(page).to have_css('strong', count: 3)
      expect(page).to have_css('strong', exact_text: 'PostgreSQL')
    end
  end

  it 'tells only the finding, and the button offers HELIOS' do
    expect(page).to have_text('PostgreSQL 17 is outdated.')
    expect(page).to have_link('Easier with HELIOS', href: %r{/helios\?campaign=outdated-stack\z})
  end

  # The phone shows the short label alone
  it 'has a short label for a phone' do
    expect(page).to have_css('a span.sm\:hidden', text: 'HELIOS')
    expect(page).to have_css('a span.max-sm\:hidden', text: 'Easier with HELIOS')
  end

  it 'offers to remind later' do
    expect(page).to have_button('Remind me later')
    expect(page).to have_css("form[action='/outdated-stack/snooze']")
  end

  context 'when HELIOS runs' do
    let(:helios) { true }

    it { expect(page).to have_link('Update in HELIOS', href: %r{/helios\?campaign=outdated-stack\z}) }
  end

  context 'when HELIOS itself is outdated' do
    let(:helios) { true }
    let(:entries) { [{ component: 'helios', version: 'v1.7.0', reason: 'patch_available' }] }

    it 'calls it outdated' do
      expect(page).to have_text('HELIOS 1.7.0 is outdated.')
      expect(page).to have_css('strong', count: 1)
      expect(page).to have_css('strong', exact_text: 'HELIOS')
    end

    # Nothing to update in HELIOS, only Watchtower to check
    it { expect(page).to have_link('Open HELIOS', href: %r{/helios\?campaign=outdated-stack\z}) }

    context 'with outdated databases too' do
      let(:entries) do
        [
          { component: 'postgresql', version: '17.7', reason: 'upgrade_available' },
          { component: 'helios', version: 'v1.7.0', reason: 'patch_available' },
        ]
      end

      it 'names both' do
        expect(page).to have_text('PostgreSQL 17 and HELIOS 1.7.0 are outdated.')
        expect(page).to have_link('Update in HELIOS')
      end
    end
  end

  context 'with the German locale' do
    around { |example| I18n.with_locale(:de) { example.run } }

    let(:entries) do
      [
        { component: 'influxdb', version: '2.7.12', reason: 'end_of_life' },
        { component: 'postgresql', version: '17.7', reason: 'upgrade_available' },
        { component: 'redis', version: '8.10.2', reason: 'patch_available' },
      ]
    end

    it 'renders the German text' do
      expect(page).to have_text('InfluxDB 2.7, PostgreSQL 17 und Redis 8.10 sind veraltet.')
      expect(page).to have_link('Einfacher mit HELIOS')
      expect(page).to have_button('Später erinnern')
    end
  end

  # HeliosCheck finds no HELIOS, but the last report named one
  context 'when HELIOS is outdated, but not found here' do
    let(:entries) { [{ component: 'helios', version: 'v1.7.0', reason: 'patch_available' }] }

    it { expect(component.render?).to be false }
  end

  # A later update server can name more
  context 'with an unknown component or reason' do
    let(:entries) do
      [
        { component: 'mariadb', version: '11.4', reason: 'end_of_life' },
        { component: 'redis', version: '7.4.2', reason: 'eol_soon' },
      ]
    end

    it { expect(component.render?).to be false }
  end

  context 'without entries' do
    let(:entries) { [] }

    it { expect(component.render?).to be false }
  end
end
