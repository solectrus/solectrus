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

    # Loaded again when the tab comes back
    it 'puts the hint in a frame that checks again' do
      get appearance_path

      frame = response.parsed_body.at_css('turbo-frame#outdated_stack')
      expect(frame.to_h).to include('src' => '/outdated-stack', 'complete' => anything, 'target' => '_top')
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

  describe 'GET /outdated-stack' do
    let(:frame) { response.parsed_body.at_css('turbo-frame#outdated_stack') }

    context 'when admin logged in' do
      before { login_as_admin }

      it 'reads the running versions now' do
        get outdated_stack_path

        expect(UpdateCheck).to have_received(:outdated_stack).with(fresh: true)
        expect(frame.text).to include('are outdated')
      end

      context 'when the update is done' do
        let(:outdated_stack) { [] }

        it 'empties the frame' do
          get outdated_stack_path

          expect(frame.children).to be_empty
        end
      end

      context 'when snoozed' do
        before { allow(UpdateCheck).to receive(:snoozed_outdated_stack?).and_return(true) }

        it 'empties the frame' do
          get outdated_stack_path

          expect(frame.children).to be_empty
        end
      end
    end

    # Like after the session ended: an empty frame, no redirect
    context 'when admin NOT logged in' do
      it 'empties the frame' do
        get outdated_stack_path

        expect(response).to have_http_status(:ok)
        expect(frame.children).to be_empty
        expect(UpdateCheck).not_to have_received(:outdated_stack)
      end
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
