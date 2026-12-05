describe 'Settings' do
  describe 'GET /settings' do
    context 'when not logged in' do
      it 'returns http forbidden' do
        get '/settings'
        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'when logged in as admin' do
      before { login_as_admin }

      it 'lists the settings sections' do
        get '/settings'

        expect(response).to have_http_status(:success)
        expect(response.body).to include(
          'href="/settings/plant"',
          'href="/settings/tariffs"',
          'href="/settings/sensors"',
          'href="/settings/ai_access"',
          'href="/settings/system"',
        )
      end
    end
  end

  describe 'GET /settings/plant' do
    context 'when logged in as admin' do
      before { login_as_admin }

      # A phone lists the cash flows below the data of the PV system
      it 'shows the data and links to the cash flows' do
        get '/settings/plant'

        expect(response).to have_http_status(:success)
        expect(response.parsed_body.css('main a').pluck('href')).to include('/settings/cash_flows')
      end
    end
  end

  describe 'PATCH /settings/plant' do
    context 'when not logged in' do
      it 'fails' do
        patch '/settings/plant', params: { setting: { plant_name: 'Test' } }
        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'when logged in as admin' do
      before { login_as_admin }

      it 'saves the name and the operator' do
        patch '/settings/plant', params: { setting: { plant_name: ' Test ', operator_name: 'John' } }
        expect(response).to redirect_to(edit_settings_plant_path)

        expect(Setting.plant_name).to eq('Test')
        expect(Setting.operator_name).to eq('John')
      end
    end
  end

  describe 'GET /settings/tariffs' do
    context 'when logged in as admin' do
      before { login_as_admin }

      # A phone lists the tariffs, the desktop opens the first one
      it 'lists the tariffs' do
        get '/settings/tariffs'

        expect(response).to have_http_status(:success)
        expect(response.parsed_body.css('main a').pluck('href')).to include('/settings/prices/electricity', '/settings/prices/feed_in')
      end
    end
  end

  describe 'GET /settings/system' do
    context 'when not logged in' do
      it 'returns http forbidden' do
        get '/settings/system'
        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'when logged in as admin' do
      before { login_as_admin }

      it 'returns http success' do
        get '/settings/system'
        expect(response).to have_http_status(:success)
      end

      context 'with summaries' do
        let(:timeframe) { Timeframe.all }
        let(:dates) { (timeframe.effective_beginning_date..timeframe.effective_ending_date).to_a }

        before do
          travel_to Time.zone.local(2020, 12, 6, 12)
          dates.drop(1).each { Summary.create!(date: it, updated_at: it + 2.days) }
        end

        it 'counts a missing day' do
          get '/settings/system'

          expect(response.parsed_body.at_css('turbo-frame#summaries').text).to include(I18n.t('settings.system.summaries.available'), '90 %')
        end
      end

      it 'tells that no summary exists' do
        get '/settings/system'
        expect(response.body).to include(I18n.t('settings.system.summaries.zero'))
      end
    end
  end

  describe 'GET /settings/ai_access' do
    context 'when not logged in' do
      it 'returns http forbidden' do
        get '/settings/ai_access'
        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'when logged in as admin' do
      before { login_as_admin }

      it 'returns http success' do
        get '/settings/ai_access'
        expect(response).to have_http_status(:success)
      end
    end
  end

  describe 'PATCH /settings/ai_access' do
    context 'when not logged in' do
      it 'fails' do
        patch '/settings/ai_access', params: { setting: { mcp_enabled: '1' } }
        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'when logged in as admin' do
      before { login_as_admin }

      context 'when a sponsor' do
        before { allow(ApplicationPolicy).to receive(:mcp?).and_return(true) }

        it 'enables MCP without rotating the signing secret' do
          expect do
            patch '/settings/ai_access',
                  params: {
                    setting: {
                      mcp_enabled: '1',
                    },
                  }
          end.not_to change(Setting, :mcp_oauth_secret)
          expect(response).to redirect_to(edit_settings_ai_access_path)

          expect(Setting.mcp_enabled).to be(true)
        end

        it 'disables MCP and drops all connected clients' do
          Setting.mcp_enabled = true
          token = McpOauth.encode_access_token(base_url: 'http://www.example.com')

          patch '/settings/ai_access',
                params: {
                  setting: {
                    mcp_enabled: '0',
                  },
                }
          expect(response).to redirect_to(edit_settings_ai_access_path)

          expect(Setting.mcp_enabled).to be(false)
          # Rotating the signing secret invalidates every issued token.
          expect(
            McpOauth.valid_access_token?(token, base_url: 'http://www.example.com'),
          ).to be_nil
        end

        # The parts of MCP, which hold only while MCP is on
        %i[mcp_raw_data mcp_locations mcp_write].each do |part|
          describe "the part #{part}" do
            before { Setting.mcp_enabled = true }

            it 'is allowed, and taken back' do
              patch '/settings/ai_access', params: { setting: { mcp_enabled: '1', part => '1' } }
              expect(Setting.public_send(part)).to be(true)

              patch '/settings/ai_access', params: { setting: { mcp_enabled: '1', part => '0' } }
              expect(Setting.public_send(part)).to be(false)
            end

            it 'is taken back with MCP, also from a form that still holds it' do
              Setting.public_send(:"#{part}=", true)

              patch '/settings/ai_access', params: { setting: { mcp_enabled: '0', part => '1' } }

              expect(Setting.public_send(part)).to be(false)
            end

            it 'stays off when MCP is switched on again' do
              Setting.mcp_enabled = false
              Setting.public_send(:"#{part}=", true)

              patch '/settings/ai_access', params: { setting: { mcp_enabled: '1' } }

              expect(Setting.public_send(part)).to be(false)
            end

            it 'is refused while MCP is off' do
              Setting.mcp_enabled = false

              patch '/settings/ai_access', params: { setting: { part => '1' } }

              expect(Setting.public_send(part)).to be(false)
            end

            # The checkbox of MCP shows and hides it in the browser (checkbox-reveal)
            it 'hides its checkbox while MCP is off, and leaves it unchecked' do
              Setting.public_send(:"#{part}=", true)
              checkbox = "[data-checkbox-reveal-target='part'] input[type='checkbox'][name='setting[#{part}]']"
              get '/settings/ai_access'
              expect(response.parsed_body.at_css('[data-checkbox-reveal-target="part"]')['hidden']).to be_nil
              expect(response.parsed_body.at_css(checkbox)['checked']).not_to be_nil

              Setting.mcp_enabled = false
              get '/settings/ai_access'
              expect(response.parsed_body.at_css('[data-checkbox-reveal-target="part"]')['hidden']).not_to be_nil
              expect(response.parsed_body.at_css(checkbox)['checked']).to be_nil
            end
          end
        end
      end

      context 'when not a sponsor' do
        before { allow(ApplicationPolicy).to receive(:mcp?).and_return(false) }

        it 'refuses to enable MCP' do
          patch '/settings/ai_access', params: { setting: { mcp_enabled: '1' } }
          expect(response).to redirect_to(edit_settings_ai_access_path)

          expect(Setting.mcp_enabled).to be(false)
        end

        it 'refuses to allow a part of MCP' do
          patch '/settings/ai_access', params: { setting: { mcp_raw_data: '1', mcp_locations: '1', mcp_write: '1' } }

          expect(Setting.mcp_raw_data).to be(false)
          expect(Setting.mcp_locations).to be(false)
          expect(Setting.mcp_write).to be(false)
        end
      end
    end
  end

  describe 'GET /settings/prices' do
    it_behaves_like 'localized request', '/settings/prices'

    context 'when not logged in' do
      it 'returns http forbidden' do
        get '/settings/prices'
        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'when logged in as admin' do
      before { login_as_admin }

      context 'when name is "electricity"' do
        it 'returns http success' do
          get '/settings/prices/electricity'
          expect(response).to have_http_status(:success)
        end
      end

      context 'when name is "feed_in"' do
        it 'returns http success' do
          get '/settings/prices/feed_in'
          expect(response).to have_http_status(:success)
        end
      end

      context 'when name is not given' do
        it 'redirects' do
          get '/settings/prices'
          expect(response).to have_http_status(:redirect)
        end
      end
    end
  end

  describe 'PATCH /settings/prices/:id' do
    before { login_as_admin }

    let!(:price) do
      Price.create!(
        name: :electricity,
        starts_at: Date.new(2024, 1, 1),
        amount_per_kwh: 0.3,
      )
    end

    context 'when submitted from the modal' do
      it 'responds with the updated list' do
        patch "/settings/prices/#{price.id}",
              params: { price: { note: 'New tariff' } },
              headers: { 'Turbo-Frame' => 'modal' },
              as: :turbo_stream

        expect(response.body).to include(
          '<turbo-stream action="update" target="list">',
        )
        expect(response.body).to include('New tariff')
      end
    end

    context 'when submitted from its page' do
      it 'goes back to the list in the history' do
        patch "/settings/prices/#{price.id}",
              params: { price: { note: 'New tariff' } },
              as: :turbo_stream

        aggregate_failures do
          expect(response.body).to include('<turbo-stream action="back_to" target="/settings/prices/electricity">')
          expect(flash[:notice]).to be_present
          expect(price.reload.note).to eq('New tariff')
        end
      end

      it 'leads back to the list without Turbo Streams' do
        patch "/settings/prices/#{price.id}",
              params: { price: { note: 'New tariff' } }

        expect(response).to redirect_to('/settings/prices/electricity')
        expect(response).to have_http_status(:see_other)
        expect(price.reload.note).to eq('New tariff')
      end
    end

    it 'makes a price of an AI client the admin\'s' do
      price.origin_mcp!

      patch "/settings/prices/#{price.id}", params: { price: { note: 'Checked' } }

      expect(price.reload.origin).to eq('user')
    end
  end

  describe 'GET /settings/prices/:id/edit' do
    before { login_as_admin }

    # Without the price the test database is seeded with
    let!(:price) do
      Price.feed_in.delete_all
      Price.create!(name: :feed_in, starts_at: Date.new(2024, 1, 1), amount_per_kwh: 0.08)
    end

    context 'when requested by the modal' do
      it 'renders the form in a sheet' do
        get "/settings/prices/#{price.id}/edit", headers: { 'Turbo-Frame' => 'modal' }

        expect(response.body).to include('<turbo-frame id="modal">', 'data-turbo-frame="modal"')
      end
    end

    # The section of the tariffs leads to the first one on the desktop
    it 'marks the section of the tariffs on its own page' do
      get "/settings/prices/#{price.id}/edit"

      expect(response.parsed_body.css('main nav a[aria-current=true]').pluck('href')).to eq(['/settings/prices/electricity'])
    end

    context 'when it is the only price of its name' do
      it 'offers no delete' do
        get "/settings/prices/#{price.id}/edit"

        expect(response.parsed_body.css('button').map { it.text.strip }).not_to include('Delete')
      end
    end

    context 'when there is another price of its name' do
      before do
        Price.create!(name: :feed_in, starts_at: Date.new(2025, 1, 1), amount_per_kwh: 0.07)
      end

      it 'offers to delete it' do
        get "/settings/prices/#{price.id}/edit"

        expect(response.parsed_body.css('button').map { it.text.strip }).to include('Delete')
      end
    end
  end

  describe 'GET /settings/sensors' do
    context 'when not logged in' do
      it 'returns http forbidden' do
        get '/settings/sensors'
        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'when logged in as admin' do
      before { login_as_admin }

      it 'returns http success' do
        get '/settings/sensors'
        expect(response).to have_http_status(:success)
      end

      it 'lists the sensor groups' do
        get '/settings/sensors'

        expect(response.body).to include(
          'href="/settings/sensors/generators"',
          'href="/settings/sensors/consumers"',
        )
      end

      # The desktop skips the list and opens the first group
      it 'links the desktop tab straight to the first group' do
        get '/settings/sensors'

        expect(response.parsed_body.css('a[aria-current]').pluck('href')).to include('/settings/sensors/generators')
      end
    end
  end

  describe 'GET /settings/sensors/:section' do
    context 'when not logged in' do
      it 'returns http forbidden' do
        get '/settings/sensors/generators'
        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'when logged in as admin' do
      before { login_as_admin }

      it 'shows the form of the group, leading back to the groups' do
        get '/settings/sensors/consumers'

        expect(response).to have_http_status(:success)

        html = response.parsed_body
        expect(html.at_css('input[name="sensor_names[custom_power_01]"]')).to be_present
        expect(html.at_css('input[name="sensor_names[inverter_power_1]"]')).to be_nil
        expect(html.at_css('.ui-title-bar')['data-parent']).to eq('/settings/sensors')
      end

      it 'shows the other groups below the section at the side' do
        get '/settings/sensors/consumers'

        links = response.parsed_body.css('main nav.sticky a')
        expect(links.pluck('href')).to include('/settings/sensors/generators', '/settings/sensors/consumers')
        expect(links.find { it['aria-current'] == 'page' }['href']).to eq('/settings/sensors/consumers')
      end

      it 'redirects for an unknown group' do
        get '/settings/sensors/foo'
        expect(response).to redirect_to('/settings/sensors')
      end

      it 'redirects when the group has no sensors' do
        allow(Sensor::Config).to receive(:nameable_sensors).and_return([])

        get '/settings/sensors/battery'
        expect(response).to redirect_to('/settings/sensors')
      end
    end
  end

  describe 'PATCH /settings/sensors' do
    context 'when not logged in' do
      it 'fails' do
        patch '/settings/sensors',
              params: {
                setting: {
                  custom_power_01: 'Test',
                },
              }
        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'when logged in as admin' do
      before { login_as_admin }

      it 'returns http success' do
        patch '/settings/sensors',
              params: {
                sensor_names: {
                  custom_power_01: 'Test1',
                  custom_power_02: 'Test2',
                  inverter_power_1: 'Roof',
                  inverter_power_2: 'Fence',
                },
              }
        expect(response).to have_http_status(:redirect)

        expect(Setting.sensor_names[:custom_power_01]).to eq('Test1')
        expect(Setting.sensor_names[:custom_power_02]).to eq('Test2')
        expect(Setting.sensor_names[:inverter_power_1]).to eq('Roof')
        expect(Setting.sensor_names[:inverter_power_2]).to eq('Fence')
      end

      it 'keeps the names of the other groups when one group is saved' do
        patch '/settings/sensors',
              params: {
                sensor_names: {
                  inverter_power_1: 'Roof',
                },
              }
        patch '/settings/sensors',
              params: {
                sensor_names: {
                  custom_power_01: 'Washer',
                },
              },
              headers: {
                'HTTP_REFERER' => 'http://www.example.com/settings/sensors/consumers',
              }

        expect(response).to redirect_to('/settings/sensors/consumers')
        expect(Setting.sensor_names[:inverter_power_1]).to eq('Roof')
        expect(Setting.sensor_names[:custom_power_01]).to eq('Washer')
      end

      it 'saves the general switches that the form sends' do
        patch '/settings/sensors',
              params: {
                general: {
                  inverter_as_total: '0',
                  enable_heatpump: '0',
                },
              }

        expect(response).to redirect_to('/settings/sensors')
        expect(Setting.inverter_as_total).to be(false)
        expect(Setting.enable_heatpump).to be(false)
        expect(Setting.enable_car).to be(true)
      end

      it 'does nothing for unknown keys' do
        patch '/settings/sensors', params: { sensor_names: { foo: 'Test1' } }
        expect(response).to have_http_status(:redirect)
      end

      it 'does nothing for unknown root key' do
        patch '/settings/sensors', params: { foo: { custom_power_01: 'Test1' } }
        expect(response).to have_http_status(:redirect)
      end
    end
  end
end
