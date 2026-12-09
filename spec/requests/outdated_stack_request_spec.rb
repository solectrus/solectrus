describe 'Outdated stack' do
  let(:outdated_stack) do
    [
      { component: 'postgresql', version: '16.16', reason: 'upgrade_available' },
      { component: 'redis', version: '7.4.2', reason: 'upgrade_available' },
      { component: 'influxdb', version: '2.7.12', reason: 'end_of_life' },
    ]
  end

  before { allow(UpdateCheck).to receive(:outdated_stack).and_return(outdated_stack) }

  describe 'the hint' do
    before { login_as_admin }

    it 'shows the hint with the link to HELIOS' do
      get appearance_path

      expect(response.body).to include(
        '<strong>PostgreSQL</strong> 16, <strong>Redis</strong> 7.4, and <strong>InfluxDB</strong> 2.7 are outdated.',
      )
      expect(response.body).to include(helios_url(campaign: 'outdated-stack'))
    end

    # One bar at most
    it 'gives way to the registration banner' do
      allow(UpdateCheck).to receive_messages(
        registration_status: 'unregistered',
        unregistered?: true,
        registration_reminder_due?: true,
      )

      get appearance_path

      expect(response.body).to include('This SOLECTRUS installation is not registered yet')
      expect(response.body).not_to include('<strong>PostgreSQL</strong>')
    end
  end

  describe 'POST /outdated-stack/snooze' do
    include_context 'with cache'

    context 'when admin logged in' do
      before { login_as_admin }

      it 'snoozes the hint and returns' do
        post snooze_outdated_stack_path, headers: { 'HTTP_REFERER' => house_home_url }

        expect(UpdateCheck).to be_snoozed_outdated_stack
        expect(response).to redirect_to(house_home_url)
      end

      # The sponsoring page redirects every other request
      it 'snoozes even while the sponsoring prompt is open' do
        allow(UpdateCheck).to receive(:prompt?).and_return(true)

        post snooze_outdated_stack_path

        expect(UpdateCheck).to be_snoozed_outdated_stack
        expect(response).to redirect_to(root_path)
      end
    end

    context 'when admin NOT logged in' do
      it 'is forbidden' do
        post snooze_outdated_stack_path

        expect(response).to have_http_status(:forbidden)
        expect(UpdateCheck).not_to be_snoozed_outdated_stack
      end
    end
  end
end
