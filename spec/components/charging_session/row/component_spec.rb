describe ChargingSession::Row::Component, type: :component do
  subject(:html) { render_inline(described_class.new(charging_session:)) }

  let(:car) { Car.new(id: 1, battery_kwh: 50) }
  let(:started_at) { Time.zone.local(2026, 6, 15, 12) }

  def session(**) = ChargingSession.new(kind: :wallbox, car:, started_at:, ended_at: started_at + 2.hours, kwh: 20, **)

  # The dots that pulse while the session charges
  def dots = html.css(%([role="img"][aria-label="#{I18n.t('charging_sessions.ongoing')}"]))

  before { allow(vc_test_controller).to receive(:admin?).and_return(false) }

  context 'with an ongoing session' do
    let(:charging_session) { session(ongoing: true) }

    it 'marks it with a pulsing dot, on the desktop and on a phone' do
      expect(dots.size).to eq(2)
      expect(dots.css('.animate-ping').size).to eq(2)
    end
  end

  # The list of each kind names the place of each session on a phone
  context 'with a mixed list' do
    subject(:html) { render_inline(described_class.new(charging_session:, mixed: true)) }

    let(:charging_session) { session }

    def place = html.css('span').find { it.text.strip == I18n.t('places.labels.home') }

    it 'names the place of a wallbox session' do
      expect(place['class']).not_to include('sr-only')
    end

    context 'with a PV share' do
      let(:charging_session) { session(kwh_grid: 5) }

      it 'has the share as a ring and no bar beside the place' do
        expect(html.css('[role=img][aria-label]').pluck('aria-label')).to eq([I18n.t('splitter.pv_percent', percent: 75)])
        expect(html.text).not_to include('75%')
        expect(place['class']).not_to include('sr-only')
      end
    end

    context 'with an offsite session' do
      let(:charging_session) { session(kind: :offsite) }

      it 'starts with a ring around its icon' do
        expect(html.at_css('.rounded-full .fa-charging-station')).to be_present
      end
    end
  end

  # A list of one car names it in its filter
  context 'without the car' do
    let(:car) { Car.new(id: 1, name: 'Trabant', short_name: 'Trabi') }
    let(:charging_session) { session }

    it 'leaves it out of a mixed list' do
      html = render_inline(described_class.new(charging_session:, mixed: true, show_car: false))
      expect(html.text).not_to include('Trabi')
    end

    it 'keeps it in the second line of a phone, where the place is hidden' do
      html = render_inline(described_class.new(charging_session:, show_car: false))
      expect(html.css('span.lg\\:hidden').map { it.text.strip }).to include('Trabi')
    end
  end

  context 'with a finished session' do
    let(:charging_session) { session(soc_from: 30, soc_to: 70) }

    it 'has no dot' do
      expect(dots).to be_empty
    end
  end

  # 75 -> 75 % with 20 kWh
  context 'with a state of charge that contradicts the energy' do
    let(:charging_session) { session(soc_from: 75, soc_to: 75) }

    it 'explains it in a tooltip' do
      hint = html.at_css('[data-tooltip-target="html"]').text.squish

      expect(hint).to include(I18n.t('charging_sessions.soc_finding.mismatch.text').upcase_first)
      expect(hint).to include(I18n.t('charging_sessions.soc_finding.mismatch.hint'))
    end
  end
end
